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


void vt_fail_close_proxy_ex(vt_session* session, int error_code, const char* error_reason)
{
    if (!session)
        return;
    VT_LOCK_SESSION(session);
    internal_fail_close_proxy(session, error_code, error_reason);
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
