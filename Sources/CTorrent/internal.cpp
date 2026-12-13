#include "vertex_internal.hpp"

namespace vertex_bridge {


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

    int hexVal(char c)
    {
        if (c >= '0' && c <= '9') return c - '0';
        if (c >= 'a' && c <= 'f') return c - 'a' + 10;
        if (c >= 'A' && c <= 'F') return c - 'A' + 10;
        return 16;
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


double sanitize_unit_interval(double value) noexcept
{
    if (!std::isfinite(value))
        return 0.0;
    return (std::min)((std::max)(value, 0.0), 1.0);
}

bool ensure_private_resume_dir(std::string const& path, std::string* error_out)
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

void set_unusable_destination_error(vt_session* session, std::string const& destination)
{
    // Distinguish "something stands where the folder should be" from a
    // merely unwritable/missing folder, so the UI can say which it was.
    // symlink_status (not exists): a dangling symlink counts as present.
    std::error_code ec;
    auto const link_status = destination.empty()
        ? fs::file_status(fs::file_type::not_found)
        : fs::symlink_status(destination, ec);
    bool const present = destination.empty() ? false : (!ec && link_status.type() != fs::file_type::not_found);
    std::error_code dir_ec;
    bool const is_directory = present && fs::status(destination, dir_ec).type() == fs::file_type::directory;
    if (present && !is_directory)
        set_last_error(session, VT_ERR_DESTINATION_NOT_DIRECTORY, "La destinazione non è una cartella.");
    else
        set_last_error(session, VT_ERR_DESTINATION_NOT_WRITABLE, "La cartella di destinazione non è scrivibile.");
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

// Presence of the session's bind_address: true when the session is not pinned
// to an address. Every guard goes through here so the test hook below covers
// all of them at once.
bool bound_address_present(vt_session const* session)
{
    if (!session || session->bind_address.empty())
        return true;
    if (session->simulate_bound_address_absent)
        return false;
    return is_local_address_present(session->bind_address);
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


// RAII lock for the public `vt_*` entry points. Null-safe, so it can be the
// first statement of a function that still has to validate its arguments.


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
    if (session->resume_dir.empty())
    {
        // An empty resume directory is an explicitly allowed configuration
        // (session creation accepts it): nothing is persisted, and the
        // resulting "failure" must not surface as a user-visible alert.
        session->resume_save_failed = false;
        return;
    }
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
                                  std::string const& raw_id)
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
                             std::string const& raw_id)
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
// Single source of truth for "may libtorrent's DHT node run right now?".
// Every path that writes enable_dht (session creation, settings pass, proxy
// pass, guard recovery) goes through it, so none of them can switch the DHT
// on while the fail-closed guard is holding the session. With SOCKS5 active
// and a bound interface, libtorrent resolves the DHT bootstrap nodes with the
// system resolver: that must not happen while the interface is absent or the
// session is guard-paused. Without a proxy the bound interface is not a
// reason to stop the DHT (libtorrent already refuses to use an absent
// address), so a VPN-only setup keeps its previous behaviour.
bool dht_effectively_enabled(vt_session const* session)
{
    if (!session || !session->dht_enabled)
        return false;
    if (session->proxy_config_guard_paused)
        return false;
    if (session->proxy_type == 1)
    {
        if (!session->proxy_allow_dht)
            return false;
        if (!session->bind_address.empty()
            && (session->session_guard_paused || session->bound_interface_down
                || !bound_address_present(session)))
        {
            return false;
        }
    }
    return true;
}

// The fail-closed guards that stop any traffic right now: a guard pause, a
// missing bound interface or an invalid proxy configuration. Every action that
// makes the session send something immediately (tracker reannounce, DHT
// announce, DHT re-bootstrap) checks it first.
bool link_may_send_now(vt_session const* session)
{
    return session
        && !session->session_guard_paused
        && !session->bound_interface_down
        && !session->proxy_config_guard_paused
        && bound_address_present(session);
}

// Stricter than dht_effectively_enabled(): without a proxy that rule keeps the
// DHT node configured while the bound interface is absent, but nothing is
// announced or bootstrapped until the interface returns.
bool dht_may_send_now(vt_session const* session)
{
    return link_may_send_now(session) && dht_effectively_enabled(session);
}

// Single source of truth for every discovery/port-mapping feature that can
// send traffic outside the proxy or the bound interface. Every path that
// writes enable_dht, enable_upnp, enable_natpmp or enable_lsd (session
// creation, settings pass, proxy pass, fail-close, guard recovery, DHT
// opt-in) goes through it.
// - UPnP/NAT-PMP talk to the router on the physical LAN, and LSD multicasts
//   the infohashes there: with SOCKS5 or a fail-closed proxy state they stay
//   off. libtorrent 2.1 already skips LSD on its proxy listen socket, but the
//   fail-close path switches the proxy type back to none, so the bridge must
//   not rely on that.
link_features effective_link_features(vt_session const* session)
{
    if (!session)
        return {false, false, false};
    bool const outside_proxy_allowed = session->proxy_type == 0 && !session->proxy_config_guard_paused;
    return {
        dht_effectively_enabled(session),
        session->upnp_enabled && outside_proxy_allowed,
        session->lsd_enabled && outside_proxy_allowed,
    };
}

void set_link_features(lt::settings_pack& settings, link_features features)
{
    settings.set_bool(lt::settings_pack::enable_dht, features.dht);
    settings.set_bool(lt::settings_pack::enable_upnp, features.upnp);
    settings.set_bool(lt::settings_pack::enable_natpmp, features.upnp);
    settings.set_bool(lt::settings_pack::enable_lsd, features.lsd);
}

// The settings passes above keep the guarded features off while the guard
// holds the session; when the guard clears nothing else would turn them back
// on until the next settings change.
void restore_link_features_after_guard(vt_session* session)
{
    if (!session || !session->session)
        return;
    link_features const want = effective_link_features(session);
    try
    {
        auto const current = session->session->get_settings();
        if (current.get_bool(lt::settings_pack::enable_dht) != want.dht
            || current.get_bool(lt::settings_pack::enable_upnp) != want.upnp
            || current.get_bool(lt::settings_pack::enable_natpmp) != want.upnp
            || current.get_bool(lt::settings_pack::enable_lsd) != want.lsd)
        {
            lt::settings_pack pack;
            set_link_features(pack, want);
            session->session->apply_settings(pack);
        }
    }
    catch (...)
    {
    }
    if (!want.dht)
        session->dht_nodes = 0;
}

void enforce_bound_proxy_guard(vt_session* session)
{
    if (!session || !session->session)
        return;

    bool const proxy_guarded = (session->proxy_type == 1) || session->proxy_config_guard_paused;
    if (proxy_guarded && !session->bind_address.empty())
    {
        if (!bound_address_present(session))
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
            // Flag only after the libtorrent call succeeds: setting it
            // first would wedge the guard for the whole episode if pause()
            // throws (the retry below is gated on the flag).
            session->session->pause();
            session->session_guard_paused = true;
            drop_all_peer_connections(session);
            // lt::session::pause() pauses the torrents but not the DHT node,
            // which would keep refreshing its routing table (and resolving
            // bootstrap nodes with the system resolver) while the bound
            // interface is gone. dht_effectively_enabled() now sees the guard
            // and returns false; the resume branch below turns it back on.
            restore_link_features_after_guard(session);
        }
    }
    else if (session->session_guard_paused)
    {
        session->session->resume();
        session->session_guard_paused = false;
        restore_link_features_after_guard(session);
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
                         vt_session const* session,
                         int download_limit_bytes,
                         int upload_limit_bytes)
{
    settings.set_int(lt::settings_pack::download_rate_limit, (std::max)(0, download_limit_bytes));
    settings.set_int(lt::settings_pack::upload_rate_limit, (std::max)(0, upload_limit_bytes));
    // Do not drain estimated TCP/IP ACK overhead from payload rate limits, so
    // a tight upload cap cannot throttle high-speed TCP downloads.
    settings.set_bool(lt::settings_pack::rate_limit_ip_overhead, false);
    set_link_features(settings, effective_link_features(session));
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
                          const char** out_error,
                          int* out_error_code)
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

        // With SOCKS5 active, router UPnP/NAT-PMP mapping and LSD are always
        // disabled. DHT is disabled by default (libtorrent resolves
        // dht_bootstrap_nodes via the system DNS resolver even with
        // proxy_hostnames and anonymous_mode), unless the user explicitly opts
        // in via proxy_allow_dht.
        link_features const features = effective_link_features(session);
        set_link_features(settings, features);
        if (!features.dht)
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

        // Restore DHT, UPnP / NAT-PMP and LSD according to session preferences
        set_link_features(settings, effective_link_features(session));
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
            // Per-handle isolation (like reannounce_active_torrents): one
            // throwing handle must not leave the later torrents' peers
            // connected after a fail-close proxy/bind change.
            try
            {
                if (handle.is_valid())
                    handle.clear_peers();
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

void reannounce_active_torrents(vt_session* session)
{
    if (!session || !session->session)
        return;
    if (!link_may_send_now(session))
        return;

    bool const dht_active = dht_may_send_now(session);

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
        set_unusable_destination_error(session, destination);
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
        // Best-effort only: the rename above already landed a fully-synced
        // file, so a directory-sync failure (e.g. a filesystem without
        // dir fsync) must not retroactively report this save as failed.
        unique_fd dir_fd(::open(resume_dir.c_str(), O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC));
        if (dir_fd)
        {
            ::fchmod(dir_fd.get(), 0700);
            ::fsync(dir_fd.get());
        }
        return true;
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
    else
        eta = vertex::estimate_eta_seconds(remaining, status.download_payload_rate);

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


} // namespace vertex_bridge
