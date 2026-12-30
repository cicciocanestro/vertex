// Renaming the top folder of a torrent, or its only file.
//
// libtorrent renames one file at a time and never touches the torrent metadata:
// `layout()` keeps the original names, the current ones come from
// `get_renamed_files()` and are saved in the resume data.
#include "vertex_internal.hpp"

#include <libtorrent/file_storage.hpp>

#include <dirent.h>
#include <unistd.h>

namespace vertex_bridge {

namespace {

std::string first_component(std::string const& path)
{
    return path.substr(0, path.find('/'));
}

bool is_valid_new_name(std::string const& name)
{
    if (name.empty() || name == "." || name == ".." || name.size() > 255 || !is_valid_utf8(name))
        return false;
    return std::none_of(name.begin(), name.end(), [](unsigned char c) {
        return c == '/' || c == ':' || c < 0x20 || c == 0x7f;
    });
}

bool exists_on_disk(fs::path const& path)
{
    // symlink_status does not follow links: a dangling one is still there.
    // Anything but a clear "not found" counts as existing.
    std::error_code ec;
    return fs::symlink_status(path, ec).type() != fs::file_type::not_found;
}

bool is_real_directory(fs::path const& path)
{
    std::error_code ec;
    return fs::symlink_status(path, ec).type() == fs::file_type::directory;
}

// Removes `folder` when nothing is left in it but Finder's own `.DS_Store`.
// `rmdir` refuses a folder that holds anything else.
void remove_if_empty(fs::path const& folder)
{
    bool only_ds_store = false;
    if (DIR* directory = ::opendir(folder.c_str()))
    {
        while (dirent const* entry = ::readdir(directory))
        {
            std::string_view const name = entry->d_name;
            if (name == "." || name == "..")
                continue;
            only_ds_store = name == ".DS_Store";
            if (!only_ds_store)
                break;
        }
        ::closedir(directory);
    }
    if (only_ds_store)
        ::unlink((folder / ".DS_Store").c_str());
    ::rmdir(folder.c_str());
}

// Deepest first, and never through a symlinked folder.
void remove_old_folders(std::string const& save_path, std::set<std::string> const& folders)
{
    for (auto it = folders.rbegin(); it != folders.rend(); ++it)
    {
        fs::path path(save_path);
        bool real = true;
        for (auto const& part : fs::path(*it))
        {
            path /= part;
            if (!is_real_directory(path))
            {
                real = false;
                break;
            }
        }
        if (real)
            remove_if_empty(path);
    }
}

std::string current_renamed_root(lt::torrent_handle const& handle)
{
    auto const info = handle.torrent_file();
    if (!info)
        return {};
    return renamed_root(info->layout(), handle.get_renamed_files());
}

void finish_rename(vt_session* session, lt::torrent_handle const& handle, std::string const& id)
{
    auto const found = session->renames.find(id);
    if (found == session->renames.end())
        return;
    auto const rename = std::move(found->second);
    session->renames.erase(found);

    push_alert_error(session, rename.error);
    auto const save_path = handle.status(lt::torrent_handle::query_save_path).save_path;
    if (!save_path.empty())
        remove_old_folders(save_path, rename.old_folders);
    session->display_names[id] = current_renamed_root(handle);
    invalidate_status_cache(session, handle, id);
}

} // namespace

std::string renamed_root(lt::file_storage const& layout, lt::renamed_files const& renames)
{
    lt::filenames const names(layout, renames);
    for (auto const index : layout.file_range())
    {
        if (layout.pad_file_at(index) || names.file_absolute_path(index))
            continue;
        auto const current = first_component(names.file_path(index));
        return current == first_component(layout.file_path(index)) ? std::string{} : current;
    }
    return {};
}

std::string const& display_name(vt_session* session,
                                lt::torrent_handle const& handle,
                                std::string const& id,
                                bool has_metadata)
{
    static std::string const original;
    auto const found = session->display_names.find(id);
    if (found != session->display_names.end())
        return found->second;
    // A magnet has no file names yet: look again once the metadata arrives.
    if (!has_metadata)
        return original;
    return session->display_names.emplace(id, current_renamed_root(handle)).first->second;
}

bool handle_rename_alert(vt_session* session, lt::alert* alert, lt::torrent_handle& finished)
{
    auto* renamed = lt::alert_cast<lt::file_renamed_alert>(alert);
    auto* failed = lt::alert_cast<lt::file_rename_failed_alert>(alert);
    if (!renamed && !failed)
        return false;
    try
    {
        auto const handle = renamed ? renamed->handle : failed->handle;
        if (!handle.is_valid())
            return true;
        auto const id = to_hex(handle.info_hashes().get_best());
        auto const found = session->renames.find(id);
        if (found == session->renames.end())
            return true;
        if (failed)
            found->second.error = failed->error.message();
        if (--found->second.pending <= 0)
        {
            finish_rename(session, handle, id);
            finished = handle;
        }
    }
    catch (...)
    {
    }
    return true;
}

void forget_rename(vt_session* session, std::string const& id)
{
    session->renames.erase(id);
    session->display_names.erase(id);
}

} // namespace vertex_bridge

