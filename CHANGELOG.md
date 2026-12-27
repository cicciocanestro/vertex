# Changelog

## [Unreleased]

### English
- **File lists are now sorted by name**, folder by folder, and can be sorted by size, both in the inspector and when adding a `.torrent`.

### Italiano
- **Gli elenchi dei file ora sono ordinati per nome**, cartella per cartella, e si possono ordinare per dimensione, sia nel pannello dettagli sia quando aggiungi un `.torrent`.

## [2.1.0] — 2026-12-24

### English
- **A dropped tunnel now stops everything without a proxy too.** With only an interface bound, the DHT stayed on and resolved names with the system DNS. The session now pauses until the address returns.
- **A VPN that returns with a new address is proposed to you**, in a notice, in Settings and in Network diagnostics. Nothing changes until you accept.
- **Choose the files to download** when adding a `.torrent` from the add window, with the selected size and the free space.
- **Removing a torrent with its files now moves them to the Trash.** Your own files in the same folder stay; on a volume without a Trash everything stays.
- **Verify files**: check a torrent's data again; a paused torrent stays paused.
- **Prevent sleep while downloading**, a new option in Behavior, off by default.
- **Several magnet links at once**, one per line.
- **Stop seeding after a time** as well as at a ratio, with its own limits per torrent.
- **Reorder the download queue** from the torrent's menu; the order survives a restart.
- **Move completed downloads** to another folder, off by default.
- **Check for updates** opens the releases page in your browser.
- While the network is blocked, torrents and the status bar now say so instead of showing "Download".
- Fixed: a torrent you resumed past the seed ratio was paused again at the next launch.
- Fixed: two magnet links pasted together became a single torrent.
- Fixed: menus flickered while data was coming in, so a submenu was hard to click.
- Fixed: after a restart the queue followed an arbitrary order instead of the one you added.

### Italiano
- **Un tunnel caduto ora ferma tutto anche senza proxy.** Con la sola interfaccia associata la DHT restava accesa e risolveva i nomi con il DNS di sistema. Ora la sessione va in pausa finché l'indirizzo non torna.
- **Una VPN che torna con un nuovo indirizzo ti viene proposta**, con un avviso, nelle Impostazioni e in Diagnostica rete. Non cambia nulla finché non accetti.
- **Scegli i file da scaricare** quando aggiungi un `.torrent` dalla finestra di aggiunta, con dimensione scelta e spazio libero.
- **Rimuovere un torrent con i suoi file ora li sposta nel Cestino.** I tuoi file nella stessa cartella restano; su un volume senza Cestino resta tutto.
- **Verifica file**: ricontrolla i dati di un torrent; un torrent in pausa resta in pausa.
- **Impedisci lo stop durante i download**, nuova opzione in Comportamento, disattivata all'inizio.
- **Più link magnet insieme**, uno per riga.
- **Ferma il seed dopo un tempo**, oltre che a un rapporto, con limiti propri per ogni torrent.
- **Riordina la coda dei download** dal menu del torrent; l'ordine resta dopo il riavvio.
- **Sposta i download completati** in un'altra cartella, disattivata all'inizio.
- **Controlla aggiornamenti** apre la pagina delle release nel browser.
- Con la rete bloccata, i torrent e la barra di stato ora lo dicono invece di mostrare "Download".
- Corretto: un torrent ripreso oltre il rapporto di seed tornava in pausa all'avvio successivo.
- Corretto: due link magnet incollati insieme diventavano un solo torrent.
- Corretto: con dati in arrivo i menu lampeggiavano e un sottomenu era difficile da cliccare.
- Corretto: dopo il riavvio la coda seguiva un ordine casuale invece di quello di aggiunta.

## [2.0.2] — 2026-12-22

### English
- **Large v2 and hybrid torrents no longer disappear after a restart.** From a few GB up, their saved data exceeded an internal limit and was set aside without notice. Torrents lost this way come back by themselves, and any unreadable file is now reported.
- **An external disk that is not connected no longer moves your torrents.** At launch they wait, with a notice, and return when the disk is back; before, they switched to the default folder and could download again. To use another folder, add the torrent again.
- The Watch folder now imports `.torrent` files that are copied slowly.
- A disk error disappears from the list when the download resumes by itself.
- Hybrid magnets keep their speed limit and selection once the metadata arrives.
- The DHT panel says when there was nothing to announce or reconnect.
- An invalid "Maximum connections" value is now flagged in the Settings sidebar, and an unlimited system file limit is no longer lowered.

