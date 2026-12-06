#ifndef VERTEX_TORRENT_H
#define VERTEX_TORRENT_H

/* THREADING
   Every function that takes a vt_session* may be called from any thread: the
   bridge serializes access internally with a mutex, so callers do not have to
   provide their own. The only exception is vt_session_destroy, which must be
   the last call for that session and must not race with other calls: it
   deletes the object.

   Strings returned as char* are allocated with strdup and must be released
   with vt_free_string. Functions returning vt_session* return NULL on failure
   and, when available, fill the error_message out-parameter. */

#ifdef __cplusplus
extern "C" {
#endif

typedef struct vt_session vt_session;

/* Creates the session without a proxy. PEX is a session-level plugin in
   libtorrent, so changing it requires recreating the session. LSD, DHT and
   UPnP/NAT-PMP are runtime session settings updated via vt_apply_settings_ex.
   Prefer vt_session_create_configured when proxy or version configuration is
   needed at startup.

   bind_address optionally pins the session to one local address (typically a
   VPN tunnel address such as the WireGuard interface). It sets both
   listen_interfaces and outgoing_interfaces, so the listening socket and every
   outgoing connection use that address only; libtorrent rejects incoming
   traffic on any other local interface. NULL or "" listens on every interface,
   which is the default. The C bridge validates literal IPv4/IPv6 addresses (not
   device names); the Swift preferences layer further restricts UI input to
   canonical unicast IPv4 addresses.

   On failure returns NULL and, when error_message is not NULL, stores a
   malloc'd description of the failure to free with vt_free_string. */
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
                                   char** error_message);

/* Creates the session with optional SOCKS5 proxy settings applied to the
   initial settings_pack BEFORE the network thread starts and before resume
   files are loaded, preventing any startup clearnet leak window. `app_version`
   sets the Vertex/<version> User-Agent string dynamically and derives the
   `-VT…-` peer fingerprint from the same version, so the two never drift. */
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
                                         char** error_message);

/* Extended startup entry point that also applies `max_active` (<= 0 means
   unlimited) in the initial settings_pack BEFORE resume files are loaded, so
   queued torrents cannot spike above the active limit during startup. */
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
                                            char** error_message);

/* Extended startup entry point that also configures initial uTP (BEP 29) peer
   transport while always setting mixed_mode_algorithm = prefer_tcp. */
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
                                            char** error_message);

/* Extended startup entry point that also configures whether DHT is allowed
   while a SOCKS5 proxy is active (`enable_proxy_dht`, default 0 = disabled
   to prevent bootstrap DNS leaks). */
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
                                            char** error_message);

/* v4 adds `connections_limit` to the initial settings_pack: the ceiling on
   simultaneous peer connections. Values <= 0 fall back to 400. A process whose
   file-descriptor limit is lower than this can still hit EMFILE, so the caller
   should raise RLIMIT_NOFILE before creating the session. */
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
                                            char** error_message);

/* Saves resume data and destroys the session. It can wait up to ~3 seconds:
   callers must invoke it off the main/UI thread. */
void vt_session_destroy(vt_session* session);
void vt_session_poll(vt_session* session);

char* vt_snapshot_json(vt_session* session);
char* vt_detail_json(vt_session* session, const char* torrent_id);
char* vt_last_error(vt_session* session);
char* vt_magnet_uri(vt_session* session, const char* torrent_id);

/* Both add functions resolve `save_path` (or the session default when it is
   NULL/empty) and fail with -1 when that folder is not writable: the torrent is
   never silently moved to another destination. */
int vt_add_magnet(vt_session* session,
                  const char* uri,
                  const char* save_path,
                  int paused,
                  int sequential);

int vt_add_torrent_file(vt_session* session,
                        const char* path,
                        const char* save_path,
                        int paused,
                        int sequential);

/* Connect an already-added torrent to an explicit peer. This is used by the
   deterministic loopback integration tests and can also be useful for
   diagnostics; it does not enable any external discovery service. */
int vt_add_peer(vt_session* session,
                const char* torrent_id,
                const char* host,
                int port);

int vt_control(vt_session* session, const char* torrent_id, const char* action);

/* Caps how many torrents may be active at the same time. Torrents that do not
   fit stay paused and auto-managed until a slot frees up (they show up as
   "queued"); a manual pause or `dequeue` takes a torrent out of the queue.
   max_active <= 0 means unlimited. Returns 0 on success. */
int vt_set_active_limit(vt_session* session, int max_active);

/* Replaces the tracker list of a torrent. `urls` is a newline-separated list;
   blank lines are ignored, every entry must be an absolute URL (it contains
   "://") and the list is limited to 128 entries of at most 2 KiB each. Returns
   0 on success, -1 with `last_error` set otherwise. The new list is written to
   the resume data, so it survives a restart. */
int vt_set_trackers(vt_session* session, const char* torrent_id, const char* urls);
int vt_set_file_priority(vt_session* session, const char* torrent_id, int file_index, int priority);
int vt_set_all_file_priorities(vt_session* session, const char* torrent_id, int priority);

/* Caps download and upload bandwidth for a single torrent. Both values are
   bytes per second; 0 (or a negative value) clears that limit, meaning
   unlimited. A per-torrent limit can only lower the global limit, never raise
   it. Returns 0 on success, -1 with `last_error` set otherwise.

   libtorrent does not serialize these limits in the resume data, so the caller
   owns their persistence and must reapply them after loading a session. */