using namespace vertex_bridge;

extern "C" {

int vt_rename_content(vt_session* session, const char* torrent_id_value, const char* new_name)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!torrent_id_value || !new_name)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    try
    {
        std::string const name(new_name);
        if (!is_valid_new_name(name))
        {
            set_last_error(session, VT_ERR_NAME_INVALID, "Nome non valido.");
            return -1;
        }

        auto handle = find_handle(session, torrent_id_value);
        if (!handle.is_valid())
        {
            set_last_error(session, VT_ERR_TORRENT_NOT_FOUND, "Torrent non trovato");
            return -1;
        }
        auto const info = handle.torrent_file();
        if (!info)
        {
            set_last_error(session, VT_ERR_METADATA_UNAVAILABLE, "Metadati non disponibili");
            return -1;
        }
        auto const id = to_hex(handle.info_hashes().get_best());
        if (session->renames.count(id) > 0)
        {
            set_last_error(session, VT_ERR_RENAME_IN_PROGRESS, "Rinomina già in corso.");
            return -1;
        }

        auto const& layout = info->layout();
        auto const renames = handle.get_renamed_files();
        lt::filenames const names(layout, renames);
        fs::path const save_path(handle.status(lt::torrent_handle::query_save_path).save_path);

        struct change
        {
            lt::file_index_t index;
            std::string target;
            bool pad;
        };
        std::vector<change> changes;
        std::set<std::string> old_folders;
        // Set when an earlier attempt moved some of the files and not others.
        bool partly_there = false;
        for (auto const index : layout.file_range())
        {
            if (names.file_absolute_path(index))
                continue;
            auto const current = names.file_path(index);
            if (first_component(current) == name)
            {
                partly_there = partly_there || !layout.pad_file_at(index);
                continue;
            }
            auto const slash = current.find('/');
            changes.push_back({index,
                               slash == std::string::npos ? name : name + current.substr(slash),
                               layout.pad_file_at(index)});
            for (auto folder = fs::path(current).parent_path(); !folder.empty(); folder = folder.parent_path())
                old_folders.insert(folder.string());
        }
        if (changes.empty())
            return 0;

        // Never merge into something that is already there. A retry may find its
        // own folder: then each file is checked on its own.
        auto const destination = save_path / name;
        bool conflict = exists_on_disk(destination);
        if (conflict && partly_there && is_real_directory(destination))
        {
            conflict = std::any_of(changes.begin(), changes.end(), [&](change const& item) {
                return !item.pad && exists_on_disk(save_path / item.target);
            });
        }
        if (conflict)
        {
            set_last_error(session,
                           VT_ERR_FILE_EXISTS_IN_DESTINATION,
                           "Esiste già un file con lo stesso nome nella cartella di destinazione.");
            return -1;
        }

        // Keep showing the old name until every file has moved.
        display_name(session, handle, id, true);
        auto& pending = session->renames[id];
        pending.pending = int(changes.size());
        pending.old_folders = std::move(old_folders);
        for (auto const& item : changes)
            handle.rename_file(item.index, item.target);
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

}
