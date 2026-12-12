#include "vertex_internal.hpp"

using namespace vertex_bridge;

extern "C" {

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
        if (listen_port < 0 || listen_port > 65535)
        {
            set_last_error(session, VT_ERR_INVALID_PARAMS, "Parametri non validi");
            return -1;
        }

        // The listen/bind/DHT/UPnP mirrors are mutated below before
        // libtorrent applies them; snapshot them (inside the try, so a
        // bad_alloc here is caught too) so a failure can roll them back.
        // Without this a retry would compare against the already-mutated
        // mirror (`bind_changed`) and never resend `listen_interfaces`.
        // (The portmap reset is not restored: the next successful apply
        // recreates the mapping state.)
        int const previous_listen_port = session->listen_port;
        std::string const previous_bind_address = session->bind_address;
        bool const previous_dht_enabled = session->dht_enabled;
        bool const previous_upnp_enabled = session->upnp_enabled;
        std::string const previous_listen_error = session->listen_error;
        int const previous_dht_nodes = session->dht_nodes;
        auto rollback_settings_mirror = [&]() {
            session->listen_port = previous_listen_port;
            session->bind_address = previous_bind_address;
            session->dht_enabled = previous_dht_enabled;
            session->upnp_enabled = previous_upnp_enabled;
            session->listen_error = previous_listen_error;
            session->dht_nodes = previous_dht_nodes;
        };

        lt::settings_pack settings;
        bool const port_changed = listen_port > 0 && listen_port != session->listen_port;
        bool const bind_changed = requested_bind != session->bind_address;
        try
        {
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
        }
        catch (...)
        {
            rollback_settings_mirror();
            throw;
        }
        // Already applied: a throwing guard must not undo the success or
        // skip the peer drop for a changed bind below.
        try
        {
            enforce_bound_proxy_guard(session);
        }
        catch (...)
        {
        }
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
        bool const previous_enabled = session->utp_enabled;
        try
        {
            session->utp_enabled = enabled;
            lt::settings_pack settings;
            settings.set_bool(lt::settings_pack::enable_outgoing_utp, enabled);
            settings.set_bool(lt::settings_pack::enable_incoming_utp, enabled);
            settings.set_int(lt::settings_pack::mixed_mode_algorithm, lt::settings_pack::prefer_tcp);
            session->session->apply_settings(settings);
        }
        catch (...)
        {
            session->utp_enabled = previous_enabled;
            throw;
        }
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

        // Mirror follows the applied settings immediately: the cache
        // invalidation below must not be able to leave a stale mirror
        // behind (vt_control resume branches on it).
        bool const limit_changed = normalized_limit != session->max_active;
        session->max_active = normalized_limit;
        if (limit_changed)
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
        return 0;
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
        int const previous_limit = session->connections_limit;
        try
        {
            session->connections_limit = value;
            lt::settings_pack settings;
            settings.set_int(lt::settings_pack::connections_limit, value);
            session->session->apply_settings(settings);
        }
        catch (...)
        {
            session->connections_limit = previous_limit;
            throw;
        }
        return 0;
    }
    VT_CATCH_ALL(session, -1)
}

}
