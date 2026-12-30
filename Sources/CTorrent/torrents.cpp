#include "vertex_internal.hpp"

#include <libtorrent/file_storage.hpp>

using namespace vertex_bridge;

namespace {
// A .torrent file held in memory (preview and add).
constexpr int max_torrent_buffer = 10 * 1024 * 1024;
} // namespace

extern "C" {

char* vt_magnet_uri(vt_session* session, const char* torrent_id_value)
{
    if (!session || !torrent_id_value)
        return nullptr;
    VT_LOCK_SESSION(session);

    try
    {
        auto handle = find_handle(session, torrent_id_value);
        if (!handle.is_valid())
        {
            set_last_error(session, VT_ERR_TORRENT_NOT_FOUND, "Torrent non trovato");
            return ::strdup("");
        }

        // Build only the fields a magnet link needs instead of serializing the
        // whole resume data. The torrent_handle overload of make_magnet_uri is
        // deprecated in libtorrent 2.1.
        lt::add_torrent_params params;
        params.info_hashes = handle.info_hashes();
        try
        {
            params.name = handle.status(lt::torrent_handle::query_name).name;
        }
        catch (...)
        {
        }
        try
        {
            for (auto const& tracker : handle.trackers())
                params.trackers.push_back(tracker.url);
        }
        catch (...)
        {
        }

        auto uri = lt::make_magnet_uri(params);
        return ::strdup(uri.c_str());
    }
    VT_CATCH_ALL(session, ::strdup(""))
}

int vt_add_magnet(vt_session* session,
                  const char* uri,
                  const char* save_path,
                  int paused,
                  int sequential)
{
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!uri)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    // MEDIUM #5: reject magnet URIs larger than 8 KiB before handing to libtorrent
    constexpr std::size_t MAX_MAGNET_URI = 8 * 1024;
    std::size_t uri_len = std::strlen(uri);
    if (uri_len > MAX_MAGNET_URI)
    {
        set_last_error(session, VT_ERR_MAGNET_URI_TOO_LONG, "Magnet URI exceeds maximum size");
        return -1;
    }

    try
    {
        lt::error_code ec;
        auto params = lt::parse_magnet_uri(lt::string_view(uri), ec);
        if (ec)
        {
            set_last_error(session, VT_ERR_NONE, ec.message());
            return -1;
        }

        return add_torrent_common(session, params, save_path, paused, sequential);
    }
    VT_CATCH_ALL(session, -1)
}

int vt_add_torrent_file(vt_session* session,
                        const char* path,
                        const char* save_path,
                        int paused,
                        int sequential)
{
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!path)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    // Validate and read through a single descriptor, then parse from
    // memory. The fd pins the inode after open, so a swap racing the
    // check cannot change what gets imported (the pre-1.23.1 code
    // canonicalized and then reopened by pathname). Symlinks are followed
    // at open time only — a user-chosen alias still works, unlike the
    // Watch Folder import which must never follow them. O_NONBLOCK keeps
    // a FIFO from blocking under the session lock; fstat rejects it.
    try
    {
        unique_fd fd(::open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC));
        if (!fd)
        {
            set_last_error(session, VT_ERR_TORRENT_STAT_FAILED, "Cannot stat torrent file");
            return -1;
        }
        struct stat file_stat {};
        if (::fstat(fd.get(), &file_stat) != 0)
        {
            set_last_error(session, VT_ERR_TORRENT_STAT_FAILED, "Cannot stat torrent file");
            return -1;
        }
        if (!S_ISREG(file_stat.st_mode))
        {
            set_last_error(session, VT_ERR_TORRENT_PATH_NOT_REGULAR, "Torrent path is not a regular file");
            return -1;
        }
        constexpr std::int64_t MAX_TORRENT_FILE = 10 * 1024 * 1024; // 10 MiB
        if (file_stat.st_size > MAX_TORRENT_FILE)
        {
            set_last_error(session, VT_ERR_TORRENT_FILE_TOO_LARGE, "Torrent file exceeds maximum size");
            return -1;
        }

        std::string contents(static_cast<std::size_t>(file_stat.st_size), '\0');
        std::size_t offset = 0;
        while (offset < contents.size())
        {
            auto const n = ::read(fd.get(), contents.data() + offset, contents.size() - offset);
            if (n < 0)
            {
                if (errno == EINTR)
                    continue;
                set_last_error(session, VT_ERR_TORRENT_STAT_FAILED, "Cannot stat torrent file");
                return -1;
            }
            if (n == 0)
                break;
            offset += static_cast<std::size_t>(n);
        }
        if (offset != contents.size())
        {
            // Truncated or replaced while reading: do not import a prefix.
            set_last_error(session, VT_ERR_TORRENT_STAT_FAILED, "Cannot stat torrent file");
            return -1;
        }

        lt::error_code ec;
        auto params = lt::load_torrent_buffer(
            lt::span<char const>(contents.data(), contents.size()), ec, lt::load_torrent_limits{});
        if (ec)
        {
            set_last_error(session, VT_ERR_NONE, ec.message());
            return -1;
        }

        return add_torrent_common(session, params, save_path, paused, sequential);
    }
    VT_CATCH_ALL(session, -1)
}

