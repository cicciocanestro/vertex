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

namespace {

std::string to_hex(lt::sha1_hash const& hash)
{
    static char const* digits = "0123456789abcdef";
    std::string out;
    out.reserve(std::size_t(hash.size()) * 2);
    auto const* bytes = reinterpret_cast<unsigned char const*>(hash.data());
    for (int i = 0; i < hash.size(); ++i)
    {
        out += digits[bytes[i] >> 4];
        out += digits[bytes[i] & 0x0f];
    }
    return out;
}

namespace {
    int hexVal(char c)
    {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return 16;
    }
}

/// Decodes a hex string into a byte buffer. Returns false when the length does
/// not match `outSize * 2` or any character is invalid. It is the inverse of
/// `to_hex` and lives next to it so the pair cannot drift apart.
bool from_hex(std::string const& hex, char* out, std::size_t outSize)
{
    if (hex.size() != outSize * 2)
        return false;
    for (std::size_t i = 0; i < outSize; ++i)
    {
        int high = hexVal(hex[i * 2]);
        int low = hexVal(hex[i * 2 + 1]);
        if (high > 15 || low > 15)
            return false;
        out[i] = static_cast<char>((high << 4) | low);
    }
    return true;
}

std::string torrent_id(lt::torrent_status const& status)
{
    return to_hex(status.info_hashes.get_best());
}

struct unique_fd
{
    int fd = -1;
    explicit unique_fd(int value = -1) noexcept : fd(value) {}
    ~unique_fd() { reset(); }
    unique_fd(unique_fd const&) = delete;
    unique_fd& operator=(unique_fd const&) = delete;

    void reset(int value = -1) noexcept
    {
        if (fd >= 0)
            ::close(fd);
        fd = value;
    }

    int get() const noexcept { return fd; }
    explicit operator bool() const noexcept { return fd >= 0; }
};

double sanitize_unit_interval(double value) noexcept
{
    if (!std::isfinite(value))
        return 0.0;
    return (std::min)((std::max)(value, 0.0), 1.0);
}

bool ensure_private_resume_dir(std::string const& path, std::string* error_out = nullptr)
{
    std::error_code ec;
    auto const sym_st = fs::symlink_status(path, ec);
    if (!ec && fs::is_symlink(sym_st))
    {
        if (error_out)
            *error_out = path + ": Symbolic link not allowed";
        return false;
    }
    ec.clear();
    fs::create_directories(path, ec);
    if (ec)
    {
        if (error_out)
            *error_out = path + ": " + ec.message();
        return false;
    }
    unique_fd dir_fd(::open(path.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC));
    if (!dir_fd || ::fchmod(dir_fd.get(), 0700) != 0)
    {
        int const err = errno;
        if (error_out)
            *error_out = path + ": " + std::strerror(err);
        return false;
    }
    if (::access(path.c_str(), W_OK | X_OK) != 0)
    {
        int const err = errno;
        if (error_out)
            *error_out = path + ": " + std::strerror(err);
        return false;
    }
    return true;
}

bool is_usable_directory(std::string const& path)
{
    namespace fs = std::filesystem;
    std::error_code ec;
    fs::create_directories(path, ec);
    return !ec && fs::is_directory(path, ec) && !ec && ::access(path.c_str(), W_OK | X_OK) == 0;
}

std::string prepared_save_path(std::string const& requested, std::string const& fallback)
{
    std::string candidate = normalized_save_path(requested, fallback);
    if (!is_usable_directory(candidate) && is_usable_directory(fallback))
        candidate = fallback;
    return candidate;
}

bool has_flag(lt::torrent_flags_t flags, lt::torrent_flags_t flag)
{
    return bool(flags & flag);
}

std::string portmap_transport_string(lt::portmap_transport transport)
{
    return transport == lt::portmap_transport::upnp ? "UPnP" : "NAT-PMP";
}

// Validates and canonicalizes an optional bind_address. Empty means all
// interfaces; bracketed IPv6 literals ("[::1]") are unwrapped so
// listen_interfaces_setting never produces "[[::1]]:port", and device names,
// unspecified addresses ("0.0.0.0", "::"), IPv6 link-local (fe80::/10) or
// malformed strings are rejected.
bool normalize_bind_address_c(const char* raw, std::string& out)
{
    out.clear();
    if (!raw || !*raw)
        return true;

    std::string candidate = trim_ascii_whitespace(raw);
    if (candidate.empty())
        return true;
    if (candidate.size() >= 2 && candidate.front() == '[' && candidate.back() == ']')
        candidate = candidate.substr(1, candidate.size() - 2);

    lt::error_code ec;
    auto const parsed = lt::make_address(candidate, ec);
    if (ec || parsed.is_unspecified())
        return false;
    if (parsed.is_v6())
    {
        auto const v6 = parsed.to_v6();
        auto const bytes = v6.to_bytes();
        bool const is_link_local = (bytes[0] == 0xfe) && ((bytes[1] & 0xc0) == 0x80);
        if (is_link_local || v6.scope_id() != 0)
            return false;
    }
    out = parsed.to_string();
    return true;
}

bool is_local_address_present(std::string const& bind_address)
{
    if (bind_address.empty())
        return true;

    lt::error_code ec;
    auto const target = lt::make_address(bind_address, ec);
    if (ec)
        return false;

    ifaddrs* head = nullptr;
    if (::getifaddrs(&head) != 0 || !head)
        return false;

    bool found = false;
    for (ifaddrs* cur = head; cur != nullptr; cur = cur->ifa_next)
    {
        if (!cur->ifa_addr || (cur->ifa_flags & IFF_UP) == 0)
            continue;
        if (cur->ifa_addr->sa_family == AF_INET && target.is_v4())
        {
            auto const* sin = reinterpret_cast<sockaddr_in const*>(cur->ifa_addr);
            lt::address_v4::bytes_type bytes{};
            std::memcpy(bytes.data(), &sin->sin_addr, bytes.size());
            if (lt::address_v4(bytes) == target.to_v4())
            {
                found = true;
                break;
            }
        }
        else if (cur->ifa_addr->sa_family == AF_INET6 && target.is_v6())
        {
            auto const* sin6 = reinterpret_cast<sockaddr_in6 const*>(cur->ifa_addr);
            lt::address_v6::bytes_type bytes{};
            std::memcpy(bytes.data(), &sin6->sin6_addr, bytes.size());
            if (lt::address_v6(bytes) == target.to_v6())
            {
                found = true;
                break;
            }
        }
    }
    ::freeifaddrs(head);
    return found;
}

// listen_interfaces expects "ip:port" pairs, with IPv6 literals in brackets.
// An empty bind address keeps the historical behaviour: every interface, IPv4
// and IPv6.
std::string listen_interfaces_setting(int listen_port, std::string const& bind_address)
{
    if (bind_address.empty())
        return "0.0.0.0:" + std::to_string(listen_port) +
               ",[::]:" + std::to_string(listen_port);

    if (bind_address.find(':') == std::string::npos)
        return bind_address + ":" + std::to_string(listen_port);
    return "[" + bind_address + "]:" + std::to_string(listen_port);
}

} // namespace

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
    bool utp_enabled = true;
    bool proxy_allow_dht = false;
    // True when both bind_address and SOCKS5 are active and bind_address is not
    // present on any UP local interface: libtorrent's use_proxy listener binds
    // 0.0.0.0, so the bridge pauses the session itself to stay fail-closed.
    bool bound_interface_down = false;
    // True when vt_fail_close_proxy halted the session due to invalid proxy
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
    std::chrono::steady_clock::time_point last_stats;
    std::chrono::steady_clock::time_point last_resume_save;
    bool resume_save_failed = false;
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
    std::unordered_map<std::string, std::string> disk_errors;
    // Serializes every public entry point: the bridge owns mutable state
    // (errors, portmap, config) and libtorrent calls are synchronous. A caller
    // may therefore use one session from several threads.
    std::mutex mutex;
};

namespace {

// RAII lock for the public `vt_*` entry points. Null-safe, so it can be the
// first statement of a function that still has to validate its arguments.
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