int vt_set_torrent_limits(vt_session* session,
                          const char* torrent_id,
                          int download_limit_bytes,
                          int upload_limit_bytes);

/* Moves the downloaded files of an already-added torrent to `save_path`.
   `save_path` is normalized with the session rules and must be a writable
   directory; otherwise returns -1 with `last_error` set. The actual move runs
   on libtorrent's disk thread and updates the resume data when completed. */
int vt_move_storage(vt_session* session, const char* torrent_id, const char* save_path);
/* Runtime settings update. Returns 0 on success. bind_address follows the same
   rules as vt_session_create_full: NULL or "" restores listening on every
   interface. Changing it rebinds the sockets and resets the UPnP/NAT-PMP state,
   because a mapping belongs to the address that requested it. */
int vt_apply_settings_ex(vt_session* session,
                         int listen_port,
                         int download_limit_bytes,
                         int upload_limit_bytes,
                         int enable_dht,
                         int enable_upnp,
                         int enable_lsd,
                         const char* bind_address);

/* Enables or disables incoming and outgoing uTP (BEP 29) peer connections at
   runtime while keeping mixed_mode_algorithm = prefer_tcp. Returns 0 on success. */
int vt_set_utp_enabled(vt_session* session, int enable_utp);

/* Returns 1 when libtorrent's rate_limit_ip_overhead is enabled, 0 when
   disabled, or -1 if session is NULL or invalid. */
int vt_rate_limit_ip_overhead_enabled(vt_session* session);

/* Proxy configuration (SOCKS5). proxy_type: 0 = None, 1 = SOCKS5.
   hostname: server name or IP. port: proxy port (default 1080).
   username/password: optional credentials for RFC 1929 authentication. When
   username is non-empty libtorrent is configured with the socks5_pw type so
   the credentials are actually sent; a password alone cannot authenticate.
   Returns 0 on success. */
int vt_apply_proxy_settings(vt_session* session,
                            int proxy_type,
                            const char* hostname,
                            int port,
                            const char* username,
                            const char* password);

/* Controls whether DHT may run while a SOCKS5 proxy is active (`allow_dht` != 0).
   UPnP/NAT-PMP remain disabled, and fail-closed proxy states still force DHT off.
   Returns 0 on success. */
int vt_set_proxy_allow_dht(vt_session* session, int allow_dht);

/* Updates the simultaneous peer connection ceiling at runtime. Values <= 0
   fall back to 400. Raising it also requires a higher RLIMIT_NOFILE, otherwise
   accept() fails with EMFILE; the app raises the limit at launch. Returns 0 on
   success. */
int vt_set_connections_limit(vt_session* session, int connections_limit);

/* Re-announces every active (unpaused) torrent to the DHT. It is the "bootstrap
   now" action: it does nothing when the DHT is disabled or blocked by a
   fail-closed proxy/bind state. Returns 0 on success, 1 when there was nothing
   to do (DHT off or no active torrent), -1 otherwise. */
int vt_dht_announce_active(vt_session* session);

/* Restarts the DHT node with the default bootstrap nodes, so a node that lost
   all of its routing table peers reconnects without a full session restart. It
   is a no-op (returns 1) when the DHT is intentionally disabled. Returns 0 on
   success, -1 on failure. */
int vt_dht_rebootstrap(vt_session* session);

/* Returns 1 when libtorrent's enable_dht is currently active in the session
   settings, 0 when disabled, or -1 if session is NULL or invalid. */
int vt_dht_enabled(vt_session* session);

/* Clears any active proxy error recorded in the session. */
void vt_clear_proxy_error(vt_session* session);

/* Enforces fail-closed state when a proxy is requested with invalid settings:
   disables DHT and UPnP/NAT-PMP, drops existing peer connections, pauses the
   session, and records `error_reason` until a valid proxy configuration (or
   proxy_type = 0) is applied via vt_apply_proxy_settings. */
void vt_fail_close_proxy(vt_session* session, const char* error_reason);

/* Updates the fallback folder used when a torrent is added without an explicit
   save path. The folder is created if needed. Returns 0 on success. */
int vt_set_default_save_path(vt_session* session, const char* path);

/* Normalizes a save path with the same rules used by the engine: trim, expand
   ~, use the parent folder for a file or .torrent, and fall back when empty.
   Returns a malloc'd string to free with vt_free_string. */
char* vt_normalize_save_path(const char* requested, const char* fallback);

/* Escapes a string as JSON with strict RFC 3629 UTF-8 validation. Replaces
   malformed or non-UTF-8 bytes with \ufffd. Returns a malloc'd string to free
   with vt_free_string. */
char* vt_json_escape(const char* input);

/* Returns 1 if input is valid RFC 3629 UTF-8, 0 otherwise. */
int vt_is_valid_utf8(const char* input);

/* Derives the Vertex peer fingerprint `-VT<maj><min_base36><patch2>-` from a
   version string such as "1.20.0" (the minor version is encoded in base 36,
   the patch is zero-padded to two digits and trailing text is ignored). Used
   internally when a session is created so the fingerprint can never drift
   from the version in Info.plist. Returns the last-resort fallback
   "-VT1K00-" when no leading numeric component can be parsed. Returns a
   malloc'd string to free with vt_free_string. */
char* vt_peer_fingerprint_for_version(const char* version);

void vt_free_string(char* value);

#ifdef __cplusplus
}
#endif

#endif