int vt_add_torrent_buffer(vt_session* session,
                          const char* data,
                          int length,
                          const char* save_path,
                          int paused,
                          int sequential)
{
    return vt_add_torrent_buffer_prioritized(
        session, data, length, save_path, paused, sequential, nullptr, 0);
}

char* vt_torrent_buffer_info_json(const char* data, int length)
{
    if (!data || length <= 0 || length > max_torrent_buffer)
        return nullptr;

    try
    {
        lt::error_code ec;
        auto const params = lt::load_torrent_buffer(
            lt::span<char const>(data, length), ec, lt::load_torrent_limits{});
        if (ec || !params.ti)
            return nullptr;

        auto const& storage = params.ti->layout();
        std::ostringstream out;
        out.imbue(std::locale::classic());
        out << "{\"name\":\"" << json_escape(params.ti->name()) << "\",";
        out << "\"file_count\":" << storage.num_files() << ",\"files\":[";
        bool first = true;
        for (int i = 0; i < storage.num_files(); ++i)
        {
            auto const index = lt::file_index_t(i);
            if (storage.pad_file_at(index))
                continue;
            if (!first)
                out << ",";
            first = false;
            out << "{\"index\":" << i << ",";
            out << "\"path\":\"" << json_escape(storage.file_path(index)) << "\",";
            out << "\"size\":" << storage.file_size(index) << "}";
        }
        out << "]}";
        auto const text = out.str();
        return ::strdup(text.c_str());
    }
    catch (...)
    {
        return nullptr;
    }
}

int vt_add_torrent_buffer_prioritized(vt_session* session,
                                      const char* data,
                                      int length,
                                      const char* save_path,
                                      int paused,
                                      int sequential,
                                      const int* priorities,
                                      int priority_count)
{
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!data || length <= 0)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }
    if (length > max_torrent_buffer)
    {
        set_last_error(session, VT_ERR_TORRENT_FILE_TOO_LARGE, "Torrent file exceeds maximum size");
        return -1;
    }

    try
    {
        lt::error_code ec;
        auto params = lt::load_torrent_buffer(
            lt::span<char const>(data, length), ec, lt::load_torrent_limits{});
        if (ec)
        {
            set_last_error(session, VT_ERR_NONE, ec.message());
            return -1;
        }

        // Priorities are part of the add, so a skipped file is never started.
        if (priorities)
        {
            if (!params.ti || priority_count != params.ti->layout().num_files())
            {
                set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
                return -1;
            }
            params.file_priorities.clear();
            for (int i = 0; i < priority_count; ++i)
            {
                if (priorities[i] < 0 || priorities[i] > 7)
                {
                    set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
                    return -1;
                }
                params.file_priorities.emplace_back(std::uint8_t(priorities[i]));
            }
        }

        return add_torrent_common(session, params, save_path, paused, sequential);
    }
    VT_CATCH_ALL(session, -1)
}

int vt_add_peer(vt_session* session,
                const char* torrent_id_value,
                const char* host,
                int port)
{
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!torrent_id_value || !host || port <= 0 || port > 65535)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    try
    {
        auto handle = find_handle(session, torrent_id_value);
        if (!handle.is_valid())
        {
            set_last_error(session, VT_ERR_TORRENT_NOT_FOUND, "Torrent non trovato");
            return -1;
        }

        lt::error_code ec;
        auto address = lt::make_address(host, ec);
        if (ec)
        {
            set_last_error(session, VT_ERR_NONE, ec.message());
            return -1;
        }

        handle.connect_peer(lt::tcp::endpoint(
            address, static_cast<unsigned short>(port)));
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}