    // vt_session_destroy deletes the object: release the mutex first.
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

// Records a bridge-generated failure together with its explicit VT_ERR_* code.
// Errors coming from libtorrent or POSIX (exception texts, error_code
// messages) use VT_ERR_NONE so the UI classifies them by message.
void set_last_error(vt_session* session, int code, std::string_view message)
{
    session->last_error = std::string(message);
    session->last_error_code = code;
}

// Records the proxy status error with its code; the pair is always updated
// together so a stale code can never outlive its message.
void set_proxy_error(vt_session* session, int code, std::string_view message)
{
    session->proxy_error = std::string(message);
    session->proxy_error_code = code;
}

lt::torrent_handle find_handle(vt_session* session, std::string const& id)
{
    // Fast path: ids are always 40 hex (get_best() truncates a v2 hash to
    // SHA-1). libtorrent indexes v1 hashes, so a v1 id resolves in O(1)
    // without scanning every torrent or allocating a hex string per torrent.
    // A v2-only torrent's truncated hash may not be indexed; the linear
    // fallback below compares get_best() and covers it.
    if (id.size() == 40)
    {
        lt::sha1_hash hash;
        if (from_hex(id, hash.data(), static_cast<std::size_t>(lt::sha1_hash::size())))
        {
            auto handle = session->session->find_torrent(hash);
            if (handle.is_valid())
                return handle;
        }
    }

    std::string lower_id = id;
    for (char& ch : lower_id)
    {
        if (ch >= 'A' && ch <= 'F')
            ch = static_cast<char>(ch - 'A' + 'a');
    }

    for (auto const& handle : session->session->get_torrents())
    {
        try
        {
            if (handle.is_valid() && to_hex(handle.info_hashes().get_best()) == lower_id)
                return handle;
        }
        catch (...)
        {
        }
    }
    return {};
}

constexpr std::size_t removed_ids_limit = 256;

bool is_removed(vt_session const* session, std::string const& id)
{
    return session->removed_ids_set.find(id) != session->removed_ids_set.end();
}

void mark_removed(vt_session* session, std::string const& id)
{
    if (!session->removed_ids_set.insert(id).second)
        return;
    session->removed_ids.push_back(id);
    while (session->removed_ids.size() > removed_ids_limit)
    {
        session->removed_ids_set.erase(session->removed_ids.front());
        session->removed_ids.pop_front();
    }
}

void push_alert_error(vt_session* session, std::string const& message)
{
    if (!session || message.empty())
        return;
    // libtorrent reports some adds twice (sync error + alert): one event.
    if (!session->alert_errors.empty() && session->alert_errors.back() == message)
        return;
    session->alert_errors.push_back(message);
    while (session->alert_errors.size() > vt_session::max_alert_errors)
        session->alert_errors.pop_front();
}

void record_resume_save_result(vt_session* session, bool saved)
{
    if (!session)
        return;
    bool const failed = !saved;
    if (session->resume_save_failed == failed)
        return;
    session->resume_save_failed = failed;
    if (failed)
        push_alert_error(session, "Impossibile salvare i dati di ripresa.");
}

void unmark_removed(vt_session* session, std::string const& id)
{
    session->removed_ids_set.erase(id);
    session->removed_ids.erase(
        std::remove(session->removed_ids.begin(), session->removed_ids.end(), id),
        session->removed_ids.end());
}

void unmark_removed_hashes(vt_session* session, lt::info_hash_t const& hashes)
{
    if (!session)
        return;
    auto const best_id = to_hex(hashes.get_best());
    if (!best_id.empty())
    {
        unmark_removed(session, best_id);
        session->disk_errors.erase(best_id);
    }
    if (hashes.has_v1())
    {
        auto const v1_id = to_hex(hashes.v1);
        if (!v1_id.empty() && v1_id != best_id)
        {
            unmark_removed(session, v1_id);
            session->disk_errors.erase(v1_id);
        }
    }
}

void clear_disk_errors_for_handle(vt_session* session,
                                  lt::torrent_handle const& handle,
                                  std::string const& raw_id = {})
{
    if (!session)
        return;
    if (!raw_id.empty())
        session->disk_errors.erase(raw_id);
    if (!handle.is_valid())
        return;
    try
    {
        auto const hashes = handle.info_hashes();
        auto const best_id = to_hex(hashes.get_best());
        if (!best_id.empty())
            session->disk_errors.erase(best_id);
        if (hashes.has_v1())
        {
            auto const v1_id = to_hex(hashes.v1);
            if (!v1_id.empty())
                session->disk_errors.erase(v1_id);
        }
    }
    catch (...)
    {
    }
}

void invalidate_status_cache(vt_session* session,
                             lt::torrent_handle const& handle,
                             std::string const& raw_id = {})
{
    if (!session)
        return;
    if (!raw_id.empty())
    {
        std::string lowered = raw_id;
        for (char& ch : lowered)
        {
            if (ch >= 'A' && ch <= 'F')
                ch = static_cast<char>(ch - 'A' + 'a');
        }
        session->status_cache.erase(raw_id);
        session->status_cache.erase(lowered);
        session->invalidated_status_ids.insert(lowered);
    }
    if (!handle.is_valid())
        return;
    try
    {
        auto const hashes = handle.info_hashes();
        auto const best_id = to_hex(hashes.get_best());
        if (!best_id.empty())
        {
            session->status_cache.erase(best_id);
            session->invalidated_status_ids.insert(best_id);
        }
        if (hashes.has_v1())
        {
            auto const v1_id = to_hex(hashes.v1);
            if (!v1_id.empty())
            {
                session->status_cache.erase(v1_id);
                session->invalidated_status_ids.insert(v1_id);
            }
        }
    }
    catch (...)
    {
    }
}

void drop_all_peer_connections(vt_session* session);
void reannounce_active_torrents(vt_session* session);

// When both bind_address and SOCKS5 proxy are active, libtorrent 2.1's
// use_proxy path binds its internal proxy listener to 0.0.0.0, ignoring
// listen_interfaces for HTTP tracker SOCKS5 connections and suppressing
// listen_failed_alert when the VPN interface goes down. Enforce fail-closed
// semantics explicitly by pausing the libtorrent session whenever the bound
// local address is absent (or when proxy_config_guard_paused is active), and
// resuming only when all fail-closed guards are clear.
void enforce_bound_proxy_guard(vt_session* session)
{
    if (!session || !session->session)
        return;

    bool const proxy_guarded = (session->proxy_type == 1) || session->proxy_config_guard_paused;
    if (proxy_guarded && !session->bind_address.empty())
    {
        if (!is_local_address_present(session->bind_address))
        {
            session->bound_interface_down = true;
            if (session->listen_error.empty())
                session->listen_error = session->bind_address + ": address not available";
        }
        else if (session->bound_interface_down)
        {
            session->bound_interface_down = false;
            session->listen_error.clear();
        }
    }
    else if (session->bound_interface_down)
    {
        session->bound_interface_down = false;
        if (session->bind_address.empty())
            session->listen_error.clear();
    }

    bool const should_pause = session->bound_interface_down || session->proxy_config_guard_paused;
    if (should_pause)
    {
        if (!session->session_guard_paused)
        {
            session->session_guard_paused = true;
            session->session->pause();
            drop_all_peer_connections(session);
        }
    }
    else if (session->session_guard_paused)
    {
        session->session_guard_paused = false;
        session->session->resume();
        reannounce_active_torrents(session);
    }
}

void reset_portmap_state(vt_session* session)
{
    session->tcp.reset();
    session->udp.reset();
    session->portmap_error.clear();
}

void apply_link_settings(lt::settings_pack& settings,
                         int download_limit_bytes,
                         int upload_limit_bytes,
                         int enable_dht,
                         int enable_upnp,
                         int enable_lsd)
{
    settings.set_int(lt::settings_pack::download_rate_limit, (std::max)(0, download_limit_bytes));
    settings.set_int(lt::settings_pack::upload_rate_limit, (std::max)(0, upload_limit_bytes));
    // Do not drain estimated TCP/IP ACK overhead from payload rate limits, so
    // a tight upload cap cannot throttle high-speed TCP downloads.
    settings.set_bool(lt::settings_pack::rate_limit_ip_overhead, false);
    settings.set_bool(lt::settings_pack::enable_dht, enable_dht != 0);
    settings.set_bool(lt::settings_pack::enable_upnp, enable_upnp != 0);
    settings.set_bool(lt::settings_pack::enable_natpmp, enable_upnp != 0);
    settings.set_bool(lt::settings_pack::enable_lsd, enable_lsd != 0);
}

// Returns false when proxy_type is outside {0, 1}, asks for a proxy without
// a non-empty hostname, or specifies a port outside 1..65535. The caller must
// fail instead of applying a clearnet or default-port configuration: a silent
// fallback would leave the UI showing an active proxy that is not in use (or
// connect to a local service on :1080 that was never configured).
bool configure_proxy_pack(vt_session* session,
                          lt::settings_pack& settings,
                          int proxy_type,
                          const char* hostname,
                          int port,
                          const char* username,
                          const char* password,
                          const char** out_error = nullptr,
                          int* out_error_code = nullptr)
{
    if (proxy_type != 0 && proxy_type != 1)
    {
        if (out_error)
            *out_error = "Parametri non validi";
        if (out_error_code)
            *out_error_code = VT_ERR_INVALID_PARAMS;
        return false;
    }

    if (proxy_type == 1)
    {
        std::string const trimmed_host = trim_ascii_whitespace(hostname ? hostname : "");
        if (trimmed_host.empty())
        {
            if (out_error)
                *out_error = "Host proxy non valido";
            if (out_error_code)
                *out_error_code = VT_ERR_PROXY_HOST_INVALID;
            return false;
        }
        if (port <= 0 || port > 65535)
        {
            if (out_error)
                *out_error = "Porta proxy fuori intervallo (1–65535).";
            if (out_error_code)
                *out_error_code = VT_ERR_PROXY_PORT_INVALID;
            return false;
        }

        session->proxy_type = 1;
        session->proxy_config_guard_paused = false;
        session->proxy_host = trimmed_host;
        session->proxy_port = port;
        session->proxy_user = (username && *username) ? username : "";
        session->proxy_password = (password && *password) ? password : "";
        session->proxy_error.clear();
        session->proxy_error_code = VT_ERR_NONE;

        // libtorrent offers username/password authentication only when the
        // proxy type is socks5_pw AND the username is non-empty
        // (socks5_stream.hpp sends the no-auth method when m_user is empty).
        // A password without a username therefore cannot authenticate.
        session->proxy_auth = !session->proxy_user.empty();
        settings.set_int(lt::settings_pack::proxy_type,
                         session->proxy_auth ? lt::settings_pack::socks5_pw
                                             : lt::settings_pack::socks5);
        settings.set_str(lt::settings_pack::proxy_hostname, session->proxy_host);
        settings.set_int(lt::settings_pack::proxy_port, session->proxy_port);
        settings.set_str(lt::settings_pack::proxy_username, session->proxy_user);
        settings.set_str(lt::settings_pack::proxy_password, session->proxy_password);

        // Leak prevention: all tracker and peer traffic routed through SOCKS5 proxy
        settings.set_bool(lt::settings_pack::proxy_tracker_connections, true);
        settings.set_bool(lt::settings_pack::proxy_peer_connections, true);
        settings.set_bool(lt::settings_pack::proxy_hostnames, true);

        // Enforce strict anonymous mode: if the proxy fails, libtorrent never
        // falls back to the clearnet adapter. Existing connections are dropped
        // by the caller (see drop_all_peer_connections).
        settings.set_bool(lt::settings_pack::anonymous_mode, true);

        // With SOCKS5 active, router UPnP/NAT-PMP mapping is always disabled.
        // DHT is disabled by default (libtorrent resolves dht_bootstrap_nodes
        // via the system DNS resolver even with proxy_hostnames and
        // anonymous_mode), unless the user explicitly opts in via proxy_allow_dht.
        bool const allow_dht_over_proxy = session->dht_enabled && session->proxy_allow_dht;
        settings.set_bool(lt::settings_pack::enable_dht, allow_dht_over_proxy);
        settings.set_bool(lt::settings_pack::enable_upnp, false);
        settings.set_bool(lt::settings_pack::enable_natpmp, false);
        if (!allow_dht_over_proxy)
            session->dht_nodes = 0;
        reset_portmap_state(session);
    }
    else
    {
        session->proxy_type = 0;
        session->proxy_config_guard_paused = false;
        session->proxy_auth = false;
        session->proxy_host.clear();
        session->proxy_port = 0;
        session->proxy_user.clear();
        session->proxy_password.clear();
        session->proxy_error.clear();
        session->proxy_error_code = VT_ERR_NONE;

        settings.set_int(lt::settings_pack::proxy_type, lt::settings_pack::none);
        settings.set_str(lt::settings_pack::proxy_hostname, "");
        settings.set_str(lt::settings_pack::proxy_username, "");
        settings.set_str(lt::settings_pack::proxy_password, "");
        settings.set_bool(lt::settings_pack::anonymous_mode, false);

        // Restore DHT and UPnP / NAT-PMP settings according to session preferences
        settings.set_bool(lt::settings_pack::enable_dht, session->dht_enabled);
        settings.set_bool(lt::settings_pack::enable_upnp, session->upnp_enabled);
        settings.set_bool(lt::settings_pack::enable_natpmp, session->upnp_enabled);
        reset_portmap_state(session);
    }
    return true;
}

// Applying proxy settings does not reconnect the peers that were established
// before the change: libtorrent keeps serving them over the old path. Drop
// them explicitly, so enabling a proxy cannot leave a transfer running from
// the real address (the "fail-closed" promise of the SOCKS5 feature).
void drop_all_peer_connections(vt_session* session)
{
    if (!session || !session->session)
        return;
    try
    {
        for (auto handle : session->session->get_torrents())
        {
            if (handle.is_valid())
                handle.clear_peers();
        }
    }
    catch (...)
    {
    }
}

void reannounce_active_torrents(vt_session* session)
{
    if (!session || !session->session)
        return;
    if (session->session_guard_paused
        || session->bound_interface_down
        || session->proxy_config_guard_paused)
    {
        return;
    }
    if (!session->bind_address.empty()
        && !is_local_address_present(session->bind_address))
    {
        return;
    }

    bool const dht_active = session->dht_enabled
        && ((session->proxy_type == 0) || session->proxy_allow_dht);

    try
    {
        for (auto const& handle : session->session->get_torrents())
        {
            try
            {
                if (!handle.is_valid())
                    continue;
                if (has_flag(handle.flags(), lt::torrent_flags::paused))
                    continue;
                handle.force_reannounce(
                    0,
                    lt::torrent_handle::ignore_min_interval
                        | lt::torrent_handle::high_priority);
                if (dht_active)
                    handle.force_dht_announce();
            }
            catch (...)
            {
            }
        }
    }
    catch (...)
    {
    }
}

std::string format_peer_flags(lt::peer_info const& peer)
{
    std::string flags;
    bool const interesting = bool(peer.flags & lt::peer_info::interesting);
    bool const remote_choked = bool(peer.flags & lt::peer_info::remote_choked);
    bool const remote_interested = bool(peer.flags & lt::peer_info::remote_interested);
    bool const choked = bool(peer.flags & lt::peer_info::choked);

    if (interesting)
        flags += remote_choked ? 'd' : 'D';
    if (remote_interested)
        flags += choked ? 'u' : 'U';
    if (bool(peer.flags & lt::peer_info::optimistic_unchoke))
        flags += 'O';
    if (bool(peer.flags & lt::peer_info::seed))
        flags += 'S';
    if (!bool(peer.flags & lt::peer_info::outgoing_connection))
        flags += 'I';
    if (bool(peer.flags & lt::peer_info::utp_socket))
        flags += 'P';
    if (bool(peer.flags & (lt::peer_info::rc4_encrypted
                           | lt::peer_info::plaintext_encrypted
                           | lt::peer_info::ssl_socket)))
        flags += 'E';
    return flags;
}

std::string format_peer_source(lt::peer_info const& peer)
{
    if (bool(peer.source & lt::peer_info::lsd))
        return "LSD";
    if (bool(peer.source & lt::peer_info::pex))
        return "PEX";
    if (bool(peer.source & lt::peer_info::dht))
        return "DHT";
    if (bool(peer.source & lt::peer_info::tracker))
        return "Tracker";
    return "";
}

int add_torrent_common(vt_session* session,
                       lt::add_torrent_params& params,
                       const char* save_path,
                       int paused,
                       int sequential)
{
    // An unusable destination is reported, not silently replaced with the
    // session default: the user would find the torrent in a folder they did not
    // choose. (Loading resume data still uses prepared_save_path: there the
    // original folder may legitimately be gone.)
    std::string const requested = save_path && *save_path ? save_path : session->default_save_path;
    std::string const destination = normalized_save_path(requested, session->default_save_path);
    if (!is_usable_directory(destination))
    {
        set_last_error(session, VT_ERR_DESTINATION_NOT_WRITABLE, "La cartella di destinazione non è scrivibile.");
        return -1;
    }
    params.save_path = destination;
    params.flags |= lt::torrent_flags::duplicate_is_error;
    // The active-torrent limit is enforced by libtorrent's auto-manager, which
    // only acts on auto-managed torrents. A torrent the user wants paused must
    // leave auto-management, otherwise the manager would start it again on the
    // next recalculation.
    if (paused)
    {
        params.flags |= lt::torrent_flags::paused;
        params.flags &= ~lt::torrent_flags::auto_managed;
    }
    else
    {
        params.flags &= ~lt::torrent_flags::paused;
        params.flags |= lt::torrent_flags::auto_managed;
    }
    if (sequential)
        params.flags |= lt::torrent_flags::sequential_download;

    auto const added_hashes = params.info_hashes;
    lt::error_code add_ec;
    auto const added_handle = session->session->add_torrent(std::move(params), add_ec);
    if (add_ec)
    {
        set_last_error(session, VT_ERR_NONE, add_ec.message());
        return -1;
    }
    unmark_removed_hashes(session, added_hashes);
    if (added_handle.is_valid())
    {
        try
        {
            unmark_removed_hashes(session, added_handle.info_hashes());
        }
        catch (...)
        {
        }
    }
    return 0;
}

bool write_resume_impl(std::string const& resume_dir, lt::add_torrent_params const& params)
{
    // An empty resume directory has no meaning: joining it with "<hash>.resume"
    // would write into the process working directory instead of failing.
    if (resume_dir.empty())
        return false;

    try
    {
        std::error_code sym_ec;
        if (fs::is_symlink(fs::symlink_status(resume_dir, sym_ec)))
            return false;

        auto buffer = lt::write_resume_data_buf(params);
        auto id = to_hex(params.info_hashes.get_best());
        if (id.empty())
            return false;

        fs::path final_path = fs::path(resume_dir) / (id + ".resume");
        fs::path tmp_path = final_path;
        tmp_path += ".tmp";

        // Open no-follow with 0600 permissions, write all bytes, and fsync on
        // the same descriptor before atomic rename so symlinks cannot be
        // followed and resume files (which hold tracker URLs and names) are
        // private to the user.
        auto write_and_sync_file = [&]() -> bool {
            unique_fd fd(::open(
                tmp_path.c_str(),
                O_WRONLY | O_CREAT | O_TRUNC | O_NOFOLLOW | O_CLOEXEC,
                0600));
            if (!fd)
                return false;
            ::fchmod(fd.get(), 0600);
            char const* ptr = buffer.data();
            std::size_t remaining = buffer.size();
            while (remaining > 0)
            {
                ssize_t const written = ::write(fd.get(), ptr, remaining);
                if (written < 0)
                {
                    if (errno == EINTR)
                        continue;
                    return false;
                }
                ptr += written;
                remaining -= static_cast<std::size_t>(written);
            }
            return ::fsync(fd.get()) == 0;
        };

        // The directory is created once with the session; recreate it only if
        // it disappeared, so the periodic save does not hit the filesystem.
        if (!write_and_sync_file())
        {
            if (!ensure_private_resume_dir(resume_dir) || !write_and_sync_file())
            {
                std::error_code remove_ec;
                fs::remove(tmp_path, remove_ec);
                return false;
            }
        }

        std::error_code ec;
        fs::rename(tmp_path, final_path, ec);
        if (ec)
        {
            fs::remove(tmp_path, ec);
            return false;
        }

        // Hybrid torrents added from a v1-only magnet switch get_best() from
        // v1 to truncated v2 once metadata arrives: clean up any earlier
        // <v1>.resume so restarts and removals stay consistent.
        if (params.info_hashes.has_v1() && params.info_hashes.has_v2())
        {
            auto const v1_id = to_hex(params.info_hashes.v1);
            if (!v1_id.empty() && v1_id != id)
            {
                std::error_code stale_ec;
                fs::remove(fs::path(resume_dir) / (v1_id + ".resume"), stale_ec);
            }
        }

        // Persist the directory entry too, so the new name survives a crash,
        // and keep the directory forced to 0700 without following symlinks.
        unique_fd dir_fd(::open(resume_dir.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC));
        if (!dir_fd)
            return false;
        if (::fchmod(dir_fd.get(), 0700) != 0)
            return false;
        return ::fsync(dir_fd.get()) == 0;
    }
    catch (...)
    {
        return false;
    }
}

void append_torrent_json(std::ostringstream& out,
                         lt::torrent_status const& status,
                         std::string const& fallback_disk_error)
{
    std::int64_t total_size = status.total;
    if (total_size <= 0)
        total_size = status.total_done;

    std::int64_t size = (status.has_metadata && status.total_wanted > 0) ? status.total_wanted : total_size;
    std::int64_t downloaded = (status.has_metadata && status.total_wanted > 0) ? status.total_wanted_done : status.total_done;

    // When the user deselects every file ("Nessuno", total_wanted == 0) on an
    // incomplete torrent, libtorrent transitions to `is_finished = true`
    // (`state_t::finished`) because 0 wanted pieces remain. Do not report that
    // as a 100% completed download unless all torrent bytes are actually on disk.
    bool const has_all_data = total_size > 0 && status.total_done >= total_size;
    bool const all_skipped_incomplete = status.has_metadata && status.total_wanted == 0 && !has_all_data;
    bool const reported_finished = !all_skipped_incomplete && (status.is_finished || status.is_seeding);
    bool const reported_seeding = !all_skipped_incomplete && status.is_seeding;
    double const progress = sanitize_unit_interval(all_skipped_incomplete ? 0.0 : double(status.progress));

    std::int64_t remaining = (std::max)(std::int64_t(0), size - downloaded);
    std::int64_t eta = -1;
    if (reported_finished || reported_seeding)
        eta = 0;
    else if (status.download_payload_rate > 0)
        eta = remaining / status.download_payload_rate;

    std::int64_t const uploaded_bytes = (std::max)(
        std::int64_t(0),
        status.all_time_upload > 0 ? status.all_time_upload : status.total_payload_upload);

    // Never divide by status.total_download (which includes handshake/request
    // protocol chatter and resets on pause, causing pure seeders to jump past
    // seedRatioLimit on the very first uploaded block).
    double ratio = 0.0;
    if (status.all_time_download > 0)
        ratio = double(uploaded_bytes) / double(status.all_time_download);
    else if (has_all_data)
        ratio = double(uploaded_bytes) / double(total_size);
    if (!std::isfinite(ratio) || ratio < 0.0)
        ratio = 0.0;

    out << "{";
    out << "\"id\":\"" << torrent_id(status) << "\",";
    out << "\"name\":\"" << json_escape(status.name) << "\",";
    out << "\"state_code\":" << static_cast<int>(status.state) << ",";
    out << "\"progress\":" << std::fixed << std::setprecision(5) << progress << ",";
    out << "\"size\":" << size << ",";
    out << "\"downloaded\":" << downloaded << ",";
    out << "\"uploaded\":" << uploaded_bytes << ",";
    out << "\"download_rate\":" << status.download_payload_rate << ",";
    out << "\"upload_rate\":" << status.upload_payload_rate << ",";
    out << "\"peers\":" << status.num_peers << ",";
    out << "\"seeds\":" << status.num_seeds << ",";
    out << "\"eta\":" << eta << ",";
    out << "\"finished\":" << (reported_finished ? "true" : "false") << ",";
    out << "\"seeding\":" << (reported_seeding ? "true" : "false") << ",";
    out << "\"paused\":" << (has_flag(status.flags, lt::torrent_flags::paused) ? "true" : "false") << ",";
    // paused + auto_managed is the queued state: libtorrent's auto-manager pauses
    // the torrents that do not fit in `active_limit`.
    out << "\"auto_managed\":" << (has_flag(status.flags, lt::torrent_flags::auto_managed) ? "true" : "false") << ",";
    out << "\"sequential\":" << (has_flag(status.flags, lt::torrent_flags::sequential_download) ? "true" : "false") << ",";
    out << "\"has_metadata\":" << (status.has_metadata ? "true" : "false") << ",";
    out << "\"save_path\":\"" << json_escape(status.save_path) << "\",";
    out << "\"ratio\":" << std::fixed << std::setprecision(3) << ratio << ",";
    out << "\"added\":" << static_cast<long long>(status.added_time) << ",";
    // Per-torrent rate limits in bytes per second; -1 means unlimited. They are
    // set through vt_set_torrent_limits and are not part of the resume data.
    out << "\"download_limit\":" << status.download_limit << ",";
    out << "\"upload_limit\":" << status.upload_limit << ",";
    std::string error_message;
    if (status.errc)
        error_message = status.errc.message();
    else if (!fallback_disk_error.empty())
        error_message = fallback_disk_error;
    out << "\"error\":\"" << json_escape(error_message) << "\"";
    out << "}";
}

} // namespace

