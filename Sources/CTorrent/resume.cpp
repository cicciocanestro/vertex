#include "vertex_internal.hpp"

#include <libtorrent/file_storage.hpp>

namespace vertex_bridge {

namespace {

// v2 and hybrid torrents store a 32-byte hash per 16 KiB block in the resume
// data, so a few GB of payload already need more than 10 MiB. 256 MiB leaves
// room for over 60 GB while downloading and about 125 GB once complete.
constexpr std::size_t MAX_RESUME_FILE = 256 * 1024 * 1024;
// Cap of the releases up to 2.0.1: valid files above it were set aside.
constexpr std::size_t LEGACY_MAX_RESUME_FILE = 10 * 1024 * 1024;
constexpr auto WAITING_RETRY_INTERVAL = std::chrono::seconds(3);

enum class read_outcome
{
    ok,
    // Not a regular file, or it cannot be opened now: leave it alone.
    unavailable,
    invalid
};

read_outcome read_resume_file(fs::path const& path, lt::add_torrent_params& out)
{
    // Open no-follow with an RAII descriptor guard and bound the read on the
    // file descriptor itself so neither a swapped symlink, a growing file, nor
    // an allocation exception can leak an fd or exceed MAX_RESUME_FILE.
    unique_fd fd(::open(path.c_str(), O_RDONLY | O_NOFOLLOW | O_CLOEXEC));
    if (!fd)
        return read_outcome::unavailable;

    struct stat st{};
    if (::fstat(fd.get(), &st) != 0 || !S_ISREG(st.st_mode))
        return read_outcome::unavailable;
    if (st.st_size <= 0 || static_cast<std::uintmax_t>(st.st_size) > MAX_RESUME_FILE)
        return read_outcome::invalid;

    std::vector<char> data;
    data.reserve(static_cast<std::size_t>(st.st_size));
    char chunk[65536];
    while (true)
    {
        ssize_t const n = ::read(fd.get(), chunk, sizeof(chunk));
        if (n < 0)
        {
            if (errno == EINTR)
                continue;
            return read_outcome::invalid;
        }
        if (n == 0)
            break;
        if (data.size() + static_cast<std::size_t>(n) > MAX_RESUME_FILE)
            return read_outcome::invalid;
        data.insert(data.end(), chunk, chunk + n);
    }
    if (data.empty())
        return read_outcome::invalid;

    lt::error_code ec;
    out = lt::read_resume_data(
        lt::span<char const>(data.data(), static_cast<int>(data.size())), ec);
    return ec ? read_outcome::invalid : read_outcome::ok;
}

// A resume file that cannot be parsed would be retried at every startup. Move
// it aside instead, so it stops being read, and tell the user which one it was.
void quarantine(vt_session* session, fs::path const& path)
{
    std::error_code ec;
    fs::path target = path;
    target += ".bad";
    fs::rename(path, target, ec);
    push_alert_error(
        session, "Dati di ripresa non validi: " + (ec ? path : target).filename().string());
}

void forget_waiting(vt_session* session, std::string const& path)
{
    auto& waiting = session->waiting_resumes;
    waiting.erase(std::remove_if(waiting.begin(), waiting.end(),
                                 [&](waiting_resume const& entry) { return entry.path == path; }),
                  waiting.end());
}

void load_resume_file(vt_session* session, fs::path const& path)
{
    try
    {
        lt::add_torrent_params params;
        switch (read_resume_file(path, params))
        {
        case read_outcome::ok:
            break;
        case read_outcome::unavailable:
            forget_waiting(session, path.string());
            return;
        case read_outcome::invalid:
            forget_waiting(session, path.string());
            quarantine(session, path);
            return;
        }

        // An unreachable folder usually means an external disk that is not
        // connected. Falling back to the default folder would download
        // everything again there and overwrite the original path at the next
        // save: keep the file untouched and try again later.
        std::string const save_path
            = normalized_save_path(params.save_path, session->default_save_path);
        forget_waiting(session, path.string());
        if (!is_usable_directory(save_path))
        {
            waiting_resume entry;
            entry.path = path.string();
            entry.id = to_hex(params.info_hashes.get_best());
            if (params.info_hashes.has_v1() && params.info_hashes.has_v2())
                entry.v1_id = to_hex(params.info_hashes.v1);
            entry.name = !params.name.empty() || !params.ti ? params.name : params.ti->name();
            if (params.ti)
            {
                lt::renamed_files renames;
                renames.import_filenames(params.ti->layout(), params.renamed_files);
                auto const renamed = renamed_root(params.ti->layout(), renames);
                if (!renamed.empty())
                    entry.name = renamed;
            }
            entry.save_path = save_path;
            session->waiting_resumes.push_back(std::move(entry));
            return;
        }

        params.save_path = save_path;
        // The resume data carries the flags of the last session: a torrent that
        // was queued must stay queued, and one paused by the user must stay
        // paused (no auto_managed).
        lt::error_code add_ec;
        session->session->add_torrent(std::move(params), add_ec);
        if (add_ec && add_ec != lt::errors::duplicate_torrent)
            quarantine(session, path);
    }
    catch (...)
    {
    }
}

// Puts back the valid files that releases up to 2.0.1 set aside only because
// of their size. Smaller files were quarantined for their content.
void recover_oversized(fs::path const& bad_path)
{
    try
    {
        std::error_code ec;
        auto const size = fs::file_size(bad_path, ec);
        if (ec || size <= LEGACY_MAX_RESUME_FILE || size > MAX_RESUME_FILE)
            return;
        fs::path target = bad_path;
        target.replace_extension();
        if (fs::symlink_status(target, ec).type() != fs::file_type::not_found)
            return;
        lt::add_torrent_params params;
        if (read_resume_file(bad_path, params) == read_outcome::ok)
            fs::rename(bad_path, target, ec);
    }
    catch (...)
    {
    }
}

std::vector<fs::path> regular_files(std::string const& directory, char const* extension)
{
    std::vector<fs::path> result;
    std::error_code ec;
    fs::directory_iterator it(directory, ec);
    fs::directory_iterator const end;
    for (; !ec && it != end; it.increment(ec))
    {
        auto const path = it->path();
        // symlink_status does not follow links: a symlink named *.resume must
        // never make the bridge read another file.
        std::error_code type_ec;
        if (path.extension() == extension
            && fs::is_regular_file(fs::symlink_status(path, type_ec)) && !type_ec)
            result.push_back(path);
    }
    return result;
}

} // namespace

void load_resume_directory(vt_session* session)
{
    if (session->resume_dir.empty())
        return;
    for (auto const& path : regular_files(session->resume_dir, ".bad"))
    {
        if (path.stem().extension() == ".resume")
            recover_oversized(path);
    }
    for (auto const& path : regular_files(session->resume_dir, ".resume"))
        load_resume_file(session, path);
    session->last_waiting_retry = std::chrono::steady_clock::now();
}

void retry_waiting_resumes(vt_session* session)
{
    auto const now = std::chrono::steady_clock::now();
    if (session->waiting_resumes.empty()
        || now - session->last_waiting_retry < WAITING_RETRY_INTERVAL)
        return;
    session->last_waiting_retry = now;
    // Copy: load_resume_file edits the list.
    auto const waiting = session->waiting_resumes;
    for (auto const& entry : waiting)
    {
        if (is_usable_directory(entry.save_path))
            load_resume_file(session, entry.path);
    }
}

void drop_waiting_resumes(vt_session* session, lt::info_hash_t const& hashes)
{
    auto const best = to_hex(hashes.get_best());
    auto const v1 = hashes.has_v1() ? to_hex(hashes.v1) : std::string{};
    auto matches = [&](std::string const& id) { return !id.empty() && (id == best || id == v1); };
    auto& waiting = session->waiting_resumes;
    waiting.erase(std::remove_if(waiting.begin(), waiting.end(),
                                 [&](waiting_resume const& entry) {
                                     return matches(entry.id) || matches(entry.v1_id);
                                 }),
                  waiting.end());
}

void remove_resume_files(vt_session* session, std::string const& id)
{
    if (session->resume_dir.empty() || id.empty())
        return;
    std::error_code ec;
    auto const path = fs::path(session->resume_dir) / (id + ".resume");
    fs::remove(path, ec);
    // A quarantined copy could be recovered at the next start and bring back a
    // torrent the user removed.
    fs::path bad = path;
    bad += ".bad";
    fs::remove(bad, ec);
}

} // namespace vertex_bridge
