#include "vertex_internal.hpp"

using namespace vertex_bridge;

extern "C" {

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

        // configure_proxy_pack mutates the proxy mirror fields before
        // libtorrent applies them; snapshot them (inside the try, so a
        // bad_alloc here is caught too) so a failure below can roll the
        // mirror back instead of reporting a proxy libtorrent never got.
        // (The portmap reset inside configure_proxy_pack is not restored:
        // the next successful apply recreates the mapping state.)
        int const previous_proxy_type = session->proxy_type;
        std::string const previous_host = session->proxy_host;
        int const previous_port = session->proxy_port;
        std::string const previous_user = session->proxy_user;
        std::string const previous_password = session->proxy_password;
        bool const previous_auth = session->proxy_auth;
        bool const previous_guard_paused = session->proxy_config_guard_paused;
        std::string const previous_error = session->proxy_error;
        int const previous_error_code = session->proxy_error_code;
        int const previous_dht_nodes = session->dht_nodes;
        auto rollback_proxy_mirror = [&]() {
            session->proxy_type = previous_proxy_type;
            session->proxy_host = previous_host;
            session->proxy_port = previous_port;
            session->proxy_user = previous_user;
            session->proxy_password = previous_password;
            session->proxy_auth = previous_auth;
            session->proxy_config_guard_paused = previous_guard_paused;
            session->proxy_error = previous_error;
            session->proxy_error_code = previous_error_code;
            session->dht_nodes = previous_dht_nodes;
        };

        bool const was_active = session->proxy_type == 1;
        bool const was_guard_paused = session->proxy_config_guard_paused;
        // previous_host/port/auth/user/password are the rollback snapshots
        // captured above (taken before configure_proxy_pack mutates them).

        lt::settings_pack settings;
        const char* proxy_config_error = nullptr;
        int proxy_config_code = VT_ERR_NONE;
        bool configured = false;
        try
        {
            configured = configure_proxy_pack(session, settings, proxy_type, hostname, port,
                                              username, password, &proxy_config_error,
                                              &proxy_config_code);
        }
        catch (...)
        {
            rollback_proxy_mirror();
            throw;
        }
        if (!configured)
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
            && !bound_address_present(session))
        {
            try
            {
                enforce_bound_proxy_guard(session);
            }
            catch (...)
            {
                rollback_proxy_mirror();
                throw;
            }
        }
        try
        {
            session->session->apply_settings(settings);
        }
        catch (...)
        {
            rollback_proxy_mirror();
            throw;
        }

        bool const now_active = session->proxy_type == 1;
        bool const endpoint_changed = was_active != now_active
            || was_guard_paused
            || (now_active
                && (previous_host != session->proxy_host
                    || previous_port != session->proxy_port
                    || previous_auth != session->proxy_auth
                    || previous_user != session->proxy_user
                    || previous_password != session->proxy_password));
        // The settings are already applied and mirrors match libtorrent:
        // a throwing guard must not skip the peer drop below.
        try
        {
            enforce_bound_proxy_guard(session);
        }
        catch (...)
        {
        }
        if (endpoint_changed)
        {
            drop_all_peer_connections(session);
            reannounce_active_torrents(session);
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
        int const previous_dht_nodes = session->dht_nodes;
        session->proxy_allow_dht = (allow_dht != 0);
        // Enabling the opt-in must not turn DHT on in libtorrent while the
        // session is guard-paused or the bound interface is absent: the same
        // decision as every other path that writes enable_dht. The stored
        // opt-in applies once the guard clears (restore_link_features_after_guard).
        bool const effective_dht = dht_effectively_enabled(session);
        if (!effective_dht)
            session->dht_nodes = 0;
        try
        {
            lt::settings_pack settings;
            settings.set_bool(lt::settings_pack::enable_dht, effective_dht);
            session->session->apply_settings(settings);
        }
        catch (...)
        {
            session->proxy_allow_dht = previous_allow;
            session->dht_nodes = previous_dht_nodes;
            throw;
        }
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

int vt_lsd_enabled(vt_session* session)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);

    try
    {
        auto const current = session->session->get_settings();
        return current.get_bool(lt::settings_pack::enable_lsd) ? 1 : 0;
    }
    VT_CATCH_ALL(session, -1)
}


