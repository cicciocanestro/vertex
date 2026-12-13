#include "vertex_internal.hpp"

using namespace vertex_bridge;

extern "C" {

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
        session->lsd_enabled = enable_lsd != 0;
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

        std::string const version_str = (app_version && *app_version) ? app_version : "1.23.5";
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
        // proxy_type is still 0 here: with SOCKS5, configure_proxy_pack below
        // rewrites the link features for the proxy before the session starts.
        apply_link_settings(settings, session.get(), download_limit_bytes, upload_limit_bytes);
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

}