### Italiano
- **I torrent v2 e ibridi grandi non spariscono più dopo un riavvio.** Da pochi GB in su i loro dati salvati superavano un limite interno e venivano messi da parte senza avviso. I torrent persi così tornano da soli, e ogni file illeggibile ora viene segnalato.
- **Un disco esterno scollegato non sposta più i tuoi torrent.** All'avvio restano in attesa, con un avviso, e tornano quando il disco è di nuovo collegato; prima passavano alla cartella predefinita e potevano riscaricarsi. Per usare un'altra cartella, aggiungi di nuovo il torrent.
- La cartella monitorata ora importa anche i file `.torrent` copiati lentamente.
- Un errore del disco sparisce dall'elenco quando il download riprende da solo.
- I magnet ibridi mantengono limite di velocità e selezione all'arrivo dei metadati.
- Il pannello DHT avvisa quando non c'era nulla da annunciare o ricollegare.
- Un valore non valido di "Connessioni massime" ora è segnalato nella barra laterale delle Impostazioni, e un limite di file di sistema illimitato non viene più abbassato.

## [2.0.1] — 2026-12-15

### English
- **Interface binding no longer leaves a local-discovery socket open.** With an interface bound, Local Service Discovery (LSD) kept a UDP socket on port 6771 open on all interfaces. Choosing an interface now switches LSD off (you can re-enable it in Settings, which warns about it).
- The macOS "local network" prompt now explains that Vertex uses it only for BitTorrent (LAN peers and listening sockets). README gains a FAQ on what a network monitor shows.

### Italiano
- **L'associazione a un'interfaccia non lascia più aperto un socket di scoperta locale.** Con un'interfaccia associata la LSD teneva aperto un socket UDP sulla porta 6771 su tutte le interfacce. Scegliere un'interfaccia ora spegne la LSD (puoi riattivarla nelle Impostazioni, che avvisano).
- L'avviso di macOS sulla "rete locale" ora spiega che Vertex la usa solo per BitTorrent (peer in LAN e socket in ascolto). Il README ha una FAQ su cosa mostra un monitor di rete.

## [2.0.0] — 2026-12-13

### English
- **Vertex 2.0 is the first stable release.** From now on, releases bring security fixes, bug fixes and support for new macOS versions; no new features are planned.
- **Local peer discovery (LSD) is now always off with a SOCKS5 proxy**, and while an invalid proxy configuration blocks the connection, so your torrents are never advertised on the local network in those states.
- **Tested on macOS 26 and macOS 27**: every build now runs the test suite on the newer macOS versions and launches the downloadable app there.
- Apple notarization and Intel Macs are not planned for now (see the README).
- Internal cleanup with no behavior change.

### Italiano
- **Vertex 2.0 è la prima release stabile.** Da ora le release portano correzioni di sicurezza, correzioni di bug e il supporto alle nuove versioni di macOS; non sono previste nuove funzioni.
- **La scoperta locale dei peer (LSD) ora è sempre spenta con un proxy SOCKS5** e mentre una configurazione del proxy non valida blocca la connessione, così in quegli stati i tuoi torrent non vengono mai annunciati sulla rete locale.
- **Provato su macOS 26 e macOS 27**: ogni build ora esegue i test sulle versioni più recenti di macOS e vi avvia l'app scaricabile.
- Notarizzazione Apple e Mac Intel per ora non sono previsti (vedi il README).
- Riordino interno senza cambi di comportamento.

## [1.23.5] — 2026-12-13

### English
- **Completion notifications now show a banner while Vertex is in front.** Before, they went silently into Notification Center if the Vertex window was active.
- **How to verify a download**: the README explains how to check with `gh attestation verify` that a DMG was built by this repository's CI.
- Internal cleanup with no behavior change; new `CONTRIBUTING.md` for contributors.

### Italiano
- **Le notifiche di completamento mostrano il banner anche con Vertex in primo piano.** Prima, se la finestra di Vertex era attiva, finivano senza avviso nel Centro Notifiche.
- **Come verificare un download**: il README spiega come controllare con `gh attestation verify` che una DMG sia stata compilata dalla CI di questo repository.
- Riordino interno senza cambi di comportamento; nuovo `CONTRIBUTING.md` per chi vuole contribuire.

## [1.23.4] — 2026-12-13