extern "C" {

// Kept for callers built against the previous ABI: same behaviour as v4 with
// the historical 400-connection default.
vt_session* vt_session_create_configured_v3(const char* download_dir,
                                            const char* resume_dir,
                                            int listen_port,
                                            int download_limit_bytes,
                                            int upload_limit_bytes,
                                            int enable_dht,
                                            int enable_pex,
                                            int enable_lsd,
                                            int enable_upnp,
                                            int enable_utp,
                                            const char* bind_address,
                                            int proxy_type,
                                            const char* proxy_host,
                                            int proxy_port,
                                            const char* proxy_user,
                                            const char* proxy_password,
                                            int enable_proxy_dht,
                                            int max_active,
                                            const char* app_version,
                                            char** error_message)
{
    return vt_session_create_configured_v4(
        download_dir,
        resume_dir,
        listen_port,
        download_limit_bytes,
        upload_limit_bytes,
        enable_dht,
        enable_pex,
        enable_lsd,
        enable_upnp,
        enable_utp,
        bind_address,
        proxy_type,
        proxy_host,
        proxy_port,
        proxy_user,
        proxy_password,
        enable_proxy_dht,
        max_active,
        400,
        app_version,
        error_message);
}

vt_session* vt_session_create_configured_v4(const char* download_dir,
                                            const char* resume_dir,
                                            int listen_port,
                                            int download_limit_bytes,
                                            int upload_limit_bytes,
                                            int enable_dht,
                                            int enable_pex,
                                            int enable_lsd,
                                            int enable_upnp,
                                            int enable_utp,
                                            const char* bind_address,
                                            int proxy_type,
                                            const char* proxy_host,
                                            int proxy_port,
                                            const char* proxy_user,
                                            const char* proxy_password,
                                            int enable_proxy_dht,
                                            int max_active,
                                            int connections_limit,
                                            const char* app_version,
                                            char** error_message)
{
    if (error_message)
        *error_message = nullptr;

    try
    {
        if (proxy_type != 0 && proxy_type != 1)
        {
            if (error_message)
                *error_message = ::strdup("Parametri non validi");
            return nullptr;
        }

        auto session = std::make_unique<vt_session>();
        session->default_save_path = download_dir ? download_dir : "";
        session->resume_dir = resume_dir ? resume_dir : "";
        session->listen_port = (listen_port > 0 && listen_port <= 65535) ? listen_port : 6881;
        session->max_active = max_active > 0 ? max_active : 0;
        // 0 would mean "no connections" in libtorrent: keep the previous default.
        session->connections_limit = connections_limit > 0 ? connections_limit : 400;
        if (!normalize_bind_address_c(bind_address, session->bind_address))
        {
            if (error_message)
                *error_message = ::strdup("Parametri non validi");
            return nullptr;
        }
        session->dht_enabled = enable_dht != 0;
        session->upnp_enabled = enable_upnp != 0;
        session->utp_enabled = enable_utp != 0;
        session->proxy_allow_dht = enable_proxy_dht != 0;

        auto ensure_directory = [&](std::string const& path) {
            std::error_code ec;
            fs::create_directories(path, ec);
            if (ec)
            {
                if (error_message)
                    *error_message = ::strdup((path + ": " + ec.message()).c_str());
                return false;
            }
            if (!fs::is_directory(path, ec) || ec)
            {
                if (error_message)
                    *error_message = ::strdup((path + ": Not a directory").c_str());
                return false;
            }
            if (::access(path.c_str(), W_OK | X_OK) != 0)
            {
                int const err = errno;
                if (error_message)
                    *error_message = ::strdup((path + ": " + std::strerror(err)).c_str());
                return false;
            }
            return true;
        };

        if (!session->default_save_path.empty()
            && !ensure_directory(session->default_save_path))
            return nullptr;
        if (!session->resume_dir.empty())
        {
            std::string resume_err;
            if (!ensure_private_resume_dir(session->resume_dir, &resume_err))
            {
                if (error_message)
                    *error_message = ::strdup(resume_err.c_str());
                return nullptr;
            }
        }

        std::string const version_str = (app_version && *app_version) ? app_version : "1.21.2";
        lt::settings_pack settings;
        settings.set_str(lt::settings_pack::user_agent,
                         "Vertex/" + version_str + " libtorrent/" LIBTORRENT_VERSION);
        settings.set_str(lt::settings_pack::peer_fingerprint,
                         vertex::peer_fingerprint_from_version(version_str));
        settings.set_int(lt::settings_pack::alert_mask,
                         int(static_cast<std::uint32_t>(lt::alert_category::error |
                                                        lt::alert_category::storage |
                                                        lt::alert_category::status |
                                                        lt::alert_category::port_mapping)));
        settings.set_str(lt::settings_pack::listen_interfaces,
                         listen_interfaces_setting(session->listen_port, session->bind_address));
        if (!session->bind_address.empty())
        {
            settings.set_str(lt::settings_pack::outgoing_interfaces, session->bind_address);
        }
        bool const effective_dht = session->dht_enabled
            && ((proxy_type != 1) || session->proxy_allow_dht);
        apply_link_settings(settings, download_limit_bytes, upload_limit_bytes,
                            effective_dht ? 1 : 0, enable_upnp, enable_lsd);
        settings.set_bool(lt::settings_pack::enable_outgoing_utp, session->utp_enabled);
        settings.set_bool(lt::settings_pack::enable_incoming_utp, session->utp_enabled);
        settings.set_int(lt::settings_pack::mixed_mode_algorithm, lt::settings_pack::prefer_tcp);
        settings.set_int(lt::settings_pack::listen_queue_size, 32);
        if (proxy_type == 1)
        {
            // Configure SOCKS5 and anonymous_mode in the initial settings_pack
            // BEFORE starting lt::session and loading resume files, so no packet
            // can leave over clearnet during startup. A missing host or invalid
            // port is an error, not a reason to start in clearnet or on :1080.
            const char* proxy_config_error = nullptr;
            int proxy_config_code = VT_ERR_NONE;
            if (!configure_proxy_pack(session.get(), settings, proxy_type, proxy_host,
                                      proxy_port, proxy_user, proxy_password, &proxy_config_error,
                                      &proxy_config_code))
            {
                if (error_message)
                {
                    *error_message = ::strdup(
                        proxy_config_error ? proxy_config_error : "Host proxy non valido");
                }
                return nullptr;
            }
        }
        settings.set_str(lt::settings_pack::dht_bootstrap_nodes,
                         "router.bittorrent.com:6881,dht.libtorrent.org:25401,"
                         "dht.transmissionbt.com:6881,router.utorrent.com:6881");
        settings.set_int(lt::settings_pack::connections_limit, session->connections_limit);
        int const active_limit_value = max_active > 0 ? max_active : -1;
        settings.set_int(lt::settings_pack::active_limit, active_limit_value);
        settings.set_int(lt::settings_pack::active_downloads, active_limit_value);
        settings.set_int(lt::settings_pack::active_seeds, active_limit_value);
        settings.set_bool(lt::settings_pack::dont_count_slow_torrents, false);
        settings.set_int(lt::settings_pack::alert_queue_size, 4096);
        settings.set_int(lt::settings_pack::stop_tracker_timeout, 1);
        settings.set_bool(lt::settings_pack::announce_to_all_tiers, true);
        settings.set_bool(lt::settings_pack::announce_to_all_trackers, true);

        // Do not use the implicit default plugin list: ut_pex must be
        // controllable per session. ut_metadata is required for magnet links
        // and smart_ban keeps corrupt peers out.
        lt::session_params params(std::move(settings), {});
        session->session = std::make_unique<lt::session>(std::move(params));
        session->session->add_extension(&lt::create_ut_metadata_plugin);
        session->session->add_extension(&lt::create_smart_ban_plugin);
        if (enable_pex != 0)
            session->session->add_extension(&lt::create_ut_pex_plugin);
        session->dht_metric_index = lt::find_metric_idx("dht.dht_nodes");
        // Resolve the counters exposed by the statistics tab and the DHT popover
        // once, so the alert handler only does indexed reads. A missing counter
        // stays at -1 and is reported as null instead of failing the decode.
        auto& idx = session->stats_idx;
        idx.peers_connected.index = lt::find_metric_idx("peer.num_peers_connected");
        idx.peers_tcp.index = lt::find_metric_idx("peer.num_tcp_peers");
        idx.peers_utp.index = lt::find_metric_idx("peer.num_utp_peers");
        idx.payload_up.index = lt::find_metric_idx("net.sent_payload_bytes");
        idx.payload_down.index = lt::find_metric_idx("net.recv_payload_bytes");
        idx.ip_overhead_up.index = lt::find_metric_idx("net.sent_ip_overhead_bytes");
        idx.ip_overhead_down.index = lt::find_metric_idx("net.recv_ip_overhead_bytes");
        idx.disk_queue.index = lt::find_metric_idx("disk.queued_disk_jobs");
        idx.disk_cached.index = lt::find_metric_idx("disk.cached_blocks");
        idx.utp_loss.index = lt::find_metric_idx("utp.utp_packet_loss");
        idx.utp_timeout.index = lt::find_metric_idx("utp.utp_timeout");
        idx.tracker_queued.index = lt::find_metric_idx("tracker.num_queued_tracker_announces");
        idx.dht_nodes.index = session->dht_metric_index;
        idx.dht_torrents.index = lt::find_metric_idx("dht.dht_torrents");
        idx.dht_peers.index = lt::find_metric_idx("dht.dht_peers");
        idx.dht_messages_in.index = lt::find_metric_idx("dht.dht_messages_in");
        idx.dht_messages_out.index = lt::find_metric_idx("dht.dht_messages_out");
        idx.dht_bytes_in.index = lt::find_metric_idx("dht.dht_bytes_in");
        idx.dht_bytes_out.index = lt::find_metric_idx("dht.dht_bytes_out");
        idx.dht_invalid_announce.index = lt::find_metric_idx("dht.dht_invalid_announce");
        idx.dht_node_cache.index = lt::find_metric_idx("dht.dht_node_cache");
        session->last_stats = std::chrono::steady_clock::now();
        session->last_resume_save = std::chrono::steady_clock::now();
        enforce_bound_proxy_guard(session.get());

        if (!session->resume_dir.empty())
        {
            // A resume file that cannot be parsed would be retried at every
            // startup and never reported. Move it aside instead, so it stops
            // being read and the problem is visible in the folder.
            auto quarantine = [](fs::path const& path) {
                std::error_code qec;
                fs::path target = path;
                target += ".bad";
                fs::rename(path, target, qec);
            };

            std::error_code ec;
            fs::directory_iterator it(session->resume_dir, ec);
            fs::directory_iterator const end;
            for (; !ec && it != end; it.increment(ec))
            {
                auto const entry_path = it->path();
                // symlink_status does not follow links: a symlink named
                // *.resume must never make the bridge read another file.
                std::error_code type_ec;
                if (!fs::is_regular_file(fs::symlink_status(entry_path, type_ec))
                    || type_ec || entry_path.extension() != ".resume")
                    continue;

                try
                {
                    // Open no-follow with an RAII descriptor guard and bound
                    // the read on the file descriptor itself so neither a
                    // swapped symlink, a growing file, nor an allocation
                    // exception can leak an fd or exceed MAX_RESUME_FILE.
                    constexpr std::size_t MAX_RESUME_FILE = 10 * 1024 * 1024; // 10 MiB
                    unique_fd fd(::open(entry_path.c_str(), O_RDONLY | O_NOFOLLOW | O_CLOEXEC));
                    if (!fd)
                        continue;

                    struct stat st{};
                    if (::fstat(fd.get(), &st) != 0 || !S_ISREG(st.st_mode)
                        || st.st_size <= 0
                        || static_cast<std::uintmax_t>(st.st_size) > MAX_RESUME_FILE)
                    {
                        bool const bad_size = S_ISREG(st.st_mode)
                            && (st.st_size <= 0
                                || static_cast<std::uintmax_t>(st.st_size) > MAX_RESUME_FILE);
                        fd.reset();
                        if (bad_size)
                            quarantine(entry_path);
                        continue;
                    }

                    std::vector<char> data;
                    data.reserve(static_cast<std::size_t>(st.st_size));
                    char chunk[65536];
                    bool read_failed = false;
                    while (true)
                    {
                        ssize_t const n = ::read(fd.get(), chunk, sizeof(chunk));
                        if (n < 0)
                        {
                            if (errno == EINTR)
                                continue;
                            read_failed = true;
                            break;
                        }
                        if (n == 0)
                            break;
                        if (data.size() + static_cast<std::size_t>(n) > MAX_RESUME_FILE)
                        {
                            read_failed = true;
                            break;
                        }
                        data.insert(data.end(), chunk, chunk + n);
                    }
                    fd.reset();

                    if (read_failed || data.empty() || data.size() > MAX_RESUME_FILE)
                    {
                        quarantine(entry_path);
                        continue;
                    }

                    lt::error_code resume_ec;
                    auto params = lt::read_resume_data(
                        lt::span<char const>(data.data(), static_cast<int>(data.size())), resume_ec);
                    if (resume_ec)
                    {
                        quarantine(entry_path);
                        continue;
                    }

                    params.save_path = prepared_save_path(params.save_path, session->default_save_path);
                    // The resume data carries the flags of the last session: a
                    // torrent that was queued must stay queued, and one paused by
                    // the user must stay paused (no auto_managed).
                    lt::error_code add_ec;
                    session->session->add_torrent(std::move(params), add_ec);
                    if (add_ec && add_ec != lt::errors::duplicate_torrent)
                        quarantine(entry_path);
                }
                catch (...)
                {
                }
            }
        }

        return session.release();
    }
    catch (std::exception const& e)
    {
        if (error_message)
            *error_message = ::strdup(e.what());
        return nullptr;
    }
    catch (...)
    {
        if (error_message)
            *error_message = ::strdup("Errore sconosciuto");
        return nullptr;
    }
}

vt_session* vt_session_create_configured_v2(const char* download_dir,
                                            const char* resume_dir,
                                            int listen_port,
                                            int download_limit_bytes,
                                            int upload_limit_bytes,
                                            int enable_dht,
                                            int enable_pex,
                                            int enable_lsd,
                                            int enable_upnp,
                                            int enable_utp,
                                            const char* bind_address,
                                            int proxy_type,
                                            const char* proxy_host,
                                            int proxy_port,
                                            const char* proxy_user,
                                            const char* proxy_password,
                                            int max_active,
                                            const char* app_version,
                                            char** error_message)
{
    return vt_session_create_configured_v3(
        download_dir,
        resume_dir,
        listen_port,
        download_limit_bytes,
        upload_limit_bytes,
        enable_dht,
        enable_pex,
        enable_lsd,
        enable_upnp,
        enable_utp,
        bind_address,
        proxy_type,
        proxy_host,
        proxy_port,
        proxy_user,
        proxy_password,
        0,
        max_active,
        app_version,
        error_message
    );
}

vt_session* vt_session_create_configured_ex(const char* download_dir,
                                            const char* resume_dir,
                                            int listen_port,
                                            int download_limit_bytes,
                                            int upload_limit_bytes,
                                            int enable_dht,
                                            int enable_pex,
                                            int enable_lsd,
                                            int enable_upnp,
                                            const char* bind_address,
                                            int proxy_type,
                                            const char* proxy_host,
                                            int proxy_port,
                                            const char* proxy_user,
                                            const char* proxy_password,
                                            int max_active,
                                            const char* app_version,
                                            char** error_message)
{
    return vt_session_create_configured_v2(
        download_dir,
        resume_dir,
        listen_port,
        download_limit_bytes,
        upload_limit_bytes,
        enable_dht,
        enable_pex,
        enable_lsd,
        enable_upnp,
        1,
        bind_address,
        proxy_type,
        proxy_host,
        proxy_port,
        proxy_user,
        proxy_password,
        max_active,
        app_version,
        error_message
    );
}

vt_session* vt_session_create_configured(const char* download_dir,
                                         const char* resume_dir,
                                         int listen_port,
                                         int download_limit_bytes,
                                         int upload_limit_bytes,
                                         int enable_dht,
                                         int enable_pex,
                                         int enable_lsd,
                                         int enable_upnp,
                                         const char* bind_address,
                                         int proxy_type,
                                         const char* proxy_host,
                                         int proxy_port,
                                         const char* proxy_user,
                                         const char* proxy_password,
                                         const char* app_version,
                                         char** error_message)
{
    return vt_session_create_configured_ex(
        download_dir,
        resume_dir,
        listen_port,
        download_limit_bytes,
        upload_limit_bytes,
        enable_dht,
        enable_pex,
        enable_lsd,
        enable_upnp,
        bind_address,
        proxy_type,
        proxy_host,
        proxy_port,
        proxy_user,
        proxy_password,
        0,
        app_version,
        error_message
    );
}

vt_session* vt_session_create_full(const char* download_dir,
                                   const char* resume_dir,
                                   int listen_port,
                                   int download_limit_bytes,
                                   int upload_limit_bytes,
                                   int enable_dht,
                                   int enable_pex,
                                   int enable_lsd,
                                   int enable_upnp,
                                   const char* bind_address,
                                   char** error_message)
{
    return vt_session_create_configured(
        download_dir,
        resume_dir,
        listen_port,
        download_limit_bytes,
        upload_limit_bytes,
        enable_dht,
        enable_pex,
        enable_lsd,
        enable_upnp,
        bind_address,
        0,
        nullptr,
        0,
        nullptr,
        nullptr,
        nullptr,
        error_message
    );
}

void vt_session_destroy(vt_session* session)
{
    if (!session)
        return;
    VT_LOCK_SESSION(session);

    try
    {
        // Only wait for resume data of torrents that are still in the session
        // and either need saving or do not yet have a resume file on disk.
        // Stale alerts from removed torrents must neither recreate their files
        // nor decrement the pending counter.
        std::set<std::string> requested_ids;

        // Drain any save_resume_data_alert already posted before shutdown
        // (for instance by vt_set_file_priority, vt_set_trackers, vt_control or
        // the periodic timer). libtorrent clears need_save_resume_data() as soon
        // as the alert is posted, so skipping this drain would lose updates made
        // right before Cmd-Q. Run the same drain again right after inspecting
        // get_torrents() to close the micro-race where libtorrent posts an
        // in-flight save_resume_data_alert between the initial pop_alerts() and
        // handle.need_save_resume_data() while pending == 0.
        auto drain_ready_resume_alerts = [&](int* pending_counter) {
            std::vector<lt::alert*> pre_alerts;
            session->session->pop_alerts(&pre_alerts);
            for (auto* alert : pre_alerts)
            {
                if (auto* saved = lt::alert_cast<lt::save_resume_data_alert>(alert))
                {
                    auto const id = to_hex(saved->params.info_hashes.get_best());
                    if (!id.empty() && !is_removed(session, id) && saved->handle.is_valid())
                        record_resume_save_result(
                            session, write_resume_impl(session->resume_dir, saved->params));
                    if (requested_ids.erase(id) > 0 && pending_counter)
                        --(*pending_counter);
                }
                else if (auto* meta = lt::alert_cast<lt::metadata_received_alert>(alert))
                {
                    if (meta->handle.is_valid())
                    {
                        try
                        {
                            auto const hashes = meta->handle.info_hashes();
                            unmark_removed_hashes(session, hashes);
                            auto const id = to_hex(hashes.get_best());
                            if (!id.empty() && !is_removed(session, id))
                            {
                                meta->handle.save_resume_data(lt::torrent_handle::save_info_dict);
                                if (requested_ids.insert(id).second && pending_counter)
                                    ++(*pending_counter);
                            }
                        }
                        catch (...)
                        {
                        }
                    }
                }
                else if (auto* prio = lt::alert_cast<lt::file_prio_alert>(alert))
                {
                    if (prio->handle.is_valid())
                    {
                        try
                        {
                            auto const id = to_hex(prio->handle.info_hashes().get_best());
                            if (!id.empty() && !is_removed(session, id))
                            {
                                prio->handle.save_resume_data(lt::torrent_handle::save_info_dict);
                                if (requested_ids.insert(id).second && pending_counter)
                                    ++(*pending_counter);
                            }
                        }
                        catch (...)
                        {
                        }
                    }
                }
                else if (auto* moved = lt::alert_cast<lt::storage_moved_alert>(alert))
                {
                    if (moved->handle.is_valid())
                    {
                        try
                        {
                            auto const id = to_hex(moved->handle.info_hashes().get_best());
                            if (!id.empty() && !is_removed(session, id))
                            {
                                moved->handle.save_resume_data(lt::torrent_handle::save_info_dict);
                                if (requested_ids.insert(id).second && pending_counter)
                                    ++(*pending_counter);
                            }
                        }
                        catch (...)
                        {
                        }
                    }
                }
            }
        };

        drain_ready_resume_alerts(nullptr);

        for (auto const& handle : session->session->get_torrents())
        {
            try
            {
                if (!handle.is_valid())
                    continue;

                auto id = to_hex(handle.info_hashes().get_best());
                if (id.empty() || is_removed(session, id) || requested_ids.count(id) > 0)
                    continue;

                bool resume_exists = false;
                if (!session->resume_dir.empty())
                {
                    std::error_code ec;
                    auto const st = fs::symlink_status(
                        fs::path(session->resume_dir) / (id + ".resume"), ec);
                    resume_exists = !ec && fs::is_regular_file(st);
                }
                if (!handle.need_save_resume_data() && resume_exists)
                    continue;

                handle.save_resume_data(lt::torrent_handle::save_info_dict);
                requested_ids.insert(id);
            }
            catch (...)
            {
            }
        }

        int pending = int(requested_ids.size());
        drain_ready_resume_alerts(&pending);
        auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(2);
        while (pending > 0)
        {
            auto now = std::chrono::steady_clock::now();
            if (now >= deadline)
                break;

            std::vector<lt::alert*> alerts;
            session->session->pop_alerts(&alerts);
            if (alerts.empty())
            {
                auto remaining = std::chrono::duration_cast<std::chrono::milliseconds>(deadline - now);
                session->session->wait_for_alert(
                    (std::min)(remaining, std::chrono::milliseconds(50)));
                session->session->pop_alerts(&alerts);
            }

            for (auto* alert : alerts)
            {
                if (auto* saved = lt::alert_cast<lt::save_resume_data_alert>(alert))
                {
                    auto const id = to_hex(saved->params.info_hashes.get_best());
                    if (!id.empty() && !is_removed(session, id) && saved->handle.is_valid())
                        record_resume_save_result(
                            session, write_resume_impl(session->resume_dir, saved->params));
                    if (requested_ids.erase(id) > 0)
                        --pending;
                }
                else if (auto* failed = lt::alert_cast<lt::save_resume_data_failed_alert>(alert))
                {
                    bool identified = false;
                    bool matched = false;
                    try
                    {
                        if (failed->handle.is_valid())
                        {
                            auto const id = to_hex(failed->handle.info_hashes().get_best());
                            if (!id.empty())
                            {
                                identified = true;
                                if (requested_ids.erase(id) > 0)
                                {
                                    --pending;
                                    matched = true;
                                }
                            }
                        }
                    }
                    catch (...)
                    {
                    }

                    if (!matched && !identified)
                    {
                        try
                        {
                            auto id = torrent_id(
                                failed->handle.status(lt::status_flags_t{}));
                            if (!id.empty())
                            {
                                identified = true;
                                if (requested_ids.erase(id) > 0)
                                {
                                    --pending;
                                    matched = true;
                                }
                            }
                        }
                        catch (...)
                        {
                        }
                    }

                    // A stale alert must not release a slot for another torrent:
                    // decrementing here truncated the drain and could lose the
                    // resume data of the torrents that were actually requested.
                    // The deadline below bounds the pathological case instead.
                }
            }
        }
        drain_ready_resume_alerts(nullptr);
    }
    catch (...)
    {
    }

    // The object is about to disappear: release the mutex before deleting it.
    vt_session_lock_guard_.unlock();
    delete session;
}

void vt_session_poll(vt_session* session)
{
    if (!session || !session->session)
        return;
    VT_LOCK_SESSION(session);

    try
    {
        enforce_bound_proxy_guard(session);
        auto now = std::chrono::steady_clock::now();

        if (now - session->last_stats > std::chrono::milliseconds(1500))
        {
            session->session->post_session_stats();
            session->last_stats = now;
        }

        if (now - session->last_resume_save > std::chrono::seconds(20))
        {
            for (auto const& handle : session->session->get_torrents())
            {
                try
                {
                    if (handle.need_save_resume_data())
                        handle.save_resume_data(lt::torrent_handle::save_info_dict);
                }
                catch (...)
                {
                }
            }
            session->last_resume_save = now;
        }

        // Ask for the torrents that changed since the last poll. The resulting
        // alert fills status_cache, so the snapshot only queries the handles it
        // has never seen (first poll after a resume) instead of all of them.
        try
        {
            session->session->post_torrent_updates(
                lt::torrent_handle::query_name
                | lt::torrent_handle::query_save_path
                | lt::torrent_handle::query_accurate_download_counters);
        }
        catch (...)
        {
        }

        std::vector<lt::alert*> alerts;
        session->session->pop_alerts(&alerts);
        for (auto* alert : alerts)
        {
            if (auto* saved = lt::alert_cast<lt::save_resume_data_alert>(alert))
            {
                auto const id = to_hex(saved->params.info_hashes.get_best());
                if (!is_removed(session, id) && saved->handle.is_valid())
                    record_resume_save_result(
                        session, write_resume_impl(session->resume_dir, saved->params));
            }
            else if (auto* moved = lt::alert_cast<lt::storage_moved_alert>(alert))
            {
                if (moved->handle.is_valid())
                {
                    try
                    {
                        moved->handle.save_resume_data(lt::torrent_handle::save_info_dict);
                    }
                    catch (...)
                    {
                    }
                }
            }
            else if (auto* meta = lt::alert_cast<lt::metadata_received_alert>(alert))
            {
                if (meta->handle.is_valid())
                {
                    try
                    {
                        auto const hashes = meta->handle.info_hashes();
                        unmark_removed_hashes(session, hashes);
                        invalidate_status_cache(session, meta->handle);
                        meta->handle.save_resume_data(lt::torrent_handle::save_info_dict);
                    }
                    catch (...)
                    {
                    }
                }
            }
            else if (auto* prio = lt::alert_cast<lt::file_prio_alert>(alert))
            {
                if (prio->handle.is_valid())
                {
                    try
                    {
                        prio->handle.save_resume_data(lt::torrent_handle::save_info_dict);
                    }
                    catch (...)
                    {
                    }
                }
            }
            else if (lt::alert_cast<lt::alerts_dropped_alert>(alert))
            {
                // A dropped state_update_alert or save_resume_data_alert would
                // leave status_cache stale or skip persisting a dirty torrent:
                // invalidate the cache and re-request pending resume saves.
                session->status_cache.clear();
                for (auto const& handle : session->session->get_torrents())
                {
                    try
                    {
                        if (handle.is_valid())
                            handle.save_resume_data(lt::torrent_handle::save_info_dict);
                    }
                    catch (...)
                    {
                    }
                }
            }
            else if (auto* move_failed = lt::alert_cast<lt::storage_moved_failed_alert>(alert))
            {
                push_alert_error(session, move_failed->error.message());
            }
            else if (auto* file_err = lt::alert_cast<lt::file_error_alert>(alert))
            {
                std::string const msg = file_err->error.message();
                push_alert_error(session, msg);
                if (file_err->handle.is_valid() && !msg.empty())
                {
                    try
                    {
                        auto const id = to_hex(file_err->handle.info_hashes().get_best());
                        if (!id.empty() && !is_removed(session, id))
                            session->disk_errors[id] = msg;
                    }
                    catch (...)
                    {
                    }
                }
            }
            else if (auto* delete_failed = lt::alert_cast<lt::torrent_delete_failed_alert>(alert))
            {
                push_alert_error(session, delete_failed->error.message());
            }
            else if (auto* stats = lt::alert_cast<lt::session_stats_alert>(alert))
            {
                auto counters = stats->counters();
                if (session->dht_metric_index >= 0 &&
                    session->dht_metric_index < int(counters.size()))
                {
                    session->dht_nodes = int(counters[session->dht_metric_index]);
                }
                // Same sample feeds the statistics tab and the DHT popover: one
                // indexed read per counter, no extra alert traffic.
                auto sample = [&](vt_session::stats_metric& metric) {
                    if (metric.index >= 0 && metric.index < int(counters.size()))
                        metric.value = std::int64_t(counters[metric.index]);
                };
                auto& idx = session->stats_idx;
                sample(idx.peers_connected);
                sample(idx.peers_tcp);
                sample(idx.peers_utp);
                sample(idx.payload_up);
                sample(idx.payload_down);
                sample(idx.ip_overhead_up);
                sample(idx.ip_overhead_down);
                sample(idx.disk_queue);
                sample(idx.disk_cached);
                sample(idx.utp_loss);
                sample(idx.utp_timeout);
                sample(idx.tracker_queued);
                sample(idx.dht_nodes);
                sample(idx.dht_torrents);
                sample(idx.dht_peers);
                sample(idx.dht_messages_in);
                sample(idx.dht_messages_out);
                sample(idx.dht_bytes_in);
                sample(idx.dht_bytes_out);
                sample(idx.dht_invalid_announce);
                sample(idx.dht_node_cache);
                session->stats_sampled = true;
            }
            else if (auto* listen_failed = lt::alert_cast<lt::listen_failed_alert>(alert))
            {
                // Only meaningful when the session is pinned to an address: with
                // the default 0.0.0.0/[::] pair a missing IPv6 stack would
                // report a failure the user cannot act on.
                if (!session->bind_address.empty())
                    session->listen_error = listen_failed->message();
            }
            else if (lt::alert_cast<lt::listen_succeeded_alert>(alert))
            {
                if (!session->bound_interface_down)
                    session->listen_error.clear();
            }
            else if (auto* mapped = lt::alert_cast<lt::portmap_alert>(alert))
            {
                std::string transport = portmap_transport_string(mapped->map_transport);
                if (mapped->map_protocol == lt::portmap_protocol::tcp)
                {
                    session->tcp.mark_mapped(mapped->external_port, transport, mapped->mapping);
                    session->portmap_error.clear();
                }
                else if (mapped->map_protocol == lt::portmap_protocol::udp)
                {
                    session->udp.mark_mapped(mapped->external_port, transport, mapped->mapping);
                    session->portmap_error.clear();
                }
            }
            else if (auto* map_error = lt::alert_cast<lt::portmap_error_alert>(alert))
            {
                // portmap_error_alert does not carry the TCP/UDP protocol. Mapping indices
                // are per transport (UPnP and NAT-PMP both start at 0), so match both the
                // index and the transport recorded from the successful portmap_alert.
                std::string const transport = portmap_transport_string(map_error->map_transport);
                std::string const message = transport + ": " + map_error->error.message();
                bool attributed = false;
                if (session->tcp.mapped && map_error->mapping == session->tcp.mapping
                    && transport == session->tcp.transport)
                {
                    session->tcp.mark_failed(message);
                    attributed = true;
                }
                if (session->udp.mapped && map_error->mapping == session->udp.mapping
                    && transport == session->udp.transport)
                {
                    session->udp.mark_failed(message);
                    attributed = true;
                }
                if (!attributed)
                {
                    // libtorrent registers the TCP mapping before the UDP one for
                    // each port mapper, so slots 0 and 1 identify them even when
                    // the first attempt fails before any portmap_alert arrives.
                    // Never overwrite an active mapping established by the other
                    // transport (for instance NAT-PMP failing after UPnP mapped).
                    int const slot = static_cast<int>(map_error->mapping);
                    if (slot == 0)
                    {
                        if (!session->tcp.mapped)
                            session->tcp.mark_failed(message);
                    }
                    else if (slot == 1)
                    {
                        if (!session->udp.mapped)
                            session->udp.mark_failed(message);
                    }
                    else if (!session->tcp.mapped && !session->udp.mapped)
                    {
                        session->portmap_error = message;
                    }
                }
            }
            else if (auto* added = lt::alert_cast<lt::add_torrent_alert>(alert))
            {
                if (added->error)
                    push_alert_error(session, added->error.message());
            }
            else if (auto* error = lt::alert_cast<lt::torrent_error_alert>(alert))
            {
                push_alert_error(session, error->error.message());
            }
            else if (auto* socks = lt::alert_cast<lt::socks5_alert>(alert))
            {
                // Ignore stale SOCKS5 alerts queued before the proxy was disabled
                // or moved into proxy_config_guard_paused (vt_fail_close_proxy),
                // otherwise a late connection error from the previous endpoint
                // overwrites the fail-closed configuration reason.
                if (socks->error && session->proxy_type == 1 && !session->proxy_config_guard_paused)
                    set_proxy_error(session, VT_ERR_NONE, socks->error.message());
            }
            else if (auto* update = lt::alert_cast<lt::state_update_alert>(alert))
            {
                for (auto const& status : update->status)
                {
                    try
                    {
                        auto const id = to_hex(status.info_hashes.get_best());
                        if (session->invalidated_status_ids.count(id) == 0)
                            session->status_cache[id] = status;
                    }
                    catch (...)
                    {
                    }
                }
            }
            // No peer_connect_alert handler here on purpose: its alert category
            // (`connect`) is not part of the session alert mask, so the alert
            // never arrives. The proxy error is cleared by the TCP health probe
            // in TorrentEngine+Polling through vt_clear_proxy_error().
        }
    }
    catch (...)
    {
    }
}

char* vt_snapshot_json(vt_session* session)
{
    if (!session || !session->session)
        return nullptr;
    VT_LOCK_SESSION(session);

    try
    {
        std::ostringstream out;
        out.imbue(std::locale::classic());

        std::deque<std::string> alert_errors;
        alert_errors.swap(session->alert_errors);

        std::int64_t download_rate = 0;
        std::int64_t upload_rate = 0;
        int active = 0;
        int paused = 0;

        auto handles = session->session->get_torrents();
        // Drop the cache of removed torrents once it is clearly larger than the
        // live set; the snapshot repopulates it lazily.
        if (session->status_cache.size() > handles.size() * 2 + 64)
            session->status_cache.clear();
        if (session->invalidated_status_ids.size() > handles.size() * 2 + 64)
            session->invalidated_status_ids.clear();
        if (session->disk_errors.size() > handles.size() * 2 + 64)
            session->disk_errors.clear();

        static std::string const empty_disk_error;
        out << "{\"torrents\":[";
        bool first = true;
        for (auto const& handle : handles)
        {
            try
            {
                // Only the fields used below: skip pieces and verified pieces, but keep
                // accurate counters so progress/ETA don't jump by whole pieces.
                auto const query = lt::torrent_handle::query_name
                                   | lt::torrent_handle::query_save_path
                                   | lt::torrent_handle::query_accurate_download_counters;
                std::string const cache_id = to_hex(handle.info_hashes().get_best());
                lt::torrent_status status;
                auto cached = session->status_cache.find(cache_id);
                if (cached != session->status_cache.end()
                    && session->invalidated_status_ids.count(cache_id) == 0)
                {
                    status = cached->second;
                }
                else
                {
                    // Cold cache (first poll after a resume) or explicitly invalidated:
                    // one direct query, then the state_update_alert keeps the entry fresh.
                    status = handle.status(query);
                    session->status_cache[cache_id] = status;
                    session->invalidated_status_ids.erase(cache_id);
                }

                // Build the whole object in its own stream: `append_torrent_json`
                // writes dozens of fields, and an exception in the middle of it
                // would leave the shared document truncated, invalidating the
                // snapshot (and the poll) for every other torrent as well.
                auto const disk_err_it = session->disk_errors.find(cache_id);
                std::string const& fallback_disk_error =
                    disk_err_it != session->disk_errors.end() ? disk_err_it->second : empty_disk_error;
                std::ostringstream entry;
                entry.imbue(std::locale::classic());
                append_torrent_json(entry, status, fallback_disk_error);

                download_rate += status.download_payload_rate;
                upload_rate += status.upload_payload_rate;
                bool is_paused = has_flag(status.flags, lt::torrent_flags::paused);
                if (is_paused)
                    ++paused;
                else
                    ++active;

                if (!first)
                    out << ",";
                first = false;
                out << entry.str();
            }
            catch (...)
            {
            }
        }
        out << "],";
        out << "\"download_rate\":" << download_rate << ",";
        out << "\"upload_rate\":" << upload_rate << ",";
        out << "\"active\":" << active << ",";
        out << "\"paused_count\":" << paused << ",";
        out << "\"dht_nodes\":" << session->dht_nodes << ",";
        // Session counters for the statistics tab. A counter missing from this
        // libtorrent build is reported as null so a decode never fails; the
        // whole object stays absent until the first session_stats_alert.
        if (session->stats_sampled)
        {
            auto const& idx = session->stats_idx;
            auto write_counter = [&out](char const* name, vt_session::stats_metric const& metric) {
                out << "\"" << name << "\":";
                if (metric.index >= 0)
                    out << metric.value;
                else
                    out << "null";
            };
            out << "\"stats\":{";
            write_counter("peers_connected", idx.peers_connected);
            out << ",";
            write_counter("peers_tcp", idx.peers_tcp);
            out << ",";
            write_counter("peers_utp", idx.peers_utp);
            out << ",";
            write_counter("payload_up", idx.payload_up);
            out << ",";
            write_counter("payload_down", idx.payload_down);
            out << ",";
            write_counter("ip_overhead_up", idx.ip_overhead_up);
            out << ",";
            write_counter("ip_overhead_down", idx.ip_overhead_down);
            out << ",";
            write_counter("disk_queue", idx.disk_queue);
            out << ",";
            write_counter("disk_cached", idx.disk_cached);
            out << ",";
            write_counter("utp_loss", idx.utp_loss);
            out << ",";
            write_counter("utp_timeout", idx.utp_timeout);
            out << ",";
            write_counter("tracker_queued", idx.tracker_queued);
            out << ",";
            // DHT counters: they only move while the DHT node is running, and
            // the popover in the status bar reads them from here.
            write_counter("dht_torrents", idx.dht_torrents);
            out << ",";
            write_counter("dht_peers", idx.dht_peers);
            out << ",";
            write_counter("dht_messages_in", idx.dht_messages_in);
            out << ",";
            write_counter("dht_messages_out", idx.dht_messages_out);
            out << ",";
            write_counter("dht_bytes_in", idx.dht_bytes_in);
            out << ",";
            write_counter("dht_bytes_out", idx.dht_bytes_out);
            out << ",";
            write_counter("dht_invalid_announce", idx.dht_invalid_announce);
            out << ",";
            write_counter("dht_node_cache", idx.dht_node_cache);
            out << "},";
        }
        // `alert_error` stays for compatibility (last message); the array is the
        // complete set collected between two polls.
        out << "\"alert_error\":\""
            << json_escape(alert_errors.empty() ? std::string() : alert_errors.back())
            << "\",";
        out << "\"alert_errors\":[";
        for (std::size_t i = 0; i < alert_errors.size(); ++i)
        {
            if (i)
                out << ',';
            out << '"' << json_escape(alert_errors[i]) << '"';
        }
        out << "],";

        try
        {
            if (session->bound_interface_down || session->proxy_config_guard_paused)
            {
                session->actual_listen_port = 0;
                session->listening = false;
            }
            else
            {
                session->actual_listen_port = int(session->session->listen_port());
                session->listening = session->session->is_listening();
            }
        }
        catch (...)
        {
            session->actual_listen_port = 0;
            session->listening = false;
        }

        bool const proxy_enabled = (session->proxy_type != 0) || session->proxy_config_guard_paused;
        out << "\"listen_actual_port\":" << session->actual_listen_port << ",";
        out << "\"listening\":" << (session->listening ? "true" : "false") << ",";
        out << "\"bind_address\":\"" << json_escape(session->bind_address) << "\",";
        out << "\"listen_error\":\"" << json_escape(session->listen_error) << "\",";
        out << "\"proxy\":{";
        out << "\"enabled\":" << (proxy_enabled ? "true" : "false") << ",";
        out << "\"type\":\"" << (proxy_enabled ? "SOCKS5" : "None") << "\",";
        out << "\"hostname\":\"" << json_escape(session->proxy_host) << "\",";
        out << "\"port\":" << session->proxy_port << ",";
        out << "\"auth\":" << (session->proxy_auth ? "true" : "false") << ",";
        out << "\"error\":\"" << json_escape(session->proxy_error)
            << "\",\"error_code\":" << session->proxy_error_code;
        out << "},";
        out << "\"portmap\":{";
        out << "\"tcp\":{\"mapped\":" << (session->tcp.mapped ? "true" : "false")
            << ",\"external_port\":" << session->tcp.external_port
            << ",\"transport\":\"" << json_escape(session->tcp.transport)
            << "\",\"error\":\"" << json_escape(session->tcp.error) << "\"},";
        out << "\"udp\":{\"mapped\":" << (session->udp.mapped ? "true" : "false")
            << ",\"external_port\":" << session->udp.external_port
            << ",\"transport\":\"" << json_escape(session->udp.transport)
            << "\",\"error\":\"" << json_escape(session->udp.error) << "\"},";
        out << "\"error\":\"" << json_escape(session->portmap_error) << "\"},";
        out << "\"port\":" << session->listen_port << ",";
        out << "\"max_active\":" << session->max_active;
        out << "}";

        auto text = out.str();
        return ::strdup(text.c_str());
    }
    catch (...)
    {
        return nullptr;
    }
}

char* vt_detail_json(vt_session* session, const char* torrent_id_value)
{
    if (!session || !torrent_id_value)
        return nullptr;
    VT_LOCK_SESSION(session);

    try
    {
        std::string id(torrent_id_value);
        auto handle = find_handle(session, id);
        std::ostringstream out;
        out.imbue(std::locale::classic());

        out << "{\"files\":[";
        bool has_metadata = false;
        if (handle.is_valid())
        {
            auto info = handle.torrent_file();
            if (info)
            {
                has_metadata = true;
                // Piece granularity is much cheaper for libtorrent: it counts
                // only hash-checked pieces instead of computing per-block
                // progress on every inspector refresh.
                auto progress = handle.file_progress(lt::torrent_handle::piece_granularity);
                auto priorities = handle.get_file_priorities();
                auto const& storage = info->layout();
                bool first = true;
                for (int i = 0; i < storage.num_files(); ++i)
                {
                    auto index = lt::file_index_t(i);
                    std::int64_t size = storage.file_size(index);
                    std::int64_t done = i < int(progress.size()) ? progress[std::size_t(i)] : 0;
                    double const fraction = sanitize_unit_interval(size > 0 ? double(done) / double(size) : 0.0);
                    int priority = i < int(priorities.size())
                                       ? int(static_cast<std::uint8_t>(priorities[std::size_t(i)]))
                                       : 4;

                    if (!first)
                        out << ",";
                    first = false;
                    out << "{";
                    out << "\"index\":" << i << ",";
                    out << "\"path\":\"" << json_escape(storage.file_path(index)) << "\",";
                    out << "\"size\":" << size << ",";
                    out << "\"progress\":" << std::fixed << std::setprecision(4) << fraction << ",";
                    out << "\"priority\":" << priority;
                    out << "}";
                }
            }
        }
        out << "],\"trackers\":[";

        if (handle.is_valid())
        {
            auto trackers = handle.trackers();
            auto const hashes = handle.info_hashes();
            auto const has_scrape = [](lt::announce_infohash const& info) {
                return info.scrape_complete >= 0 || info.scrape_incomplete >= 0;
            };
            auto const has_error_or_msg = [](lt::announce_infohash const& info) {
                return !info.message.empty() || bool(info.last_error) || info.fails > 0;
            };
            auto const select_protocol_infohash =
                [&](lt::announce_endpoint const& ep) -> lt::announce_infohash const& {
                auto const& v1 = ep.info_hashes[lt::protocol_version::V1];
                auto const& v2 = ep.info_hashes[lt::protocol_version::V2];
                if (!hashes.has_v1())
                    return v2;
                if (!hashes.has_v2())
                    return v1;
                if (!has_scrape(v1) && has_scrape(v2))
                    return v2;
                if (v1.fails > 0 && v2.fails == 0 && (v2.start_sent || v2.updating || has_scrape(v2)))
                    return v2;
                if (!has_scrape(v1) && !has_error_or_msg(v1) && has_error_or_msg(v2))
                    return v2;
                return v1;
            };
            auto const infohash_rank = [&](lt::announce_infohash const& info) -> int {
                if (info.fails == 0 && has_scrape(info))
                    return 5;
                if (info.fails == 0 && info.start_sent)
                    return 4;
                if (info.fails == 0 && info.updating)
                    return 3;
                if (has_scrape(info))
                    return 2;
                if (has_error_or_msg(info))
                    return 1;
                return 0;
            };
            auto const is_better_infohash =
                [&](lt::announce_infohash const& candidate, lt::announce_infohash const& current) {
                int const cand_rank = infohash_rank(candidate);
                int const curr_rank = infohash_rank(current);
                if (cand_rank != curr_rank)
                    return cand_rank > curr_rank;
                if (candidate.fails != current.fails)
                    return candidate.fails < current.fails;
                bool const cand_msg = !candidate.message.empty() || bool(candidate.last_error);
                bool const curr_msg = !current.message.empty() || bool(current.last_error);
                if (cand_msg != curr_msg)
                    return cand_msg;
                return (candidate.scrape_complete + candidate.scrape_incomplete)
                       > (current.scrape_complete + current.scrape_incomplete);
            };

            bool first = true;
            for (auto const& tracker : trackers)
            {
                std::string message;
                int fails = 0;
                int peers = -1;
                int seeds = -1;
                if (!tracker.endpoints.empty())
                {
                    lt::announce_infohash const* best = nullptr;
                    for (auto const& endpoint : tracker.endpoints)
                    {
                        if (!endpoint.enabled)
                            continue;
                        auto const& info = select_protocol_infohash(endpoint);
                        if (!best || is_better_infohash(info, *best))
                            best = &info;
                    }
                    if (!best)
                        best = &select_protocol_infohash(tracker.endpoints.front());

                    message = best->message;
                    if (message.empty() && best->last_error)
                        message = best->last_error.message();
                    fails = best->fails;
                    peers = best->scrape_incomplete;
                    seeds = best->scrape_complete;
                }

                if (!first)
                    out << ",";
                first = false;
                out << "{";
                out << "\"url\":\"" << json_escape(tracker.url) << "\",";
                out << "\"tier\":" << static_cast<int>(tracker.tier) << ",";
                out << "\"verified\":" << (tracker.verified ? "true" : "false") << ",";
                out << "\"fails\":" << fails << ",";
                out << "\"message\":\"" << json_escape(message) << "\",";
                out << "\"peers\":" << peers << ",";
                out << "\"seeds\":" << seeds;
                out << "}";
            }
        }

        out << "],\"peers\":[";

        if (handle.is_valid())
        {
            std::vector<lt::peer_info> peers;
            handle.get_peer_info(peers);
            bool first = true;
            for (auto const& peer : peers)
            {
                if (bool(peer.flags & lt::peer_info::connecting))
                    continue;

                std::string endpoint_str;
                if (bool(peer.flags & lt::peer_info::i2p_socket))
                {
                    endpoint_str = "i2p";
                }
                else
                {
                    auto const ep = peer.remote_endpoint();
                    auto const addr = ep.address();
                    if (addr.is_v6())
                        endpoint_str = "[" + addr.to_string() + "]:" + std::to_string(ep.port());
                    else
                        endpoint_str = addr.to_string() + ":" + std::to_string(ep.port());
                }

                double const progress = sanitize_unit_interval(double(peer.progress));
                std::int64_t const down_rate = (std::max)(0, peer.payload_down_speed);
                std::int64_t const up_rate = (std::max)(0, peer.payload_up_speed);
                std::string const flags = format_peer_flags(peer);
                std::string const source = format_peer_source(peer);

                if (!first)
                    out << ",";
                first = false;
                out << "{";
                out << "\"endpoint\":\"" << json_escape(endpoint_str) << "\",";
                out << "\"client\":\"" << json_escape(peer.client) << "\",";
                out << "\"progress\":" << std::fixed << std::setprecision(4) << progress << ",";
                out << "\"download_rate\":" << down_rate << ",";
                out << "\"upload_rate\":" << up_rate << ",";
                out << "\"flags\":\"" << json_escape(flags) << "\",";
                out << "\"source\":\"" << json_escape(source) << "\"";
                out << "}";
            }
        }

        out << "],\"metadata\":" << (has_metadata ? "true" : "false");
        out << "}";

        auto text = out.str();
        return ::strdup(text.c_str());
    }
    catch (...)
    {
        return nullptr;
    }
}

int vt_last_error_code(vt_session* session)
{
    if (!session)
        return VT_ERR_NONE;
    VT_LOCK_SESSION(session);
    // Read-only by contract: vt_last_error clears both the message and the
    // code, so callers must read the code first.
    return session->last_error_code;
}

char* vt_error_message(int code)
{
    char const* message = nullptr;
    switch (code)
    {
    case VT_ERR_UNKNOWN:
        message = "Errore sconosciuto";
        break;
    case VT_ERR_INVALID_PARAMS:
        message = "Parametri non validi";
        break;
    case VT_ERR_TORRENT_NOT_FOUND:
        message = "Torrent non trovato";
        break;
    case VT_ERR_UNSUPPORTED_COMMAND:
        message = "Comando non supportato";
        break;
    case VT_ERR_MAGNET_URI_TOO_LONG:
        message = "Magnet URI exceeds maximum size";
        break;
    case VT_ERR_TORRENT_PATH_NOT_REGULAR:
        message = "Torrent path is not a regular file";
        break;
    case VT_ERR_TORRENT_STAT_FAILED:
        message = "Cannot stat torrent file";
        break;
    case VT_ERR_TORRENT_FILE_TOO_LARGE:
        message = "Torrent file exceeds maximum size";
        break;
    case VT_ERR_TRACKER_URL_TOO_LONG:
        message = "URL del tracker troppo lungo";
        break;
    case VT_ERR_TRACKER_URL_INVALID:
        message = "URL del tracker non valido";
        break;
    case VT_ERR_TOO_MANY_TRACKERS:
        message = "Troppi tracker";
        break;
    case VT_ERR_METADATA_UNAVAILABLE:
        message = "Metadati non disponibili";
        break;
    case VT_ERR_DESTINATION_NOT_DIRECTORY:
        message = "La destinazione non è una cartella.";
        break;
    case VT_ERR_DESTINATION_NOT_WRITABLE:
        message = "La cartella di destinazione non è scrivibile.";
        break;
    case VT_ERR_FILE_EXISTS_IN_DESTINATION:
        message = "Esiste già un file con lo stesso nome nella cartella di destinazione.";
        break;
    case VT_ERR_PROXY_HOST_INVALID:
        message = "Host proxy non valido";
        break;
    case VT_ERR_PROXY_PORT_INVALID:
        message = "Porta proxy fuori intervallo (1–65535).";
        break;
    default:
        return nullptr;
    }
    try
    {
        return ::strdup(message);
    }
    catch (...)
    {
        return nullptr;
    }
}

char* vt_last_error(vt_session* session)
{
    if (!session)
        return nullptr;
    VT_LOCK_SESSION(session);
    auto text = session->last_error;
    session->last_error.clear();
    session->last_error_code = VT_ERR_NONE;
    return ::strdup(text.c_str());
}

char* vt_magnet_uri(vt_session* session, const char* torrent_id_value)
{
    if (!session || !torrent_id_value)
        return nullptr;
    VT_LOCK_SESSION(session);

    try
    {
        auto handle = find_handle(session, torrent_id_value);
        if (!handle.is_valid())
            return ::strdup("");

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

    // MEDIUM #6: validate torrent file path before loading
    // - canonicalize
    // - must be a regular file
    // - reject if > 10 MiB
    std::string canonical_path;
    try
    {
        fs::path canonical = fs::canonical(fs::path(path));
        std::error_code ec_fs;
        if (!fs::is_regular_file(canonical, ec_fs))
        {
            set_last_error(session, VT_ERR_TORRENT_PATH_NOT_REGULAR, "Torrent path is not a regular file");
            return -1;
        }
        auto file_size = fs::file_size(canonical, ec_fs);
        if (ec_fs)
        {
            set_last_error(session, VT_ERR_TORRENT_STAT_FAILED, "Cannot stat torrent file");
            return -1;
        }
        constexpr std::uintmax_t MAX_TORRENT_FILE = 10 * 1024 * 1024; // 10 MiB
        if (file_size > MAX_TORRENT_FILE)
        {
            set_last_error(session, VT_ERR_TORRENT_FILE_TOO_LARGE, "Torrent file exceeds maximum size");
            return -1;
        }
        canonical_path = canonical.string();
        path = canonical_path.c_str();

        lt::error_code ec;
        auto params = lt::load_torrent_file(path, ec, lt::load_torrent_limits{});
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
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!data || length <= 0)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }
    constexpr int MAX_TORRENT_FILE = 10 * 1024 * 1024;
    if (length > MAX_TORRENT_FILE)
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
    remove,
    removeFiles,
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
    if (action == "remove")        return ControlAction::remove;
    if (action == "remove_files")  return ControlAction::removeFiles;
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
        case ControlAction::removeFiles:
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
            }
            if (!v1_id.empty() && v1_id != best_id)
            {
                mark_removed(session, v1_id);
                session->status_cache.erase(v1_id);
                session->invalidated_status_ids.erase(v1_id);
                session->disk_errors.erase(v1_id);
            }
            if (command == ControlAction::removeFiles)
                session->session->remove_torrent(handle, lt::session::delete_files);
            else
                session->session->remove_torrent(handle);
            if (!session->resume_dir.empty())
            {
                std::error_code ec;
                if (!best_id.empty())
                    fs::remove(fs::path(session->resume_dir) / (best_id + ".resume"), ec);
                if (!v1_id.empty() && v1_id != best_id)
                    fs::remove(fs::path(session->resume_dir) / (v1_id + ".resume"), ec);
            }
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
            set_last_error(session, VT_ERR_DESTINATION_NOT_WRITABLE, "La cartella di destinazione non è scrivibile.");
            return -1;
        }

        auto const current_save = handle.status(lt::torrent_handle::query_save_path).save_path;
        if (!current_save.empty())
        {
            std::error_code eq_ec;
            if (fs::equivalent(destination, current_save, eq_ec) && !eq_ec)
                return 0;
        }

        if (auto info = handle.torrent_file())
        {
            auto const& storage = info->layout();
            std::error_code ec;
            for (int i = 0; i < storage.num_files(); ++i)
            {
                fs::path target_file = fs::path(destination) / storage.file_path(lt::file_index_t(i));
                if (fs::exists(target_file, ec) && !ec)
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

int vt_apply_settings_ex(vt_session* session,
                         int listen_port,
                         int download_limit_bytes,
                         int upload_limit_bytes,
                         int enable_dht,
                         int enable_upnp,
                         int enable_lsd,
                         const char* bind_address)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);

    try
    {
        std::string requested_bind;
        if (!normalize_bind_address_c(bind_address, requested_bind))
        {
            set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
            return -1;
        }
        if (listen_port > 65535)
        {
            set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
            return -1;
        }

        lt::settings_pack settings;
        bool const port_changed = listen_port > 0 && listen_port != session->listen_port;
        bool const bind_changed = requested_bind != session->bind_address;
        if (port_changed || bind_changed)
        {
            if (listen_port > 0)
                session->listen_port = listen_port;
            session->bind_address = requested_bind;
            // A port mapping belongs to the address that requested it.
            reset_portmap_state(session);
            session->listen_error.clear();
            settings.set_str(lt::settings_pack::listen_interfaces,
                             listen_interfaces_setting(session->listen_port,
                                                       session->bind_address));
            settings.set_str(lt::settings_pack::outgoing_interfaces,
                             session->bind_address);
        }
        session->dht_enabled = enable_dht != 0;
        if ((enable_upnp != 0) != session->upnp_enabled)
        {
            session->upnp_enabled = enable_upnp != 0;
            reset_portmap_state(session);
        }
        bool const effective_dht = session->dht_enabled
            && ((session->proxy_type == 0) || session->proxy_allow_dht)
            && !session->proxy_config_guard_paused;
        bool const effective_upnp = (enable_upnp != 0)
            && (session->proxy_type == 0)
            && !session->proxy_config_guard_paused;
        if (!effective_dht)
            session->dht_nodes = 0;
        apply_link_settings(settings, download_limit_bytes, upload_limit_bytes,
                            effective_dht ? 1 : 0, effective_upnp ? 1 : 0, enable_lsd);

        // Enforce fail-closed pause BEFORE applying settings when pinned to an
        // absent local interface with a proxy active, closing the race window
        // before session->pause() takes effect.
        if (((session->proxy_type == 1) || session->proxy_config_guard_paused)
            && !session->bind_address.empty()
            && !is_local_address_present(session->bind_address))
        {
            enforce_bound_proxy_guard(session);
        }
        session->session->apply_settings(settings);
        enforce_bound_proxy_guard(session);
        if (bind_changed)
        {
            drop_all_peer_connections(session);
            reannounce_active_torrents(session);
        }
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_set_utp_enabled(vt_session* session, int enable_utp)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);

    try
    {
        bool const enabled = (enable_utp != 0);
        session->utp_enabled = enabled;
        lt::settings_pack settings;
        settings.set_bool(lt::settings_pack::enable_outgoing_utp, enabled);
        settings.set_bool(lt::settings_pack::enable_incoming_utp, enabled);
        settings.set_int(lt::settings_pack::mixed_mode_algorithm, lt::settings_pack::prefer_tcp);
        session->session->apply_settings(settings);
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_rate_limit_ip_overhead_enabled(vt_session* session)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);

    try
    {
        auto const current = session->session->get_settings();
        return current.get_bool(lt::settings_pack::rate_limit_ip_overhead) ? 1 : 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_set_active_limit(vt_session* session, int max_active)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);

    try
    {
        // libtorrent maps any negative value to "unlimited" (session_impl's
        // get_int_setting), while `active_limit <= 0` would pause *everything*.
        // One positive value caps downloads, seeds and the total at the same
        // number: min(active_downloads + active_seeds, active_limit) == N.
        int const value = max_active > 0 ? max_active : -1;
        int const normalized_limit = max_active > 0 ? max_active : 0;

        lt::settings_pack settings;
        settings.set_int(lt::settings_pack::active_limit, value);
        settings.set_int(lt::settings_pack::active_downloads, value);
        settings.set_int(lt::settings_pack::active_seeds, value);
        // Deterministic queue: slow torrents count against the limit like any
        // other, so the number of active rows in the UI matches the setting.
        settings.set_bool(lt::settings_pack::dont_count_slow_torrents, false);
        session->session->apply_settings(settings);

        if (normalized_limit != session->max_active)
        {
            session->status_cache.clear();
            for (auto const& h : session->session->get_torrents())
            {
                try
                {
                    if (h.is_valid())
                    {
                        auto const id = to_hex(h.info_hashes().get_best());
                        if (!id.empty())
                            session->invalidated_status_ids.insert(id);
                    }
                }
                catch (...)
                {
                }
            }
        }
        session->max_active = normalized_limit;
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_apply_proxy_settings(vt_session* session,
                            int proxy_type,
                            const char* hostname,
                            int port,
                            const char* username,
                            const char* password)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);

    try
    {
        if (proxy_type != 0 && proxy_type != 1)
        {
            set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
            return -1;
        }

        bool const was_active = session->proxy_type == 1;
        bool const was_guard_paused = session->proxy_config_guard_paused;
        std::string const previous_host = session->proxy_host;
        int const previous_port = session->proxy_port;
        bool const previous_auth = session->proxy_auth;
        std::string const previous_user = session->proxy_user;
        std::string const previous_password = session->proxy_password;

        lt::settings_pack settings;
        const char* proxy_config_error = nullptr;
        int proxy_config_code = VT_ERR_NONE;
        if (!configure_proxy_pack(session, settings, proxy_type, hostname, port, username, password,
                                  &proxy_config_error, &proxy_config_code))
        {
            set_last_error(
                session,
                proxy_config_error ? proxy_config_code : VT_ERR_PROXY_HOST_INVALID,
                proxy_config_error ? proxy_config_error : "Host proxy non valido");
            return -1;
        }

        // Pause BEFORE applying proxy settings if the session is pinned to a
        // local address that is currently absent, preventing any packet over
        // libtorrent's 0.0.0.0 proxy listener before the guard runs.
        if (session->proxy_type == 1 && !session->bind_address.empty()
            && !is_local_address_present(session->bind_address))
        {
            enforce_bound_proxy_guard(session);
        }
        session->session->apply_settings(settings);

        bool const now_active = session->proxy_type == 1;
        bool const endpoint_changed = was_active != now_active
            || was_guard_paused
            || (now_active
                && (previous_host != session->proxy_host
                    || previous_port != session->proxy_port
                    || previous_auth != session->proxy_auth
                    || previous_user != session->proxy_user
                    || previous_password != session->proxy_password));
        if (endpoint_changed)
        {
            enforce_bound_proxy_guard(session);
            drop_all_peer_connections(session);
            reannounce_active_torrents(session);
        }
        else
        {
            enforce_bound_proxy_guard(session);
        }
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_set_proxy_allow_dht(vt_session* session, int allow_dht)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);

    try
    {
        bool const previous_allow = session->proxy_allow_dht;
        session->proxy_allow_dht = (allow_dht != 0);
        bool const effective_dht = session->dht_enabled
            && ((session->proxy_type == 0) || session->proxy_allow_dht)
            && !session->proxy_config_guard_paused;
        if (!effective_dht)
            session->dht_nodes = 0;
        lt::settings_pack settings;
        settings.set_bool(lt::settings_pack::enable_dht, effective_dht);
        session->session->apply_settings(settings);
        if (!previous_allow && effective_dht && session->proxy_type == 1)
            reannounce_active_torrents(session);
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_dht_enabled(vt_session* session)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);

    try
    {
        auto const current = session->session->get_settings();
        return current.get_bool(lt::settings_pack::enable_dht) ? 1 : 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_set_connections_limit(vt_session* session, int connections_limit)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);

    try
    {
        int const value = connections_limit > 0 ? connections_limit : 400;
        session->connections_limit = value;
        lt::settings_pack settings;
        settings.set_int(lt::settings_pack::connections_limit, value);
        session->session->apply_settings(settings);
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_dht_announce_active(vt_session* session)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);

    try
    {
        // Same guards as reannounce_active_torrents: a fail-closed state or a
        // missing bound interface must never turn into DHT traffic.
        if (session->session_guard_paused
            || session->bound_interface_down
            || session->proxy_config_guard_paused)
            return 1;
        if (!session->bind_address.empty()
            && !is_local_address_present(session->bind_address))
            return 1;
        bool const dht_active = session->dht_enabled
            && ((session->proxy_type == 0) || session->proxy_allow_dht);
        if (!dht_active)
            return 1;

        int announced = 0;
        for (auto const& handle : session->session->get_torrents())
        {
            try
            {
                if (!handle.is_valid())
                    continue;
                if (has_flag(handle.flags(), lt::torrent_flags::paused))
                    continue;
                handle.force_dht_announce();
                ++announced;
            }
            catch (...)
            {
            }
        }
        return announced > 0 ? 0 : 1;
    }
    VT_CATCH_ALL(session, -1)
}

