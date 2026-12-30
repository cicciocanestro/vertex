#include "vertex_internal.hpp"

using namespace vertex_bridge;

extern "C" {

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
        // Shared by the drain and the wait loop: a failed save releases its
        // pending slot only when positively matched to a requested torrent
        // (a stale alert must not release another torrent's slot).
        auto handle_save_failed_alert = [&](lt::save_resume_data_failed_alert* failed, int* pending_counter) {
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
                            if (pending_counter)
                                --(*pending_counter);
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
                    auto id = torrent_id(failed->handle.status(lt::status_flags_t{}));
                    if (!id.empty())
                    {
                        identified = true;
                        if (requested_ids.erase(id) > 0)
                        {
                            if (pending_counter)
                                --(*pending_counter);
                            matched = true;
                        }
                    }
                }
                catch (...)
                {
                }
            }
        };

        // A rename that completes while the session is closing still has to be
        // saved, or the next launch would look for the old names.
        auto handle_rename = [&](lt::alert* alert, int* pending_counter) {
            lt::torrent_handle finished;
            if (!handle_rename_alert(session, alert, finished))
                return false;
            try
            {
                if (finished.is_valid())
                {
                    auto const id = to_hex(finished.info_hashes().get_best());
                    finished.save_resume_data(lt::torrent_handle::save_info_dict);
                    if (requested_ids.insert(id).second && pending_counter)
                        ++(*pending_counter);
                }
            }
            catch (...)
            {
            }
            return true;
        };

        auto drain_ready_resume_alerts = [&](int* pending_counter) {
            std::vector<lt::alert*> pre_alerts;
            session->session->pop_alerts(&pre_alerts);
            for (auto* alert : pre_alerts)
            {
                if (handle_rename(alert, pending_counter))
                    continue;
                if (auto* saved = lt::alert_cast<lt::save_resume_data_alert>(alert))
                {
                    auto const id = to_hex(saved->params.info_hashes.get_best());
                    if (!id.empty() && !is_removed(session, id) && saved->handle.is_valid())
                        record_resume_save_result(
                            session, write_resume_impl(session->resume_dir, saved->params));
                    if (requested_ids.erase(id) > 0 && pending_counter)
                        --(*pending_counter);
                }
                else if (auto* failed = lt::alert_cast<lt::save_resume_data_failed_alert>(alert))
                {
                    handle_save_failed_alert(failed, pending_counter);
                }
                else if (auto* meta = lt::alert_cast<lt::metadata_received_alert>(alert))
                {
                    if (meta->handle.is_valid())
                    {
                        try
                        {
                            auto const hashes = meta->handle.info_hashes();
                            auto const id = to_hex(hashes.get_best());
                            // Never unmark a removed torrent here: a stale
                            // metadata alert would resurrect its resume file.
                            // Re-adding a torrent already clears the removed
                            // mark in add_torrent_common.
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
        bool final_drain_done = false;
        while (pending > 0 || !session->renames.empty() || !final_drain_done)
        {
            if (pending == 0 && (session->renames.empty() || !final_drain_done))
            {
                // The drain after the wait can itself discover late
                // completions (metadata, priorities, storage moves) and
                // request new saves; loop back and wait for those instead
                // of destroying the session with saves still in flight.
                drain_ready_resume_alerts(&pending);
                final_drain_done = true;
                if (pending > 0)
                {
                    // Work discovered by the final drain gets a fresh
                    // window instead of hitting the (possibly passed)
                    // deadline on the next iteration and breaking out.
                    deadline = std::chrono::steady_clock::now() + std::chrono::seconds(2);
                }
                continue;
            }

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
                if (handle_rename(alert, &pending))
                    continue;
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
                    handle_save_failed_alert(failed, &pending);
                }
                else if (auto* meta = lt::alert_cast<lt::metadata_received_alert>(alert))
                {
                    // A completion arriving during the wait must request a
                    // fresh save (and extend `pending`), or the resume on
                    // disk keeps the pre-metadata state.
                    if (meta->handle.is_valid())
                    {
                        try
                        {
                            auto const id = to_hex(meta->handle.info_hashes().get_best());
                            if (!id.empty() && !is_removed(session, id))
                            {
                                meta->handle.save_resume_data(lt::torrent_handle::save_info_dict);
                                if (requested_ids.insert(id).second)
                                    ++pending;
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
                                if (requested_ids.insert(id).second)
                                    ++pending;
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
                                if (requested_ids.insert(id).second)
                                    ++pending;
                            }
                        }
                        catch (...)
                        {
                        }
                    }
                }
            }
        }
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
        enforce_bound_address_guard(session);
        retry_waiting_resumes(session);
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
            lt::torrent_handle renamed;
            if (handle_rename_alert(session, alert, renamed))
            {
                if (renamed.is_valid())
                {
                    try
                    {
                        renamed.save_resume_data(lt::torrent_handle::save_info_dict);
                    }
                    catch (...)
                    {
                    }
                }
            }
            else if (auto* saved = lt::alert_cast<lt::save_resume_data_alert>(alert))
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
                        auto const id = to_hex(moved->handle.info_hashes().get_best());
                        if (!id.empty() && !is_removed(session, id))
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
                        auto const id = to_hex(hashes.get_best());
                        // Never unmark a removed torrent here: a stale
                        // metadata alert would otherwise resurrect its
                        // resume file at the next save. Re-adding a torrent
                        // already clears the removed mark in
                        // add_torrent_common.
                        if (!id.empty() && !is_removed(session, id))
                        {
                            invalidate_status_cache(session, meta->handle);
                            meta->handle.save_resume_data(lt::torrent_handle::save_info_dict);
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
                // Lost rename alerts would leave a rename pending forever.
                session->renames.clear();
                session->display_names.clear();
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
                            session->disk_errors[id] = {msg, false};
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
                // or moved into proxy_config_guard_paused (vt_fail_close_proxy_ex),
                // otherwise a late connection error from the previous endpoint
                // overwrites the fail-closed configuration reason.
                if (socks->error && session->proxy_type == 1 && !session->proxy_config_guard_paused)
                    set_proxy_error(session, VT_ERR_NONE, socks->error.message());
            }
            else if (auto* gone = lt::alert_cast<lt::torrent_removed_alert>(alert))
            {
                session->released_ids.insert(to_hex(gone->info_hashes.get_best()));
                if (gone->info_hashes.has_v1())
                    session->released_ids.insert(to_hex(gone->info_hashes.v1));
            }
            else if (auto* update = lt::alert_cast<lt::state_update_alert>(alert))
            {
                for (auto const& status : update->status)
                {
                    try
                    {
                        auto const id = to_hex(status.info_hashes.get_best());
                        if (!is_removed(session, id)
                            && session->invalidated_status_ids.count(id) == 0)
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

}