### English
- **DHT stops when the tunnel drops at runtime**: with SOCKS5, the DHT opt-in and a bound interface, a tunnel that disappeared between two polls (no settings change) paused the session but left the DHT node running, because `lt::session::pause()` does not stop it. The bound-interface guard now switches the DHT off when it pauses the session and back on when it releases it. 1.23.3 only covered the settings-change path.
- **Test hook**: `vt_simulate_bound_address_absent` lets the suite drop the bound interface without root; it can only tighten the guard. Every presence check goes through one helper, so the hook covers them all.
- 204 tests.

### Italiano
- **La DHT si ferma quando il tunnel cade a runtime**: con SOCKS5, opt-in DHT e interfaccia associata, un tunnel sparito tra due poll (senza cambi di impostazioni) metteva in pausa la sessione ma lasciava attivo il nodo DHT, perché `lt::session::pause()` non lo ferma. La guardia dell'interfaccia ora spegne la DHT quando mette in pausa la sessione e la riaccende quando la rilascia. La 1.23.3 copriva solo il percorso del cambio di impostazioni.
- **Hook di test**: `vt_simulate_bound_address_absent` permette alla suite di far sparire l'interfaccia associata senza root; può solo rendere la guardia più restrittiva. Ogni controllo di presenza passa da un unico helper, così l'hook li copre tutti.
- 204 test.

## [1.23.3] — 2026-12-13

### English
- **DHT stays off while the fail-closed guard holds**: `dht_effectively_enabled()` is now the single decision behind `enable_dht` for the settings pass and the proxy pass. With SOCKS5 active and the DHT opt-in, a settings change no longer started the DHT node while the bound interface was absent or the session was guard-paused (libtorrent resolves bootstrap nodes with the system resolver). `enforce_bound_proxy_guard` restores the DHT when the guard clears, so no further change is needed. Without a proxy the behaviour is unchanged.
- **ETA rounding**: the remaining time is rounded up instead of truncated, so less than a second left is no longer shown as "Completed" on a torrent that is still downloading (row, narrow row and inspector). `0` can only mean nothing left; `-1` still means unknown.
- **Row actions use the visible selection**: a torrent that left the filtered list because its state changed (it finished while "Downloading" was active) can no longer be acted on by the row menu, delete or limits batch while the user cannot see it; batch counts match the visible rows.
- **Password typed just before quitting**: the Settings password edit is recorded while it waits for the debounce and flushed synchronously on quit, so ⌘Q right after typing no longer loses it. A failed save stays pending instead of being dropped.
- 203 tests.

### Italiano
- **DHT spenta finché la guardia fail-closed tiene la sessione**: `dht_effectively_enabled()` è ora l'unica decisione dietro `enable_dht` per il pass delle impostazioni e quello del proxy. Con SOCKS5 attivo e opt-in DHT, un cambio di impostazioni non avviava più il nodo DHT mentre l'interfaccia associata era assente o la sessione era in pausa di guardia (libtorrent risolve i nodi di bootstrap col resolver di sistema). `enforce_bound_proxy_guard` ripristina la DHT quando la guardia si libera, senza bisogno di altre modifiche. Senza proxy il comportamento è invariato.
- **Arrotondamento ETA**: il tempo rimanente è arrotondato per eccesso invece che troncato, così meno di un secondo residuo non viene più mostrato come "Completato" su un torrent ancora in download (riga, riga compatta e inspector). `0` può significare solo "niente da scaricare"; `-1` resta "sconosciuto".
- **Azioni di riga sulla selezione visibile**: un torrent uscito dalla lista filtrata perché il suo stato è cambiato (è finito mentre era attivo "Download") non può più essere oggetto di menu contestuale, eliminazione o limiti in blocco mentre l'utente non lo vede; i conteggi dei batch corrispondono alle righe visibili.
- **Password digitata subito prima di uscire**: la modifica alla password nelle Impostazioni viene registrata mentre attende il debounce e salvata in modo sincrono all'uscita, così ⌘Q subito dopo la digitazione non la perde più. Un salvataggio fallito resta pendente invece di essere scartato.
- 203 test.

## [1.23.2] — 2026-12-12