int vt_simulate_bound_address_absent(vt_session* session, int absent)
{
    if (!session || !session->session)
        return -1;
    VT_LOCK_SESSION(session);
    session->simulate_bound_address_absent = (absent != 0);
    return 0;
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
            && !bound_address_present(session))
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

        // Same fail-closed guards as vt_dht_announce_active: restarting
        // the node re-runs bootstrap (system DNS) and must not happen
        // while guard-paused or pinned to an absent interface.
        if (session->session_guard_paused
            || session->bound_interface_down
            || (!session->bind_address.empty()
                && !bound_address_present(session)))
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
        try
        {
            session->session->apply_settings(on);
        }
        catch (...)
        {
            // The off-toggle already landed: leave libtorrent in that same
            // off state (the preference re-enables DHT on the next settings
            // apply) and clear the stale node sample before reporting.
            try
            {
                session->session->apply_settings(off);
            }
            catch (...)
            {
            }
            session->dht_nodes = 0;
            session->stats_idx.dht_nodes.value = 0;
            throw;
        }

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
    }
}


static void internal_fail_close_proxy(vt_session* session, int error_code, const char* error_reason)
{
    if (!session || !session->session)
        return;

    try
    {
        session->proxy_type = 0;
        session->proxy_config_guard_paused = true;
        session->proxy_auth = false;
        session->proxy_host.clear();
        session->proxy_port = 0;
        session->proxy_user.clear();
        session->proxy_password.clear();
        // Isolate each fail-close step: one throwing step must not skip
        // the remaining lockdown actions (apply + peer drop below).
        try
        {
            set_proxy_error(
                session,
                error_code,
                (error_reason && *error_reason) ? error_reason : "Host proxy non valido");
        }
        catch (...)
        {
        }
        session->dht_nodes = 0;
        reset_portmap_state(session);

        // Isolate the guard: if it throws, the clearnet settings below and
        // the peer drop must still run, or the fail-close stops halfway
        // (mirror already cleared) while libtorrent keeps the old proxy.
        try
        {
            enforce_bound_proxy_guard(session);
        }
        catch (...)
        {
        }

        try
        {
            lt::settings_pack settings;
            settings.set_int(lt::settings_pack::proxy_type, lt::settings_pack::none);
            settings.set_str(lt::settings_pack::proxy_hostname, "");
            settings.set_int(lt::settings_pack::proxy_port, 0);
            settings.set_str(lt::settings_pack::proxy_username, "");
            settings.set_str(lt::settings_pack::proxy_password, "");
            settings.set_bool(lt::settings_pack::anonymous_mode, true);
            // proxy_config_guard_paused is set: DHT, UPnP/NAT-PMP and LSD all
            // come out off. With the proxy type back to none, libtorrent's
            // regular listen sockets could otherwise start LSD.
            set_link_features(settings, effective_link_features(session));
            session->session->apply_settings(settings);
        }
        catch (...)
        {
        }
        drop_all_peer_connections(session);
    }
    catch (...)
    {
    }
}


void vt_fail_close_proxy_ex(vt_session* session, int error_code, const char* error_reason)
{
    if (!session)
        return;
    VT_LOCK_SESSION(session);
    // Only canonical VT_ERR_* codes may be stored/emitted in snapshots:
    // an out-of-range caller code degrades to VT_ERR_INVALID_PARAMS.
    int const sane_code = (error_code > VT_ERR_NONE && error_code <= VT_ERR_PROXY_PORT_INVALID)
        ? error_code
        : VT_ERR_INVALID_PARAMS;
    internal_fail_close_proxy(session, sane_code, error_reason);
}

void vt_fail_close_proxy(vt_session* session, const char* error_reason)
{
    if (!session || !session->session)
        return;
    VT_LOCK_SESSION(session);
    int const code = error_reason != nullptr
        && std::string_view(error_reason) == "Porta proxy fuori intervallo (1–65535)."
        ? VT_ERR_PROXY_PORT_INVALID
        : error_reason != nullptr
            && std::string_view(error_reason) == "Host proxy non valido"
        ? VT_ERR_PROXY_HOST_INVALID
        : VT_ERR_INVALID_PARAMS;
    internal_fail_close_proxy(session, code, error_reason);
}
}
