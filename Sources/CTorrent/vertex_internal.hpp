#ifndef VERTEX_INTERNAL_H
#define VERTEX_INTERNAL_H

#include "vertex_torrent.h"
#include "vertex_strings.hpp"



#include <libtorrent/add_torrent_params.hpp>
#include <libtorrent/address.hpp>
#include <libtorrent/alert_types.hpp>
#include <libtorrent/announce_entry.hpp>
#include <libtorrent/load_torrent.hpp>
#include <libtorrent/peer_info.hpp>
#include <libtorrent/portmap.hpp>
#include <libtorrent/magnet_uri.hpp>
#include <libtorrent/read_resume_data.hpp>
#include <libtorrent/session.hpp>
#include <libtorrent/session_params.hpp>
#include <libtorrent/extensions/smart_ban.hpp>
#include <libtorrent/extensions/ut_metadata.hpp>
#include <libtorrent/extensions/ut_pex.hpp>
#include <libtorrent/session_stats.hpp>
#include <libtorrent/settings_pack.hpp>
#include <libtorrent/socket.hpp>
#include <libtorrent/torrent_flags.hpp>
#include <libtorrent/torrent_handle.hpp>
#include <libtorrent/torrent_info.hpp>
#include <libtorrent/write_resume_data.hpp>

using vertex::is_valid_tracker_url_syntax;
using vertex::is_valid_utf8;
using vertex::json_escape;
using vertex::normalized_save_path;
using vertex::trim_ascii_whitespace;

#include <algorithm>
#include <arpa/inet.h>
#include <chrono>
#include <cmath>
#include <cstdio>
#include <exception>
#include <cstdlib>
#include <fcntl.h>
#include <cstring>
#include <deque>
#include <filesystem>
#include <fstream>
#include <ifaddrs.h>
#include <iomanip>
#include <locale>
#include <memory>
#include <mutex>
#include <net/if.h>
#include <set>
#include <string_view>
#include <sys/stat.h>
#include <unordered_map>
#include <unordered_set>
#include <sstream>
#include <string>
#include <thread>
#include <unistd.h>
#include <vector>

namespace fs = std::filesystem;

// Same error contract for the public operations: report the exception through
// last_error and return the bridge's failure value without letting a secondary
// allocation failure escape across extern "C".
#define VT_CATCH_ALL(session_ptr, fallback)                                      \
    catch (std::exception const& e)                                             \
    {                                                                           \
        try                                                                     \
        {                                                                       \
            set_last_error((session_ptr), VT_ERR_NONE, e.what());               \
        }                                                                       \
        catch (...)                                                             \
        {                                                                       \
            (session_ptr)->last_error.clear();                                  \
            (session_ptr)->last_error_code = VT_ERR_NONE;                       \
        }                                                                       \
        return fallback;                                                        \
    }                                                                           \
    catch (...)                                                                 \
    {                                                                           \
        try                                                                     \
        {                                                                       \
            set_last_error((session_ptr), VT_ERR_UNKNOWN, "Errore sconosciuto");\
        }                                                                       \
        catch (...)                                                             \
        {                                                                       \
            (session_ptr)->last_error.clear();                                  \
            (session_ptr)->last_error_code = VT_ERR_NONE;                       \
        }                                                                       \
        return fallback;                                                        \
    }

struct portmap_state
{
    bool mapped = false;
    int external_port = 0;
    std::string transport;
    lt::port_mapping_t mapping{};
    std::string error;

    void reset()
    {
        mapped = false;
        external_port = 0;
        transport.clear();
        mapping = lt::port_mapping_t{};
        error.clear();
    }

    void mark_mapped(int port, std::string const& transport_name, lt::port_mapping_t map)
    {
        mapped = true;
        external_port = port;
        transport = transport_name;
        mapping = map;
        error.clear();
    }

    void mark_failed(std::string const& message)
    {
        mapped = false;
        external_port = 0;
        transport.clear();
        mapping = lt::port_mapping_t{};
        error = message;
    }
};