### English
- **Post-audit fixes**: a fresh full examination of 1.23.1 found (and this release fixes) a CI signing gate that could never fire (`GITHUB_REF_NAME` is the short tag, not `refs/tags/*`), a dependency stamp that hashed the regular dylib behind the symlink instead of the versioned symlink actually linked, and an infinite loop in tracker disambiguation when duplicate trackers sit at the clamped tier cap (now wraps `Int.max` to 0; regression test added).
- **Bridge**: the bound-interface guard now records its paused flag only after `pause()`/`resume()` succeed; the active-limit mirror follows `apply_settings` immediately; session destroy shares failed-save handling between drain and wait loop and grants a fresh window to saves discovered by the final drain; rollback snapshots live inside the `try` and the protected region covers settings-pack building; fail-close steps are isolated so one throw cannot skip the peer drop; snapshot restores undelivered alert errors also on `strdup` failure and prunes its caches together; `.torrent` file import follows user-chosen symlink aliases safely through one `O_NONBLOCK` descriptor (inode pinned by the fd, FIFO rejected by `fstat`) instead of rejecting them with a misleading stat error.
- **Engine/UI**: the diagnostics port test renders and copies the endpoint for the port actually tested; the Add sheet cannot be dismissed by the system while submitting; the early SOCKS5 fail-close records its marker (no repeated lockdowns while path resolution is pending); session-operation callbacks always fire on shutdown; edits made during startup are applied when the session finishes starting; the shutdown watchdog task is stored and cancelled on normal completion; the seed-ratio satisfied set survives PEX restarts (manual resumes past the limit stay resumed); batch removal no longer prunes persisted caps from a stale snapshot; password-storage migration guards are symmetric; the reduced-speed accessibility label includes the configured limits; Settings no longer flashes a false "interface unavailable" before the first scan.
- **Build/release**: destructive-path guards normalize trailing slashes and `.`/`..` components and re-check physically resolved paths, and overlapping prefix/src/downloads layouts are rejected; signing-work cleanup canonicalizes before deleting; `verify-bundle.sh` also containment-checks collected Mach-O symlinks; downloads abort on stalls (`--speed-limit/--speed-time`), not only on total time; certificate CN validation rejects commas, backslashes, `=` and edge spaces. 199 tests.