int vt_dht_rebootstrap(vt_session* session)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);

    try
    {
        bool const dht_active = session->dht_enabled
            && ((session->proxy_type == 0) || session->proxy_allow_dht)
            && !session->proxy_config_guard_paused;
        if (!dht_active)
            return 1;

        // libtorrent 2.x has no start_dht(): toggling enable_dht off and on
        // recreates the DHT node, which re-runs the bootstrap against
        // settings_pack::dht_bootstrap_nodes without touching the session, the
        // torrents or the listening socket.
        lt::settings_pack off;
        off.set_bool(lt::settings_pack::enable_dht, false);
        session->session->apply_settings(off);
        lt::settings_pack on;
        on.set_bool(lt::settings_pack::enable_dht, true);
        session->session->apply_settings(on);

        // Clear the stale sample so the popover shows "connecting" instead of
        // the old node count until the next session_stats_alert.
        session->dht_nodes = 0;
        session->stats_idx.dht_nodes.value = 0;

        // Announce the live torrents again: the new node has an empty routing
        // table and would otherwise wait for the regular announce interval.
        reannounce_active_torrents(session);
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

void vt_clear_proxy_error(vt_session* session)
{
    if (!session)
        return;
    VT_LOCK_SESSION(session);
    if (!session->proxy_config_guard_paused)
    {
        session->proxy_error.clear();
        session->proxy_error_code = VT_ERR_NONE;
        session->proxy_error_code = VT_ERR_NONE;
    }
}

void vt_fail_close_proxy(vt_session* session, const char* error_reason)
{
    // Legacy entry point: derive the code from the two canonical reasons the
    // Swift layer used before vt_fail_close_proxy_ex existed.
    int const code = error_reason != nullptr
        && std::string_view(error_reason) == "Porta proxy fuori intervallo (1–65535)."
        ? VT_ERR_PROXY_PORT_INVALID
        : error_reason != nullptr
            && std::string_view(error_reason) == "Host proxy non valido"
        ? VT_ERR_PROXY_HOST_INVALID
        : VT_ERR_INVALID_PARAMS;
    vt_fail_close_proxy_ex(session, code, error_reason);
}

void vt_fail_close_proxy_ex(vt_session* session, int error_code, const char* error_reason)
{
    if (!session || !session->session)
        return;
    VT_LOCK_SESSION(session);

    try
    {
        session->proxy_type = 0;
        session->proxy_config_guard_paused = true;
        session->proxy_auth = false;
        session->proxy_host.clear();
        session->proxy_port = 0;
        session->proxy_user.clear();
        session->proxy_password.clear();
        set_proxy_error(
            session,
            error_code,
            (error_reason && *error_reason) ? error_reason : "Host proxy non valido");
        session->dht_nodes = 0;
        reset_portmap_state(session);

        enforce_bound_proxy_guard(session);

        lt::settings_pack settings;
        settings.set_int(lt::settings_pack::proxy_type, lt::settings_pack::none);
        settings.set_str(lt::settings_pack::proxy_hostname, "");
        settings.set_int(lt::settings_pack::proxy_port, 0);
        settings.set_str(lt::settings_pack::proxy_username, "");
        settings.set_str(lt::settings_pack::proxy_password, "");
        settings.set_bool(lt::settings_pack::anonymous_mode, true);
        settings.set_bool(lt::settings_pack::enable_dht, false);
        settings.set_bool(lt::settings_pack::enable_upnp, false);
        settings.set_bool(lt::settings_pack::enable_natpmp, false);
        session->session->apply_settings(settings);
        drop_all_peer_connections(session);
    }
    catch (...)
    {
    }
}

char* vt_normalize_save_path(const char* requested, const char* fallback)
{
    try
    {
        auto value = normalized_save_path(
            requested ? requested : "",
            fallback ? fallback : "");
        return ::strdup(value.c_str());
    }
    catch (...)
    {
        return nullptr;
    }
}

int vt_set_default_save_path(vt_session* session, const char* path)
{
    if (!session)
        return -1;
    VT_LOCK_SESSION(session);
    if (!path || !*path)
    {
        set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
        return -1;
    }

    try
    {
        std::string const trimmed = trim_ascii_whitespace(path);
        if (trimmed.empty())
        {
            set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
            return -1;
        }

        std::string pre_check = trimmed;
        if (pre_check == "~" || pre_check.rfind("~/", 0) == 0)
        {
            char const* home = std::getenv("HOME");
            if (home && *home)
                pre_check = std::string(home) + pre_check.substr(1);
        }
        {
            std::error_code pre_ec;
            auto const pre_st = fs::status(fs::path(pre_check), pre_ec);
            if (!pre_ec && !fs::is_directory(pre_st))
            {
                set_last_error(session, VT_ERR_DESTINATION_NOT_DIRECTORY, "La destinazione non è una cartella.");
                return -1;
            }
        }

        std::string const normalized = normalized_save_path(trimmed, "");
        if (normalized.empty())
        {
            set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
            return -1;
        }

        fs::path target(normalized);
        std::error_code ec;
        fs::create_directories(target, ec);
        if (ec)
        {
            set_last_error(session, VT_ERR_NONE, ec.message());
            return -1;
        }
        if (!fs::is_directory(target, ec) || ec)
        {
            set_last_error(session, VT_ERR_DESTINATION_NOT_DIRECTORY, "La destinazione non è una cartella.");
            return -1;
        }
        if (::access(target.c_str(), W_OK | X_OK) != 0)
        {
            set_last_error(session, VT_ERR_DESTINATION_NOT_WRITABLE, "La cartella di destinazione non è scrivibile.");
            return -1;
        }
        session->default_save_path = target.string();
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

char* vt_json_escape(const char* input)
{
    if (!input)
        return ::strdup("");
    try
    {
        auto escaped = json_escape(std::string(input));
        return ::strdup(escaped.c_str());
    }
    catch (...)
    {
        return ::strdup("");
    }
}

int vt_is_valid_utf8(const char* input)
{
    if (!input)
        return 0;
    return is_valid_utf8(std::string_view(input)) ? 1 : 0;
}

char* vt_peer_fingerprint_for_version(const char* version)
{
    try
    {
        return ::strdup(vertex::peer_fingerprint_from_version(
                            version ? std::string_view(version) : std::string_view())
                            .c_str());
    }
    catch (...)
    {
        return nullptr;
    }
}

void vt_free_string(char* value)
{
    std::free(value);
}

} // extern "C"