// Saved torrent whose download folder is unreachable: not in the session.
struct waiting_resume
{
    std::string path;
    std::string id;
    std::string v1_id; // hybrid torrents only
    std::string name;
    std::string save_path;
};

struct vt_session
{
    std::unique_ptr<lt::session> session;
    std::string default_save_path;
    std::string resume_dir;
    int listen_port = 6881;
    // Local address the session is pinned to. Empty means every interface.
    std::string bind_address;
    // Peer connection ceiling for this session (vt_session_create_configured_v4).
    int connections_limit = 400;
    // Last listen_failed_alert, cleared by the next listen_succeeded_alert. It
    // is what tells the UI that the bound address disappeared (tunnel down).
    std::string listen_error;
    int dht_metric_index = -1;
    int dht_nodes = 0;
    // Session counters sampled from `session_stats_alert` (every ~1.5 s). The
    // index is resolved once at session creation; -1 means the counter does not
    // exist in this libtorrent build and the value is reported as null.
    struct stats_metric
    {
        int index = -1;
        std::int64_t value = 0;
    };
    struct stats_indices
    {
        stats_metric peers_connected;
        stats_metric peers_tcp;
        stats_metric peers_utp;
        stats_metric payload_up;
        stats_metric payload_down;
        stats_metric ip_overhead_up;
        stats_metric ip_overhead_down;
        stats_metric disk_queue;
        stats_metric disk_cached;
        stats_metric utp_loss;
        stats_metric utp_timeout;
        stats_metric tracker_queued;
        stats_metric dht_nodes;
        stats_metric dht_torrents;
        stats_metric dht_peers;
        stats_metric dht_messages_in;
        stats_metric dht_messages_out;
        stats_metric dht_bytes_in;
        stats_metric dht_bytes_out;
        stats_metric dht_invalid_announce;
        stats_metric dht_node_cache;
    };
    stats_indices stats_idx;
    bool stats_sampled = false;
    // Synchronous operation error, read and cleared by vt_last_error().
    std::string last_error;
    // VT_ERR_* code for last_error: VT_ERR_NONE when the text comes from
    // libtorrent or POSIX, an explicit code when the bridge generated it.
    int last_error_code = VT_ERR_NONE;
    // Asynchronous add_torrent/torrent_error/storage alerts, surfaced once by
    // the snapshot. A queue, not a single slot: with several torrents failing
    // between two polls, a single string silently lost all but one message.
    static constexpr std::size_t max_alert_errors = 8;
    std::deque<std::string> alert_errors;
    int actual_listen_port = 0;
    bool listening = false;
    bool dht_enabled = true;
    bool upnp_enabled = true;
    bool lsd_enabled = true;
    bool utp_enabled = true;
    bool proxy_allow_dht = false;
    // True when bind_address is set and not present on any UP local interface:
    // libtorrent does not stop on its own (see internal.cpp), so the bridge
    // pauses the session itself to stay fail-closed.
    bool bound_interface_down = false;
    // Test hook (vt_simulate_bound_address_absent): treats bind_address as
    // missing from every interface. It can only tighten the fail-closed
    // guard, never relax it, so it is harmless outside the test runner.
    bool simulate_bound_address_absent = false;
    // True when vt_fail_close_proxy_ex halted the session due to invalid proxy
    // settings in the UI/engine until vt_apply_proxy_settings resolves them.
    bool proxy_config_guard_paused = false;
    // Tracks whether lt::session is currently paused by either fail-closed guard.
    bool session_guard_paused = false;
    portmap_state tcp;
    portmap_state udp;
    // Error whose TCP/UDP protocol could not be determined from the alert.
    std::string portmap_error;
    // Proxy configuration state
    // Configured active-torrent limit (0 = unlimited), mirrored in the snapshot.
    int max_active = 0;
    int proxy_type = 0; // 0 = none, 1 = socks5
    // True when a username is configured: libtorrent only performs RFC 1929
    // authentication with the socks5_pw proxy type and a non-empty username.
    bool proxy_auth = false;
    std::string proxy_host;
    int proxy_port = 1080;
    std::string proxy_user;
    std::string proxy_password;
    std::string proxy_error;
    // VT_ERR_* code for proxy_error: set by the fail-closed guard, VT_ERR_NONE
    // for transport-level SOCKS5 errors reported by libtorrent alerts.
    int proxy_error_code = VT_ERR_NONE;
    // Ids of torrents removed by the user: late resume-data alerts must not recreate their files.
    // Bounded FIFO: such alerts only arrive shortly after the removal. The set
    // mirrors the deque so membership tests stay O(1) instead of scanning the
    // up-to-256 entries linearly.
    std::deque<std::string> removed_ids;
    std::unordered_set<std::string> removed_ids_set;
    // Removed torrents whose files libtorrent has closed (vt_files_released).
    std::unordered_set<std::string> released_ids;
    std::chrono::steady_clock::time_point last_stats;
    std::chrono::steady_clock::time_point last_resume_save;
    bool resume_save_failed = false;
    std::vector<waiting_resume> waiting_resumes;
    std::chrono::steady_clock::time_point last_waiting_retry;
    // Last known status per torrent, refreshed by state_update_alert. The
    // snapshot reads this cache instead of calling status() on every handle:
    // with a large library that per-handle query dominates the poll.
    std::unordered_map<std::string, lt::torrent_status> status_cache;
    // Ids invalidated by synchronous bridge commands (pause/resume/sequential/
    // priorities): prevents an earlier in-flight state_update_alert from
    // repopulating status_cache with stale pre-command flags before
    // vt_snapshot_json refreshes the handle directly.
    std::unordered_set<std::string> invalidated_status_ids;
    // Per-torrent disk I/O errors reported by file_error_alert (libtorrent sets
    // upload_mode without populating torrent_status::errc on write failures).
    struct disk_error
    {
        std::string message;
        // Set once a status shows upload_mode: when the flag goes away again,
        // libtorrent has retried the disk and the error is over.
        bool seen_upload_mode = false;
    };
    std::unordered_map<std::string, disk_error> disk_errors;
    // A rename in flight: libtorrent reports each file with its own alert.
    struct content_rename
    {
        int pending = 0;
        // Relative to the save path; removed at the end if left empty.
        std::set<std::string> old_folders;
        std::string error;
    };
    std::unordered_map<std::string, content_rename> renames;
    // Top folder (or only file) of each torrent when renamed, else empty. Read
    // from libtorrent once per torrent instead of at every poll.
    std::unordered_map<std::string, std::string> display_names;
    // Serializes every public entry point: the bridge owns mutable state
    // (errors, portmap, config) and libtorrent calls are synchronous. A caller
    // may therefore use one session from several threads.
    std::mutex mutex;
};

