#include "vertex_internal.hpp"

#include <libtorrent/file_storage.hpp>

using namespace vertex_bridge;

extern "C" {

char* vt_snapshot_json(vt_session* session)
{
    if (!session || !session->session)
        return nullptr;
    VT_LOCK_SESSION(session);

    // Declared outside the try so the catch can restore undelivered alerts.
    std::deque<std::string> alert_errors;
    auto restore_alert_errors = [&]() {
        try
        {
            session->alert_errors.insert(
                session->alert_errors.begin(), alert_errors.begin(), alert_errors.end());
            while (session->alert_errors.size() > vt_session::max_alert_errors)
                session->alert_errors.pop_front();
        }
        catch (...)
        {
        }
    };
    try
    {
        std::ostringstream out;
        out.imbue(std::locale::classic());

        alert_errors.swap(session->alert_errors);

        std::int64_t download_rate = 0;
        std::int64_t upload_rate = 0;
        int active = 0;
        int paused = 0;

        auto handles = session->session->get_torrents();
        // Drop the caches of removed torrents once clearly larger than the
        // live set; the snapshot repopulates lazily. All three together:
        // clearing invalidated_status_ids alone would revalidate stale
        // status_cache entries for one poll.
        if (session->status_cache.size() > handles.size() * 2 + 64
            || session->invalidated_status_ids.size() > handles.size() * 2 + 64
            || session->disk_errors.size() > handles.size() * 2 + 64
            || session->display_names.size() > handles.size() * 2 + 64)
        {
            session->display_names.clear();
            session->status_cache.clear();
            session->invalidated_status_ids.clear();
            session->disk_errors.clear();
        }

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
                auto disk_err_it = session->disk_errors.find(cache_id);
                if (disk_err_it != session->disk_errors.end())
                {
                    if (has_flag(status.flags, lt::torrent_flags::upload_mode))
                        disk_err_it->second.seen_upload_mode = true;
                    else if (disk_err_it->second.seen_upload_mode)
                    {
                        session->disk_errors.erase(disk_err_it);
                        disk_err_it = session->disk_errors.end();
                    }
                }
                std::string const& fallback_disk_error =
                    disk_err_it != session->disk_errors.end() ? disk_err_it->second.message : empty_disk_error;
                std::ostringstream entry;
                entry.imbue(std::locale::classic());
                append_torrent_json(entry, status, fallback_disk_error,
                                    display_name(session, handle, cache_id, status.has_metadata));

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
        out << "\"waiting_torrents\":[";
        first = true;
        for (auto const& entry : session->waiting_resumes)
        {
            if (!first)
                out << ',';
            first = false;
            out << "{\"id\":\"" << entry.id << "\",";
            if (!entry.v1_id.empty())
                out << "\"v1_id\":\"" << entry.v1_id << "\",";
            out << "\"name\":\"" << json_escape(entry.name) << "\",";
            out << "\"save_path\":\"" << json_escape(entry.save_path) << "\"}";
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
        out << "\"network_blocked\":" << (link_may_send_now(session) ? "false" : "true") << ",";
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
        char* result = ::strdup(text.c_str());
        if (!result)
        {
            // strdup failure does not throw, so the catch-restore below
            // would never run: restore here or the alerts are lost.
            restore_alert_errors();
            return nullptr;
        }
        return result;
    }
    catch (...)
    {
        // The build failed after swapping alert_errors out: put the
        // undelivered alerts back at the front (preserving order) so the
        // next snapshot still surfaces them instead of losing them.
        restore_alert_errors();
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
                auto const renames = handle.get_renamed_files();
                lt::filenames const names(storage, renames);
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
                    out << "\"path\":\"" << json_escape(names.file_path(index)) << "\",";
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
                // Widen before adding: scrape counts are tracker-supplied
                // ints, and INT_MAX + INT_MAX would be signed overflow.
                return (static_cast<std::int64_t>(candidate.scrape_complete)
                        + candidate.scrape_incomplete)
                       > (static_cast<std::int64_t>(current.scrape_complete)
                          + current.scrape_incomplete);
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

}