namespace {

/// Commands accepted by `vt_control`. The enum is the allowlist: the string
/// coming from the Swift layer is mapped to it once, and the switch below
/// exhaustively covers every value. Adding a new command means adding one
/// enum value and one case — there is no string to keep in sync, and no
/// unvalidated input can reach a libtorrent call.
enum class ControlAction {
    pause,
    resume,
    forceStart,
    reannounce,
    sequentialOn,
    sequentialOff,
    dequeue,
    recheck,
    remove,
    unknown,
};

ControlAction parse_control_action(std::string const& action)
{
    if (action == "pause")         return ControlAction::pause;
    if (action == "resume")        return ControlAction::resume;
    if (action == "force_start")   return ControlAction::forceStart;
    if (action == "reannounce")    return ControlAction::reannounce;
    if (action == "sequential_on") return ControlAction::sequentialOn;
    if (action == "sequential_off")return ControlAction::sequentialOff;
    if (action == "dequeue")      return ControlAction::dequeue;
    if (action == "recheck")       return ControlAction::recheck;
    if (action == "remove")        return ControlAction::remove;
    return ControlAction::unknown;
}

} // namespace


int vt_control(vt_session* session, const char* torrent_id_value, const char* action)
{
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!torrent_id_value || !action)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    try
    {
        auto handle = find_handle(session, torrent_id_value);
        if (!handle.is_valid())
        {
            set_last_error(session, VT_ERR_TORRENT_NOT_FOUND, "Torrent non trovato");
            return -1;
        }

        ControlAction const command = parse_control_action(action);

        switch (command)
        {
        case ControlAction::pause:
            // A manual pause must leave auto-management: otherwise the queue
            // manager would restart the torrent on the next recalculation.
            handle.unset_flags(lt::torrent_flags::auto_managed);
            handle.pause();
            invalidate_status_cache(session, handle, torrent_id_value);
            handle.save_resume_data(lt::torrent_handle::save_info_dict);
            break;

        case ControlAction::resume:
        {
            // A torrent stopped by an error or placed into upload_mode by a
            // disk write failure (ENOSPC) stays stalled until cleared.
            auto const st = handle.status(lt::status_flags_t{});
            if (st.errc)
                handle.clear_error();
            handle.unset_flags(lt::torrent_flags::upload_mode);
            clear_disk_errors_for_handle(session, handle, torrent_id_value);
            // Resuming hands the torrent back to the auto-manager: when no queue
            // limit is active (max_active <= 0), unpause immediately; when a
            // positive limit is active, let the auto-manager assign a slot so a
            // queued torrent cannot exceed max_active.
            handle.set_flags(lt::torrent_flags::auto_managed);
            if (session->max_active <= 0)
                handle.resume();
            invalidate_status_cache(session, handle, torrent_id_value);
            handle.save_resume_data(lt::torrent_handle::save_info_dict);
            break;
        }

        case ControlAction::forceStart:
            // Force start starts the torrent immediately, bypassing queue limits
            // by disabling auto_managed and resuming.
            if (handle.status(lt::status_flags_t{}).errc)
                handle.clear_error();
            handle.unset_flags(lt::torrent_flags::upload_mode);
            clear_disk_errors_for_handle(session, handle, torrent_id_value);
            handle.unset_flags(lt::torrent_flags::auto_managed);
            handle.resume();
            invalidate_status_cache(session, handle, torrent_id_value);
            handle.save_resume_data(lt::torrent_handle::save_info_dict);
            break;

        case ControlAction::dequeue:
            // Leave the queue without starting: the torrent stays paused but
            // stops competing for an active slot.
            handle.unset_flags(lt::torrent_flags::auto_managed);
            handle.pause();
            invalidate_status_cache(session, handle, torrent_id_value);
            handle.save_resume_data(lt::torrent_handle::save_info_dict);
            break;

        case ControlAction::recheck:
        {
            if (!handle.torrent_file())
            {
                set_last_error(session, VT_ERR_METADATA_UNAVAILABLE, "Metadati non disponibili");
                return -1;
            }
            auto const st = handle.status(lt::status_flags_t{});
            if (st.errc)
                handle.clear_error();
            handle.unset_flags(lt::torrent_flags::upload_mode);
            clear_disk_errors_for_handle(session, handle, torrent_id_value);
            handle.force_recheck();
            // libtorrent does not check a paused torrent. A queued one is
            // picked up by the auto-manager; one the user paused is started
            // just for the check, and stops again when it is over.
            auto const flags = handle.flags();
            if ((flags & lt::torrent_flags::paused) && !(flags & lt::torrent_flags::auto_managed))
            {
                handle.set_flags(lt::torrent_flags::stop_when_ready);
                handle.resume();
            }
            invalidate_status_cache(session, handle, torrent_id_value);
            break;
        }

        case ControlAction::reannounce:
            handle.force_reannounce();
            break;

        case ControlAction::sequentialOn:
            handle.set_flags(lt::torrent_flags::sequential_download);
            invalidate_status_cache(session, handle, torrent_id_value);
            handle.save_resume_data(lt::torrent_handle::save_info_dict);
            break;

        case ControlAction::sequentialOff:
            handle.unset_flags(lt::torrent_flags::sequential_download);
            invalidate_status_cache(session, handle, torrent_id_value);
            handle.save_resume_data(lt::torrent_handle::save_info_dict);
            break;

        case ControlAction::remove:
        {
            auto const hashes = handle.info_hashes();
            auto const best_id = to_hex(hashes.get_best());
            auto const v1_id = hashes.has_v1() ? to_hex(hashes.v1) : std::string{};
            if (!best_id.empty())
            {
                mark_removed(session, best_id);
                session->status_cache.erase(best_id);
                session->invalidated_status_ids.erase(best_id);
                session->disk_errors.erase(best_id);
                forget_rename(session, best_id);
            }
            if (!v1_id.empty() && v1_id != best_id)
            {
                mark_removed(session, v1_id);
                session->status_cache.erase(v1_id);
                session->invalidated_status_ids.erase(v1_id);
                session->disk_errors.erase(v1_id);
                forget_rename(session, v1_id);
            }
            // Only a confirmation that follows this removal counts.
            session->released_ids.erase(best_id);
            session->released_ids.erase(v1_id);
            session->session->remove_torrent(handle);
            remove_resume_files(session, best_id);
            if (v1_id != best_id)
                remove_resume_files(session, v1_id);
            break;
        }

        case ControlAction::unknown:
            set_last_error(session, VT_ERR_UNSUPPORTED_COMMAND, "Comando non supportato");
            return -1;
        }

        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_files_released(vt_session* session, const char* torrent_id_value)
{
    if (!session || !torrent_id_value)
        return 0;
    VT_LOCK_SESSION(session);

    try
    {
        return session->released_ids.erase(torrent_id_value) > 0 ? 1 : 0;
    }
    VT_CATCH_ALL(session, 0)
}

int vt_set_trackers(vt_session* session, const char* torrent_id_value, const char* urls)
{
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!torrent_id_value || !urls)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    // Bounds for a list that comes from a text field: a torrent with hundreds of
    // trackers is a configuration mistake, and a huge URL is not a URL.
    constexpr std::size_t max_trackers = 128;
    constexpr std::size_t max_url_length = 2048;

    try
    {
        auto handle = find_handle(session, torrent_id_value);
        if (!handle.is_valid())
        {
            set_last_error(session, VT_ERR_TORRENT_NOT_FOUND, "Torrent non trovato");
            return -1;
        }

        std::vector<lt::announce_entry> entries;
        std::istringstream stream(urls);
        std::string line;
        while (std::getline(stream, line))
        {
            line = trim_ascii_whitespace(line);
            if (line.empty())
                continue;

            if (line.size() > max_url_length)
            {
                set_last_error(session, VT_ERR_TRACKER_URL_TOO_LONG, "URL del tracker troppo lungo");
                return -1;
            }
            // Require a valid RFC 3986 scheme and a non-empty host: libtorrent
            // would ignore malformed entries such as "://foo" and the user would
            // see the tracker disappear after a restart.
            if (!is_valid_tracker_url_syntax(line))
            {
                set_last_error(session, VT_ERR_TRACKER_URL_INVALID, "URL del tracker non valido");
                return -1;
            }
            if (entries.size() >= max_trackers)
            {
                set_last_error(session, VT_ERR_TOO_MANY_TRACKERS, "Troppi tracker");
                return -1;
            }
            entries.emplace_back(line);
        }

        handle.replace_trackers(entries);
        handle.save_resume_data(lt::torrent_handle::save_info_dict);
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_set_file_priority(vt_session* session, const char* torrent_id_value, int file_index, int priority)
{
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!torrent_id_value || file_index < 0 || priority < 0 || priority > 7)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    try
    {
        auto handle = find_handle(session, torrent_id_value);
        if (!handle.is_valid())
        {
            set_last_error(session, VT_ERR_TORRENT_NOT_FOUND, "Torrent non trovato");
            return -1;
        }
        auto info = handle.torrent_file();
        if (!info)
        {
            set_last_error(session, VT_ERR_METADATA_UNAVAILABLE, "Metadati non disponibili");
            return -1;
        }
        if (file_index >= info->layout().num_files())
        {
            set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
            return -1;
        }
        handle.file_priority(lt::file_index_t(file_index),
                             lt::download_priority_t(std::uint8_t(priority)));
        invalidate_status_cache(session, handle, torrent_id_value);
        handle.save_resume_data(lt::torrent_handle::save_info_dict);
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_set_all_file_priorities(vt_session* session, const char* torrent_id_value, int priority)
{
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!torrent_id_value || priority < 0 || priority > 7)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    try
    {
        auto handle = find_handle(session, torrent_id_value);
        if (!handle.is_valid())
        {
            set_last_error(session, VT_ERR_TORRENT_NOT_FOUND, "Torrent non trovato");
            return -1;
        }
        auto info = handle.torrent_file();
        if (!info)
        {
            set_last_error(session, VT_ERR_METADATA_UNAVAILABLE, "Metadati non disponibili");
            return -1;
        }
        int const count = info->layout().num_files();
        std::vector<lt::download_priority_t> priorities(
            std::size_t((std::max)(0, count)),
            lt::download_priority_t(std::uint8_t(priority)));
        handle.prioritize_files(priorities);
        invalidate_status_cache(session, handle, torrent_id_value);
        handle.save_resume_data(lt::torrent_handle::save_info_dict);
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_set_torrent_limits(vt_session* session,
                          const char* torrent_id_value,
                          int download_limit_bytes,
                          int upload_limit_bytes)
{
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!torrent_id_value)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    try
    {
        auto handle = find_handle(session, torrent_id_value);
        if (!handle.is_valid())
        {
            set_last_error(session, VT_ERR_TORRENT_NOT_FOUND, "Torrent non trovato");
            return -1;
        }
        // libtorrent treats 0 as "no limit"; negative values reach the same
        // branch in set_limit_impl, but normalize here so the snapshot and the
        // Swift model never see a negative limit other than "unset".
        int const download_limit = (std::max)(0, download_limit_bytes);
        int const upload_limit = (std::max)(0, upload_limit_bytes);
        handle.set_download_limit(download_limit);
        handle.set_upload_limit(upload_limit);
        // The status cache carries the limits to the next snapshot.
        invalidate_status_cache(session, handle, torrent_id_value);
        // No save_resume_data: libtorrent does not serialize per-torrent rate
        // limits, so persistence belongs to the caller.
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_set_queue_order(vt_session* session, const char* ids)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!ids)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    try
    {
        std::istringstream lines{std::string(ids)};
        std::string id;
        int position = 0;
        while (std::getline(lines, id))
        {
            auto handle = find_handle(session, id.c_str());
            // Complete torrents have no position and would leave a gap.
            if (!handle.is_valid() || handle.queue_position() < lt::queue_position_t{0})
                continue;
            handle.queue_position_set(lt::queue_position_t{position++});
        }
        // Every position may have changed.
        session->status_cache.clear();
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_move_storage(vt_session* session, const char* torrent_id_value, const char* save_path)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!torrent_id_value || !save_path || !*save_path)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    try
    {
        auto handle = find_handle(session, torrent_id_value);
        if (!handle.is_valid())
        {
            set_last_error(session, VT_ERR_TORRENT_NOT_FOUND, "Torrent non trovato");
            return -1;
        }

        std::string const destination = normalized_save_path(save_path, "");
        if (destination.empty() || !is_usable_directory(destination))
        {
            set_unusable_destination_error(session, destination);
            return -1;
        }

        auto const current_save = handle.status(lt::torrent_handle::query_save_path).save_path;
        if (!current_save.empty())
        {
            std::error_code eq_ec;
            if (fs::equivalent(destination, current_save, eq_ec) && !eq_ec)
                return 0;
        }

        // The paths are changing under a rename: wait for it.
        if (session->renames.count(to_hex(handle.info_hashes().get_best())) > 0)
        {
            set_last_error(session, VT_ERR_RENAME_IN_PROGRESS, "Rinomina già in corso.");
            return -1;
        }

        if (auto info = handle.torrent_file())
        {
            auto const& storage = info->layout();
            auto const renames = handle.get_renamed_files();
            lt::filenames const names(storage, renames);
            std::error_code ec;
            for (int i = 0; i < storage.num_files(); ++i)
            {
                fs::path target_file = fs::path(destination) / names.file_path(lt::file_index_t(i));
                // symlink_status (not exists): a dangling symlink at the
                // target must also block the move, not be followed through.
                auto const target_status = fs::symlink_status(target_file, ec);
                if (!ec && target_status.type() != fs::file_type::not_found)
                {
                    set_last_error(session, VT_ERR_FILE_EXISTS_IN_DESTINATION, "Esiste già un file con lo stesso nome nella cartella di destinazione.");
                    return -1;
                }
            }
        }

        handle.move_storage(destination, lt::move_flags_t::fail_if_exist);
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

}