struct session_lock
{
    explicit session_lock(vt_session* value) : session(value)
    {
        if (session)
            session->mutex.lock();
    }

    session_lock(session_lock const&) = delete;
    session_lock& operator=(session_lock const&) = delete;

    ~session_lock()
    {
        if (session)
            session->mutex.unlock();
    }

    void unlock()
    {
        if (session)
        {
            session->mutex.unlock();
            session = nullptr;
        }
    }

    vt_session* session;
};

#define VT_LOCK_SESSION(value) session_lock vt_session_lock_guard_((value))

namespace vertex_bridge {

struct unique_fd
{
    int fd = -1;
    explicit unique_fd(int value = -1) noexcept : fd(value) {}
    ~unique_fd() { reset(); }
    unique_fd(unique_fd const&) = delete;
    unique_fd& operator=(unique_fd const&) = delete;
    void reset(int value = -1) noexcept { if (fd >= 0) ::close(fd); fd = value; }
    int get() const noexcept { return fd; }
    explicit operator bool() const noexcept { return fd >= 0; }
};

int hexVal(char c);
std::string to_hex(lt::sha1_hash const& hash);
bool from_hex(std::string const& hex, char* out, std::size_t outSize);
std::string torrent_id(lt::torrent_status const& status);
double sanitize_unit_interval(double value) noexcept;
bool ensure_private_resume_dir(std::string const& path, std::string* error_out = nullptr);
bool is_usable_directory(std::string const& path);
void set_unusable_destination_error(vt_session* session, std::string const& destination);
bool has_flag(lt::torrent_flags_t flags, lt::torrent_flags_t flag);
std::string portmap_transport_string(lt::portmap_transport transport);
bool normalize_bind_address_c(const char* raw, std::string& out);
bool is_local_address_present(std::string const& bind_address);
bool bound_address_present(vt_session const* session);
std::string listen_interfaces_setting(int listen_port, std::string const& bind_address);
void set_last_error(vt_session* session, int code, std::string_view message);
void set_proxy_error(vt_session* session, int code, std::string_view message);
lt::torrent_handle find_handle(vt_session* session, std::string const& id);
bool is_removed(vt_session const* session, std::string const& id);
void mark_removed(vt_session* session, std::string const& id);
void push_alert_error(vt_session* session, std::string const& message);
void record_resume_save_result(vt_session* session, bool saved);
void unmark_removed(vt_session* session, std::string const& id);
void unmark_removed_hashes(vt_session* session, lt::info_hash_t const& hashes);
void clear_disk_errors_for_handle(vt_session* session, lt::torrent_handle const& handle, std::string const& raw_id = {});
void invalidate_status_cache(vt_session* session, lt::torrent_handle const& handle, std::string const& raw_id = {});
void drop_all_peer_connections(vt_session* session);
void reannounce_active_torrents(vt_session* session);
void enforce_bound_address_guard(vt_session* session);
bool dht_effectively_enabled(vt_session const* session);
bool link_may_send_now(vt_session const* session);
bool dht_may_send_now(vt_session const* session);
struct link_features
{
    bool dht;
    bool upnp; // UPnP and NAT-PMP
    bool lsd;
};
link_features effective_link_features(vt_session const* session);
void set_link_features(lt::settings_pack& settings, link_features features);
void restore_link_features_after_guard(vt_session* session);
void reset_portmap_state(vt_session* session);
void apply_link_settings(lt::settings_pack& settings, vt_session const* session, int download_limit_bytes, int upload_limit_bytes);
bool configure_proxy_pack(vt_session* session, lt::settings_pack& settings, int proxy_type, const char* hostname, int port, const char* username, const char* password, const char** out_error = nullptr, int* out_error_code = nullptr);
std::string format_peer_flags(lt::peer_info const& peer);
std::string format_peer_source(lt::peer_info const& peer);
int add_torrent_common(vt_session* session, lt::add_torrent_params& params, const char* save_path, int paused, int sequential);
void load_resume_directory(vt_session* session);
void retry_waiting_resumes(vt_session* session);
void drop_waiting_resumes(vt_session* session, lt::info_hash_t const& hashes);
void remove_resume_files(vt_session* session, std::string const& id);
bool write_resume_impl(std::string const& resume_dir, lt::add_torrent_params const& params);
void append_torrent_json(std::ostringstream& out, lt::torrent_status const& status, std::string const& fallback_disk_error, std::string const& renamed);
// The new top name of a renamed torrent, empty when it has the original one.
std::string renamed_root(lt::file_storage const& layout, lt::renamed_files const& renames);
std::string const& display_name(vt_session* session, lt::torrent_handle const& handle, std::string const& id, bool has_metadata);
// True for a rename alert; `finished` is set when it completes a rename and the
// resume data is due.
bool handle_rename_alert(vt_session* session, lt::alert* alert, lt::torrent_handle& finished);
void forget_rename(vt_session* session, std::string const& id);

} // namespace vertex_bridge

// Lock only at the public vt_* boundary; internal helpers take vt_session*
// and must be called with that lock already held.

#endif // VERTEX_INTERNAL_H