### Italiano
- **Correzioni post-audit**: un nuovo esame completo della 1.23.1 ha trovato (e questa release corregge) un gate di firma CI che non poteva mai scattare (`GITHUB_REF_NAME` è il nome corto del tag, non `refs/tags/*`), una stamp delle dipendenze che hashava la dylib regolare dietro il symlink invece del symlink versionato effettivamente linkato, e un loop infinito nella disambiguazione dei tracker con duplicati al tetto di tier (ora wrappa `Int.max` a 0; aggiunto test di regressione).
- **Bridge**: la guardia sull'interfaccia vincolata registra ora il flag di pausa solo dopo il successo di `pause()`/`resume()`; il mirror del limite torrent attivi segue immediatamente `apply_settings`; la distruzione della sessione condivide la gestione dei salvataggi falliti tra drain e loop di attesa e concede una nuova finestra ai salvataggi scoperti dal drain finale; gli snapshot di rollback vivono dentro il `try` e la regione protetta copre la costruzione dei settings pack; i passi del fail-close sono isolati così un'eccezione non può saltare la chiusura dei peer; lo snapshot ripristina gli errori di alert non consegnati anche in caso di fallimento di `strdup` e pota le cache insieme; l'importazione `.torrent` segue in sicurezza gli alias symlink scelti dall'utente attraverso un singolo descrittore `O_NONBLOCK` (inode vincolato dall'fd, FIFO rifiutati da `fstat`) invece di rifiutarli con un errore di stat fuorviante.
- **Motore/UI**: il test porta in Diagnostica mostra e copia l'endpoint per la porta effettivamente testata; la sheet Aggiungi non può essere chiusa dal sistema durante l'invio; il fail-close SOCKS5 anticipato registra il suo marker (niente lockdown ripetuti mentre la risoluzione del percorso è pendente); le callback delle operazioni di sessione scattano sempre anche in shutdown; le modifiche fatte durante l'avvio vengono applicate al completamento; il task watchdog di shutdown viene memorizzato e cancellato al completamento normale; il set dei torrent già oltre il limite di ratio sopravvive ai restart PEX (le riprese manuali oltre il limite restano tali); la rimozione in blocco non pota più le cap persistite da uno snapshot stantio; le guardie di migrazione della password proxy sono simmetriche; la label di accessibilità della modalità velocità ridotta include i limiti configurati; Impostazioni non lampeggia più un falso "interfaccia non disponibile" prima della prima scansione.
- **Build/release**: le guardie sui percorsi distruttivi normalizzano slash finali e componenti `.`/`..` e ricontrollano i percorsi risolti fisicamente, e layout prefix/src/downloads sovrapposti vengono rifiutati; la pulizia del work dir di firma canonicalizza prima di cancellare; `verify-bundle.sh` controlla anche il contenimento dei Mach-O symlink raccolti; i download si interrompono in caso di stallo (`--speed-limit/--speed-time`), non solo per tempo totale; la validazione del CN del certificato rifiuta virgole, backslash, `=` e spazi estremi. 199 test.

## [1.23.1] — 2026-12-11

### English
- **Session lifecycle**: `vt_session_destroy` now waits for resume saves requested by late metadata, file-priority and storage-move completions (the final drain runs inside the wait loop); stale metadata alerts can no longer resurrect a removed torrent's `.resume`; snapshot builds restore undelivered alert errors on failure; the post-rename directory fsync is best-effort and no longer reports a successful save as failed.
- **Fail-closed network**: committing the SOCKS5 fail-close no longer waits for download-path resolution; an invalid persisted interface binding fails closed at startup (intentionally unavailable address) instead of silently binding every interface; proxy/bind/DHT/uTP/connection mirrors roll back when `apply_settings` throws; DHT rebootstrap and the SOCKS5 DHT opt-in honor the same guards as announce; peer dropping is isolated per torrent.
- **File imports**: `vt_add_torrent_file` validates and reads through a single `O_NOFOLLOW` descriptor and parses from memory (no pathname-reopen TOCTOU, no FIFO blocking under the session lock); the storage-move pre-check no longer follows symlinks; destination errors distinguish not-a-directory from not-writable.
- **UI state**: the per-torrent limits sheet can no longer trap the UI when all its torrents vanish; Settings/Diagnostics shortcuts no longer replace Add/Limits drafts; Add cancel is inert while submitting; the port-reachability test survives UPnP mapping polls mid-flight; the DHT status control is a real button; shutdown has a 15s watchdog so Cmd+Q cannot leave a windowless zombie process when session destroy hangs.
- **Engine correctness**: batch removal reports per-item outcomes and the first failure, and drops persisted speed caps for actually-removed torrents even on partial failure; proxy-password migration no longer reports success while a Keychain copy survives; add/move completions fire even if the engine is deallocating; a PEX change made while fail-closed is no longer recorded as applied; tracker tiers are clamped against overflow.
- **Build and release**: the dependency stamp now hashes the installed dylibs (tamper-evident reuse); `build-deps.sh` guards destructive paths and validates tar members; `verify-bundle.sh` follows symlinks when collecting Mach-O files and requires bundled dependencies to resolve inside the bundle; signing-cert import converts the PKCS#12 over a file descriptor so the long-lived password never appears in argv; tagged builds now require the signing certificate instead of silently publishing ad-hoc builds; the CycloneDX SBOM is rendered as real JSON; shell scripts are clean at `-S warning`. 199 tests.

### Italiano
- **Ciclo di vita della sessione**: `vt_session_destroy` attende ora anche i salvataggi resume richiesti dai completamenti tardivi di metadati, priorità file e spostamenti di storage (il drain finale gira dentro il loop di attesa); gli alert di metadati stantii non possono più resuscitare il `.resume` di un torrent rimosso; se la costruzione dello snapshot fallisce, gli errori di alert non consegnati vengono ripristinati; il fsync della directory dopo la rinomina è best-effort e non riporta più come fallito un salvataggio riuscito.
- **Rete fail-closed**: l'impegno del fail-close SOCKS5 non attende più la risoluzione del percorso di download; un'associazione interfaccia persistita non valida fallisce chiusa all'avvio (indirizzo intenzionalmente non disponibile) invece di legare silenziosamente ogni interfaccia; i mirror proxy/bind/DHT/uTP/connessioni vengono ripristinati se `apply_settings` lancia; rebootstrap DHT e opt-in DHT su SOCKS5 rispettano le stesse guardie dell'annuncio; la chiusura dei peer è isolata per singolo torrent.
- **Importazione file**: `vt_add_torrent_file` valida e legge attraverso un singolo descrittore `O_NOFOLLOW` e analizza da memoria (niente TOCTOU da riapertura per pathname, niente FIFO che blocca sotto il lock di sessione); il pre-check dello spostamento storage non segue più i symlink; gli errori di destinazione distinguono "non è una cartella" da "non scrivibile".
- **Stato UI**: la sheet dei limiti per torrent non può più bloccare l'interfaccia quando tutti i suoi torrent spariscono; le scorciatoie Impostazioni/Diagnostica non sostituiscono più le bozze di Aggiungi/Limiti; Annulla in Aggiungi è inerte durante l'invio; il test di raggiungibilità della porta sopravvive ai poll di mapping UPnP in volo; il controllo DHT nella status bar è un vero pulsante; lo shutdown ha un watchdog di 15 s così ⌘Q non può lasciare un processo zombie senza finestre se la distruzione della sessione si blocca.
- **Correttezza del motore**: la rimozione in blocco riporta gli esiti per singolo torrent e il primo errore, e rimuove le cap di velocità persistite per i torrent effettivamente rimossi anche in caso di fallimento parziale; la migrazione della password proxy non riporta più successo mentre una copia in Portachiavi sopravvive; le completion di aggiunta/spostamento scattano anche se il motore viene deallocato; una modifica PEX fatta in fail-close non viene più registrata come applicata; i tier dei tracker sono limitati contro gli overflow.
- **Build e release**: la stamp delle dipendenze include ora l'hash delle dylib installate (riuso a prova di manomissione); `build-deps.sh` protegge i percorsi distruttivi e valida i membri dei tar; `verify-bundle.sh` segue i symlink nella raccolta dei Mach-O e richiede che le dipendenze incluse risolvano dentro il bundle; l'import del certificato di firma converte il PKCS#12 via descrittore file così la password di lunga durata non appare mai in argv; le build da tag richiedono ora il certificato di firma invece di pubblicare build ad-hoc in silenzio; la SBOM CycloneDX è generata come JSON reale; gli script shell sono puliti a `-S warning`. 199 test.

## [1.23.0] — 2026-12-10

### English
- **Bridge split**: the 4,003-line `vertex_torrent.cpp` is gone. Session creation now keeps only `vt_session_create_configured_v4` (five legacy wrappers removed, 29 test call sites migrated), and the implementation is split across `session.cpp`, `session_lifecycle.cpp`, `snapshot.cpp`, `torrents.cpp`, `settings.cpp`, `network.cpp`, `errors.cpp`, `strings.cpp` and `internal.cpp` behind `vertex_internal.hpp`. Public `vt_*` entry points remain the only locking boundary; internal helpers never lock. `check-localization.sh` and `check-docs.sh` now scan the whole `Sources/CTorrent/*.cpp` set. 198 tests.
- **Release provenance**: the build job now attaches a GitHub build-provenance attestation (pinned `actions/attest-build-provenance`) to the DMG on tags, the release job verifies signer workflow and source ref before publishing, and `Scripts/update-homebrew-tap.sh` enforces a 24-hour cooldown plus the same attestation check before promoting a release to the tap. The external tap workflow mirrors both checks.

### Italiano
- **Split del bridge**: il file `vertex_torrent.cpp` da 4.003 righe è stato eliminato. La creazione sessione conserva solo `vt_session_create_configured_v4` (cinque wrapper legacy rimossi, 29 call site dei test migrati) e l'implementazione è ora divisa tra `session.cpp`, `session_lifecycle.cpp`, `snapshot.cpp`, `torrents.cpp`, `settings.cpp`, `network.cpp`, `errors.cpp`, `strings.cpp` e `internal.cpp` dietro `vertex_internal.hpp`. Le sole entry point pubbliche `vt_*` restano il confine di locking; gli helper interni non lockano mai. `check-localization.sh` e `check-docs.sh` ora scansionano l'intero insieme `Sources/CTorrent/*.cpp`. 198 test.
- **Provenienza delle release**: il job di build allega ora un'attestazione di provenienza GitHub (action pinnata `actions/attest-build-provenance`) alla DMG sui tag, il job di release verifica workflow firmatario e ref sorgente prima della pubblicazione e `Scripts/update-homebrew-tap.sh` applica un cooldown di 24 ore più la stessa verifica prima di promuovere una release al tap. Il workflow esterno del tap replica entrambi i controlli.

## Archive

Le release dalla 1.22.1 in giù sono in [CHANGELOG-archive.md](CHANGELOG-archive.md).
