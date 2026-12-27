# Changelog archive

Release fino alla 1.23.3. Il changelog corrente è in [CHANGELOG.md](CHANGELOG.md).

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

## [1.22.1] — 2026-12-09

### English
- **Watch Folder under test, with the race windows forced open**: `WatchFolderMonitor` went from 67% to 82% of regions by driving the monitor directly with injected import and trash handlers instead of waiting for a real race. The suite proves the invariants the hardening exists for: a file replaced between the scan and the trash (same path, different inode) never reaches the trash and the attacker's file is left untouched; a trash that throws keeps the file and does not turn into a retry loop, while a genuine modification (atomic write, as a browser download does) makes it a candidate again; `.keepSourceAndIgnoreUntilModified` holds until the file changes; symlinks, directories, empty files, files over the 10 MiB ceiling and non-`.torrent` names are never imported; the trash verification restores an unexpected replacement instead of losing it, and two files with the same name land as `name.torrent` and `name-2.torrent`; disabling, re-configuring with the same values, `stop()` and a watched folder that disappears and comes back are all covered. The only branch left uncovered on purpose is the real `FileManager.trashItem` call, because it would write to the user's own Trash. 198 tests (was 191).

### Italiano
- **Watch Folder sotto test, con le finestre di race aperte a forza**: `WatchFolderMonitor` passa dal 67% all'82% delle regioni pilotando il monitor direttamente con handler di import e Cestino iniettati, invece di aspettare una race reale. La suite dimostra gli invarianti per cui esiste l'indurimento: un file sostituito tra la scansione e il Cestino (stesso percorso, inode diverso) non raggiunge mai il Cestino e il file dell'attaccante resta intatto; un Cestino che lancia conserva il file e non diventa un loop di tentativi, mentre una modifica reale (scrittura atomica, come fa un browser) lo rende di nuovo candidato; `.keepSourceAndIgnoreUntilModified` tiene finché il file non cambia; symlink, cartelle, file vuoti, file oltre il tetto di 10 MiB e nomi che non sono `.torrent` non vengono mai importati; la verifica del Cestino ripristina una sostituzione imprevista invece di perderla, e due file con lo stesso nome finiscono come `name.torrent` e `name-2.torrent`; disattivazione, riconfigurazione con gli stessi valori, `stop()` e una cartella monitorata che sparisce e ritorna sono tutte coperte. L'unico ramo lasciato scoperto di proposito è la vera chiamata `FileManager.trashItem`, perché scriverebbe nel Cestino personale dell'utente. 198 test (erano 191).

## [1.22.0] — 2026-12-09

### English
- **Documentation gate**: `Scripts/check-docs.sh` verifies the facts the documentation states about the repository — the version in `Resources/Info.plist` against the bridge fallback and the newest changelog section, the test count in both READMEs against the `TestRunner.run` calls in the suite, the coverage floor against `Scripts/run-tests.sh`, the pinned dependency versions against `THIRD_PARTY_NOTICES.md`, the supported platform against `Scripts/app.env`, the formatting rules cited in `HANDOFF.txt` against `.swift-format`, every relative link, every repository path and every `vt_*` symbol the docs name, and every script they tell people to run. Historical documents (past release sections, `docs/adr/`, `TEST_RETE.md`) are excluded on purpose: their numbers describe the release they belong to. CI runs it next to the localization gate. Validated against seven deliberate mutations (old test count, old coverage floor, mismatched version, broken relative link, nonexistent repository path, renamed bridge symbol, nonexistent script), all detected.
- **README alignment**: both READMEs still claimed 144 tests and did not name the coverage floor; they now state the real test count, the 70% floor and the areas the new suites cover. 1.21.0 and 1.21.1 never touched those files because they changed nothing the README documents — this one number slipped through.
- **Runtime settings preserve the connection ceiling**: `applySettings()` now reads and validates `connectionsLimit` instead of rebuilding the configuration with the 400 default, the settings sheet reacts to the field, a successful partial apply records it, and the process file-descriptor limit is raised again when the ceiling changes. A regression drives two consecutive preference updates through the real coordinator.
- **No filesystem or GeoIP work on the main actor**: the download path is normalized on a background queue with a generation token before settings are applied, GeoIP tables are preloaded once and looked up from memory, and the Finder/toast existence checks run off the main thread. The fail-closed proxy remains the first session operation.
- **Watch Folder TOCTOU closed**: candidates are opened with `O_NOFOLLOW`, read from that descriptor and parsed from memory through the new `vt_add_torrent_buffer`, so a path replaced after scanning cannot change what is imported. The trash handler verifies the moved inode and contents and restores an unexpected replacement; deterministic tests cover both windows.
- **Resume and decoding failures are observable**: failed resume writes enter the bounded alert queue once per failure/recovery transition and use a localized message, while snapshot and detail decode failures are logged by transition instead of disappearing through `try?`. 191 tests (was 185) and 443 localized keys (was 442).

### Italiano
- **Gate della documentazione**: `Scripts/check-docs.sh` verifica i fatti che i documenti dichiarano sul repository — la versione in `Resources/Info.plist` contro il fallback del bridge e la sezione più recente del changelog, il numero di test nei due README contro le chiamate `TestRunner.run` della suite, la soglia di copertura contro `Scripts/run-tests.sh`, le versioni fissate delle dipendenze contro `THIRD_PARTY_NOTICES.md`, la piattaforma supportata contro `Scripts/app.env`, le regole di formattazione citate in `HANDOFF.txt` contro `.swift-format`, ogni link relativo, ogni percorso del repository e ogni simbolo `vt_*` che i documenti nominano, e ogni script che dicono di eseguire. I documenti storici (sezioni delle release passate, `docs/adr/`, `TEST_RETE.md`) sono esclusi di proposito: i loro numeri descrivono la release a cui appartengono. La CI lo esegue accanto al gate di localizzazione. Validato contro sette mutazioni deliberate (conteggio test vecchio, soglia vecchia, versione disallineata, link relativo rotto, percorso inesistente, simbolo del bridge rinominato, script inesistente), tutte rilevate.
- **Allineamento dei README**: entrambi i README dichiaravano ancora 144 test e non citavano la soglia di copertura; ora dichiarano il numero reale di test, la soglia del 70% e le aree coperte dalle nuove suite. Le release 1.21.0 e 1.21.1 non avevano mai toccato quei file perché non cambiavano nulla di ciò che il README descrive — è stato questo numero a sfuggire.
- **Le impostazioni runtime conservano il tetto di connessioni**: `applySettings()` legge e valida ora `connectionsLimit` invece di ricostruire la configurazione con il default 400, la schermata Impostazioni reagisce al campo, un'applicazione parziale riuscita lo registra e il limite dei file descriptor viene alzato di nuovo quando il tetto cambia. Una regressione guida due aggiornamenti consecutivi attraverso il vero coordinatore.
- **Nessun I/O filesystem o GeoIP sul main actor**: il percorso download viene normalizzato in background con un token di generazione prima di applicare le impostazioni, le tabelle GeoIP vengono precaricate una volta e consultate in memoria, e i controlli di esistenza per Finder e toast girano fuori dal main thread. Il proxy fail-closed resta la prima operazione della sessione.
- **TOCTOU della Watch Folder chiusa**: i candidati vengono aperti con `O_NOFOLLOW`, letti da quel descriptor e analizzati dalla memoria attraverso il nuovo `vt_add_torrent_buffer`, così un percorso sostituito dopo la scansione non può cambiare ciò che viene importato. Il gestore del Cestino verifica inode e contenuto spostati e ripristina una sostituzione imprevista; test deterministici coprono entrambe le finestre.
- **Errori di resume e decoding osservabili**: i salvataggi resume falliti entrano una volta per transizione nella coda bounded degli alert e usano un messaggio localizzato, mentre i fallimenti di decoding di snapshot e dettaglio vengono registrati per transizione invece di sparire con `try?`. 191 test (erano 185) e 443 chiavi localizzate (erano 442).

## [1.21.2] — 2026-12-07

### English
- **Proxy password storage under test**: the two files that handle the SOCKS5 password were the least covered in the project. `Keychain` (27% of regions) is now driven through an injected `Keychain.Backend`, a four-call seam over the Security framework that exists only under `DEBUG`: the read/update/add/delete logic, the `errSecItemNotFound` vs. real-error distinction and the disabled path are all exercised without the test runner ever creating or reading an item in the login keychain. `ProxyPasswordStore` grew the failure paths it was missing: a password file over the 64 KiB limit, a path that is not a regular file, a missing folder, an unreadable file, a write that cannot create its folder, and both migration directions against a fake keychain, including the rule that a failed migration never deletes the source. Coverage: `Keychain` 27% → 91%, `ProxyPasswordStore` 76% → 84%. The only uncovered lines left are the four `SecItem*` calls themselves.
- **Engine actions under test**: `TorrentEngine+Actions.swift` was the least covered core file (43%). A new `EngineActionsTests` suite drives a real loopback session through the commands the UI issues on a selection: bulk pause/resume/toggle/re-announce and multi-removal (with the persisted caps dropped and the selection cleared), per-torrent speed caps including the reapply-after-launch and the rollback of a refused cap, tracker replacement on both the selected and the unselected torrent, `magnetURI` and the clipboard copy, external magnet/.torrent intake (queued while the session restarts, then drained), the DHT popover actions, the storage move (same folder, a file destination, an uncreatable folder, an unknown id) and the Watch Folder import dispositions. It also pins the contract that matters most at the edges: with the engine down every command answers through its callback or a toast instead of leaving a sheet waiting. Coverage: 43% → 81% of regions, 57% → 94% of lines.
- **Poll loop under test**: `TorrentEngine+Polling.swift` went from 70% to 87% of regions. The new `EnginePollingTests` suite drives the proxy health probe against a real loopback listener instead of a mock — host normalization (empty, blank, bracketed IPv6), a closed port, a name that does not resolve, and the local-bind guard that refuses an address the machine does not own and a family mismatch (`::1` on an IPv4 socket) instead of silently degrading. It also covers the `apply(_:)` decisions that only a hand-built snapshot can reach: the asynchronous completion of a storage move (and a trailing slash not counting as one), two entries sharing an id in one payload, a selected row disappearing from the library, the proxy error precedence (a SOCKS5 protocol/auth failure is never overwritten by the probe, a probe-only error is published when the bridge reports nothing, a stale error is cleared), the automatic seed-ratio pause with its rollback when the engine refuses, and the detail guards for a stale session generation or request id.
- **Startup failure and session lifecycle under test**: `TorrentEngine.swift` went from 69% to 82% of regions. A session that cannot start is now covered for real — the engine is built against a download path that is a regular file, so libtorrent creation fails the way it does on a full or unwritable disk, and the retry button path (`startSession` → `finishStartup`) is asserted to publish a message that tells the user what to do instead of leaving a blank window; a second attempt is allowed and the engine still refuses commands instead of trapping. The PEX restart was also exercised with a torrent selected, so the inspector keeps the same row after the session is recreated, plus the guards around a retry on a healthy engine and a restart request that arrives during shutdown.
- **Coverage floor raised to 70%**: the total region coverage gate in `Scripts/run-tests.sh` was still at 63% while the suite had reached 71.3%. The floor is now a ratchet — set just under the measured value so a refactor cannot quietly give back what the suite has already won — and the comment next to it says so; `VERTEX_MIN_COVERAGE` still overrides it for a local run.
- 185 tests (was 147) and 442 localized keys (unchanged).

### Italiano
- **Storage della password proxy sotto test**: i due file che gestiscono la password SOCKS5 erano i meno coperti del progetto. `Keychain` (27% delle regioni) ora viene pilotato tramite un `Keychain.Backend` iniettato, una seam di quattro chiamate sul framework Security che esiste solo in `DEBUG`: la logica di lettura/update/add/delete, la distinzione tra `errSecItemNotFound` e un errore reale e il percorso disabilitato sono esercitati senza che il runner crei o legga mai un item nel Portachiavi di login. `ProxyPasswordStore` ha guadagnato i percorsi di errore che mancavano: file oltre il limite di 64 KiB, percorso che non è un file regolare, cartella assente, file illeggibile, scrittura che non riesce a creare la cartella, ed entrambe le direzioni di migrazione contro un Portachiavi finto, inclusa la regola per cui una migrazione fallita non cancella mai la sorgente. Coverage: `Keychain` 27% → 91%, `ProxyPasswordStore` 76% → 84%. Le uniche righe scoperte restano le quattro chiamate `SecItem*` stesse.
- **Azioni del motore sotto test**: `TorrentEngine+Actions.swift` era il file core meno coperto (43%). Una nuova suite `EngineActionsTests` guida una sessione loopback reale attraverso i comandi che la UI emette su una selezione: pausa/ripresa/interruttore/ri-annuncio in blocco e rimozione multipla (con i limiti persistiti eliminati e la selezione svuotata), limiti di velocità per torrent inclusi riapplicazione dopo l'avvio e rollback di un limite rifiutato, sostituzione dei tracker sia sul torrent selezionato sia su uno non selezionato, `magnetURI` e copia negli appunti, ingresso di magnet/.torrent esterni (in coda durante il riavvio della sessione e poi importati), azioni del popover DHT, spostamento dello storage (stessa cartella, un file come destinazione, una cartella non creabile, un id sconosciuto) e le disposizioni dell'import da Watch Folder. Fissa anche il contratto che conta di più ai bordi: a motore spento ogni comando risponde tramite callback o toast invece di lasciare una sheet in attesa. Coverage: 43% → 81% delle regioni, 57% → 94% delle righe.
- **Ciclo di poll sotto test**: `TorrentEngine+Polling.swift` passa dal 70% all'87% delle regioni. La nuova suite `EnginePollingTests` guida la sonda di salute del proxy contro un listener loopback reale invece di un mock — normalizzazione dell'host (vuoto, spazi, IPv6 tra parentesi), porta chiusa, nome che non risolve, e la guardia del binding locale che rifiuta un indirizzo che la macchina non possiede e una discordanza di famiglia (`::1` su un socket IPv4) invece di degradare in silenzio. Copre anche le decisioni di `apply(_:)` raggiungibili solo con uno snapshot costruito a mano: il completamento asincrono di uno spostamento di storage (e una barra finale che non vale come spostamento), due voci con lo stesso id in un solo payload, una riga selezionata che sparisce dalla libreria, la precedenza dell'errore proxy (un errore di protocollo/autenticazione SOCKS5 non viene mai sovrascritto dalla sonda, un errore della sola sonda viene pubblicato quando il bridge non riporta nulla, un errore vecchio viene azzerato), la pausa automatica per limite di rapporto con il suo rollback quando il motore rifiuta, e le guardie del dettaglio per una generazione di sessione o una richiesta ormai superate.
- **Avvio fallito e ciclo di vita della sessione sotto test**: `TorrentEngine.swift` passa dal 69% all'82% delle regioni. Una sessione che non riesce a partire ora è coperta davvero: l'engine viene costruito con una cartella di download che è in realtà un file regolare, così la creazione libtorrent fallisce come su un disco pieno o non scrivibile, e il percorso del pulsante di retry (`startSession` → `finishStartup`) verifica che venga pubblicato un messaggio che dice all'utente cosa fare invece di lasciare una finestra vuota; un secondo tentativo è ammesso e l'engine continua a rifiutare i comandi invece di trappare. Il riavvio per PEX è stato esercitato anche con un torrent selezionato, così l'inspector mantiene la stessa riga dopo la ricreazione della sessione, insieme alle guardie su un retry a motore sano e su una richiesta di riavvio che arriva durante lo spegnimento.
- **Soglia di copertura alzata al 70%**: il gate sulla copertura totale a regioni in `Scripts/run-tests.sh` era ancora al 63% mentre la suite aveva raggiunto il 71,3%. La soglia ora è un cricchetto — fissata appena sotto il valore misurato, così un refactor non può restituire in silenzio quello che la suite ha già conquistato — e il commento accanto lo spiega; `VERTEX_MIN_COVERAGE` la sovrascrive ancora per un'esecuzione locale.
- 185 test (erano 147) e 442 chiavi localizzate (invariate).

## [1.21.1] — 2026-12-06

### English
- **OpenSSL 3.5.10**: the bundled engine library moves from 3.5.9 to 3.5.10 (1 December 2026 security patch release, same 3.5 LTS train supported until April 2030). Picks up the client-relevant TLS/X.509 fixes of the batch (TLS 1.3 key-share out-of-bounds read, X.509 CRL distribution point handling, `PEM_X509_INFO_read_bio_ex` use-after-free) among a Low-severity group. No other engine dependency changed.
- 147 tests and 442 localized keys (unchanged).

### Italiano
- **OpenSSL 3.5.10**: la libreria di motore inclusa passa da 3.5.9 a 3.5.10 (release di sicurezza dell'1 dicembre 2026, stesso treno 3.5 LTS supportato fino ad aprile 2030). Acquisisce le correzioni rilevanti per il client di quel gruppo (lettura out-of-bounds nei key-share TLS 1.3, gestione dei CRL distribution point X.509, use-after-free in `PEM_X509_INFO_read_bio_ex`) a bassa severità. Nessun'altra dipendenza del motore è cambiata.
- 147 test e 442 chiavi localizzate (invariati).

## [1.21.0] — 2026-12-06

### English
- **Self-derived peer fingerprint**: the `-VT<maj><min_base36><patch2>-` fingerprint was a hardcoded literal in the bridge that had to be updated by hand at every release. It is now derived from the same version string passed to the bridge (`vertex::peer_fingerprint_from_version`), so it can no longer drift from `CFBundleShortVersionString`; a new test pins the edge cases and cross-checks the derivation against `Resources/Info.plist`.
- **Explicit error codes**: every error generated by the bridge carries an explicit `VT_ERR_*` code alongside the message (`vt_last_error_code`, to be read before `vt_last_error`, which clears both; `vt_error_message` is the single source of the canonical texts). The snapshot exposes `proxy.error_code`, and the fail-closed guard is triggered through `vt_fail_close_proxy_ex` with the code attached. Swift maps coded failures through the canonical message and keeps substring classification only as a fallback for free-form libtorrent/POSIX texts, which keep `VT_ERR_NONE`.
- **Coherence gate**: `Scripts/check-localization.sh` now parses the `VT_ERR_*` enum, requires every code to have a canonical message in the `vt_error_message` switch (localizable or mapped in Swift) and verifies that every `set_last_error` call site stores exactly the canonical message for its code. The previous `last_error`-regex check had gone blind after the codes refactor; the new gate was validated against three deliberate mutations.
- 147 tests (was 144) and 442 localized keys.

### Italiano
- **Peer fingerprint autoderivato**: il fingerprint `-VT<maj><min_base36><patch2>-` era una stringa hardcoded nel bridge da aggiornare a mano a ogni release. Ora deriva dalla stessa stringa di versione passata al bridge (`vertex::peer_fingerprint_from_version`), quindi non può più disallinearsi da `CFBundleShortVersionString`; un nuovo test fissa i casi limite e verifica la derivazione incrociata con `Resources/Info.plist`.
- **Codici d'errore espliciti**: ogni errore generato dal bridge viaggia con un codice `VT_ERR_*` esplicito oltre al messaggio (`vt_last_error_code`, da leggere prima di `vt_last_error`, che azzera entrambi; `vt_error_message` è la fonte unica dei testi canonici). Lo snapshot espone `proxy.error_code` e il fail-closed passa da `vt_fail_close_proxy_ex` con il codice allegato. Swift mappa gli errori codificati attraverso il messaggio canonico e mantiene la classificazione per sottostringa solo come fallback per i testi in forma libera di libtorrent/POSIX, che restano con `VT_ERR_NONE`.
- **Gate di coerenza**: `Scripts/check-localization.sh` ora parsa l'enum `VT_ERR_*`, richiede che ogni codice abbia un messaggio canonico nello switch `vt_error_message` (localizzato o mappato in Swift) e verifica che ogni call-site di `set_last_error` memorizzi esattamente il messaggio canonico del proprio codice. Il vecchio check basato sulla regex di `last_error` era diventato cieco dopo il refactor dei codici; il nuovo gate è stato validato contro tre mutazioni deliberate.
- 147 test (erano 144) e 442 chiavi localizzate.

## [1.20.0] — 2026-12-02

### English
- **Configurable peer connection limit**: the ceiling on simultaneous connections was a constant (400) in the bridge. It is now a preference under **Settings → Performance** (1–2000, default 400), applied at runtime through the new `vt_set_connections_limit` and passed at startup through `vt_session_create_configured_v4` (v3 remains as a compatible wrapper).
- **Reachable connection ceiling**: the app raises its own `RLIMIT_NOFILE` at launch to `connections_limit + 128`, so a process that inherited a low soft limit (256) can still reach the configured ceiling instead of failing `accept()` with `EMFILE`. No-op when the inherited limit is already higher.
- 144 tests (was 141) and 442 localized keys.

### Italiano
- **Limite di connessioni configurabile**: il tetto di connessioni simultanee era una costante (400) nel bridge. Ora è una preferenza in **Impostazioni → Prestazioni** (1–2000, predefinito 400), applicata a runtime con la nuova `vt_set_connections_limit` e passata all'avvio da `vt_session_create_configured_v4` (la v3 resta come wrapper compatibile).
- **Tetto di connessioni raggiungibile**: l'app alza da sola `RLIMIT_NOFILE` all'avvio a `connections_limit + 128`, così un processo che ha ereditato un limite soft basso (256) può comunque raggiungere il tetto configurato invece di fallire `accept()` con `EMFILE`. Nessun effetto quando il limite ereditato è già più alto.
- 144 test (erano 141) e 442 chiavi localizzate.

## [1.19.1] — 2026-12-02

### English
- **Status bar turtle toggle**: the turtle no longer turns into a gauge when a global speed limit is configured, so reduced speed mode stays reachable in both layouts.
- `./build.sh test` now compiles with `-warnings-as-errors` like CI, so a warning that would fail a release is caught locally (`VERTEX_WARNINGS_AS_ERRORS=0` opts out).

### Italiano
- **Interruttore tartaruga nella barra di stato**: la tartaruga non diventa più un gauge quando è impostato un limite globale, così la modalità velocità ridotta resta raggiungibile in entrambi i layout.
- `./build.sh test` compila ora con `-warnings-as-errors` come la CI: un warning che bloccherebbe una release viene intercettato in locale (`VERTEX_WARNINGS_AS_ERRORS=0` lo disattiva).

## [1.19.0] — 2026-12-02

### English
- **Per-torrent speed limits**: `vt_set_torrent_limits` caps download and upload for one torrent or a whole selection, reachable from the row context menu and the inspector. The app persists the limits (libtorrent does not serialize them in the resume data), reapplies them after every session start, and drops them when a torrent is removed; a speedometer badge marks capped rows.
- **Statistics tab**: a fourth inspector tab shows per-torrent transfer figures plus session counters sampled from `session_stats_alert` (connected/TCP/uTP peers, payload, IP overhead, DHT nodes, disk queue and cache, uTP losses and timeouts, queued tracker announces), exposed through a new `stats` object in the snapshot.
- **DHT panel in the status bar**: clicking the DHT label opens a popover with live DHT counters (nodes, node cache, torrents, announced peers, messages and bytes in/out, invalid announces), a DHT on/off toggle, "announce now" and a re-bootstrap that restarts the node against the default bootstrap nodes (implemented by toggling `enable_dht`, since libtorrent 2.x has no `start_dht`).
- 141 tests (was 136) and 438 localized keys.

### Italiano
- **Limiti di velocità per torrent**: `vt_set_torrent_limits` limita download e upload di un singolo torrent o dell'intera selezione, raggiungibile dal menu contestuale della riga e dall'inspector. L'app persiste i limiti (libtorrent non li serializza nel resume data), li riapplica a ogni avvio della sessione e li elimina alla rimozione del torrent; un badge tachimetro segnala le righe limitate.
- **Scheda Statistiche**: una quarta scheda dell'inspector mostra i dati di trasferimento del torrent e i contatori di sessione campionati da `session_stats_alert` (peer connessi/TCP/uTP, payload, overhead IP, nodi DHT, coda e cache disco, perdite e timeout uTP, annunci ai tracker in coda), esposti tramite un nuovo oggetto `stats` nello snapshot.
- **Pannello DHT nella barra di stato**: il clic sull'etichetta DHT apre un popover con i contatori DHT live (nodi, cache nodi, torrent, peer annunciati, messaggi e byte in/out, annunci non validi), un interruttore DHT, "annuncia ora" e un re-bootstrap che riavvia il nodo sui nodi di bootstrap predefiniti (implementato commutando `enable_dht`, perché libtorrent 2.x non ha `start_dht`).
- 141 test (erano 136) e 438 chiavi localizzate.

## [1.18.1] — 2026-12-01

### English
- Fixed Inspector peer flag and source hover tooltips inside the polled `ScrollView` by replacing SwiftUI `.onHover` with AppKit `NSTrackingArea` tracking (`PeerTooltipTrackingOverlay`), non-publishing frame storage (`PeerTooltipFrameBox`), and `.zIndex(10)` overlay layering.
- Fixed `ProxyPasswordStore.migratePassword` so migrating proxy password storage while cache is still cold preserves an in-memory `userProxyPasswordOverride`.
- Fixed queue pause ordering in `TorrentEngine` (`pause(_:)` / `pauseAll()`) to enqueue `"dequeue"` before `"pause"`, with `ControlAction::dequeue` explicitly invoking `handle.pause()`.
- Hardened `WatchFolderMonitor` directory opening with `O_EVTONLY | O_DIRECTORY | O_NOFOLLOW` and `deinit` cleanup, and added `MenuBarController.consumePendingCommand()` handshake when reopening a closed main window.
- Added bridge regression coverage for empty proxy host rejection in `vt_session_create_configured_v3` and aligned `README.md`, `README.it.md`, `docs/threat-model.md`, and code comments across the repository (`136` tests, `388` localized keys).

### Italiano
- Risolti i tooltip al passaggio del mouse per flag e sorgenti dei peer nell'Inspector (`ScrollView` soggetta a polling) sostituendo `.onHover` SwiftUI con tracking AppKit `NSTrackingArea` (`PeerTooltipTrackingOverlay`), frame box non-publishing (`PeerTooltipFrameBox`) e `.zIndex(10)`.
- Corretto `ProxyPasswordStore.migratePassword` affinché la migrazione del backend password preservi un eventuale `userProxyPasswordOverride` in memoria anche a cache fredda.
- Corretto l'ordinamento di pausa coda in `TorrentEngine` (`pause(_:)` / `pauseAll()`) inviando `"dequeue"` prima di `"pause"`, con `ControlAction::dequeue` che invoca esplicitamente `handle.pause()`.
- Rafforzato `WatchFolderMonitor` con apertura atomica `O_EVTONLY | O_DIRECTORY | O_NOFOLLOW` e cleanup in `deinit`, e aggiunto handshake `MenuBarController.consumePendingCommand()` alla riapertura della finestra principale chiusa.
- Aggiunto test di regressione C/Swift per il rifiuto di host proxy vuoto in `vt_session_create_configured_v3` e allineati `README.md`, `README.it.md`, `docs/threat-model.md` e commenti nel codice (`136` test, `388` chiavi localizzate).

## [1.18.0] — 2026-11-29

### English
- **Watch folder**: automatic `.torrent` import via `DispatchSourceFileSystemObject` (`WatchFolderMonitor`) with `lstat` symlink hardening and Trash move on import or duplicate.
- **Menu Bar controller & Reduced speed mode (*Turtle*)**: native AppKit `NSStatusItem` and `NSMenu` frozen while open via `NSMenuDelegate` to prevent hover flicker during polling, with live speed, *Pause All* / *Resume All*, and one-click *Reduced Speed Mode* (`1000 KB/s` down / `150 KB/s` up defaults, also accessible from `StatusBarView` and Settings).
- **Inspector peer badge tooltips**: poll-proof hover tooltips (`PeerTooltipBubble`) explaining peer flags and sources.
- **Verification**: 136 tests, 388 localized keys (`en` / `it`).

### Italiano
- **Cartella monitorata (Watch folder)**: importazione automatica dei file `.torrent` tramite `DispatchSourceFileSystemObject` (`WatchFolderMonitor`), hardening anti-symlink con `lstat` e spostamento nel Cestino dopo importazione o duplicato.
- **Controller nella barra dei menu e Modalità velocità ridotta (*Tartaruga*)**: `NSStatusItem` e `NSMenu` AppKit nativi congelati all'apertura tramite `NSMenuDelegate` per evitare sfarfallii dell'hover durante il polling, con velocità in tempo reale, *Pausa tutti* / *Riprendi tutti* e switch rapido *Modalità velocità ridotta* (predefiniti `1000 KB/s` down / `150 KB/s` up, disponibile anche in `StatusBarView` e Impostazioni).
- **Tooltip badge dei peer nell'Inspector**: tooltip al passaggio del mouse immuni al polling (`PeerTooltipBubble`) per descrivere flag e sorgenti dei peer.
- **Verifica**: 136 test, 388 chiavi localizzate (`it` / `en`).

## [1.17.17] — 2026-11-29

### English
- **Exempt TCP/IP protocol overhead from speed limits (`rate_limit_ip_overhead = false`)**: `apply_link_settings` now sets `lt::settings_pack::rate_limit_ip_overhead = false` (exposed via `vt_rate_limit_ip_overhead_enabled`), preventing tight upload caps from draining on TCP `ACK` overhead and throttling high-speed downloads.
- **Optional DHT over SOCKS5 `UDP ASSOCIATE` (`PrefKey.proxyAllowDHT`)**: added **Allow DHT with SOCKS5 proxy** in **Settings > SOCKS5 Proxy** (`vt_session_create_configured_v3`, `vt_set_proxy_allow_dht`, `vt_dht_enabled`), guarded by an explicit confirmation alert and persistent inline warning explaining initial bootstrap system-DNS resolution and `UDP ASSOCIATE` relay requirements (incompatible with TCP-only proxies such as Tor, which safely drop UDP with `EACCES` without clearnet fallback), while keeping DHT strictly disabled during fail-closed proxy lockdown and keeping UPnP/NAT-PMP always off under SOCKS5.
- **Immediate tracker and DHT reannounce on network switches**: switching `bindAddress`, toggling or updating the SOCKS5 proxy, recovering a bound interface, or enabling DHT under SOCKS5 now triggers `force_reannounce(0, ignore_min_interval | high_priority)` and `force_dht_announce()` on active unpaused torrents right after dropping stale peer sockets (`reannounce_active_torrents`), restoring swarms within seconds while leaving paused torrents and fail-closed states untouched. 132 tests, 357 localized keys.

### Italiano
- **Esenzione dell'overhead TCP/IP dai limiti di banda (`rate_limit_ip_overhead = false`)**: `apply_link_settings` imposta ora `lt::settings_pack::rate_limit_ip_overhead = false` (esposto tramite `vt_rate_limit_ip_overhead_enabled`), evitando che limiti stretti in upload vengano erosi dai pacchetti `ACK` TCP fino a strozzare i download ad alta velocità.
- **DHT opzionale su SOCKS5 via `UDP ASSOCIATE` (`PrefKey.proxyAllowDHT`)**: aggiunta l'opzione **Consenti DHT con proxy SOCKS5** in **Impostazioni > Proxy SOCKS5** (`vt_session_create_configured_v3`, `vt_set_proxy_allow_dht`, `vt_dht_enabled`), protetta da un avviso di conferma esplicito e da un banner persistente sul rischio DNS di bootstrap tramite resolver di sistema e sul requisito di relay `UDP ASSOCIATE` (incompatibile con proxy solo TCP come Tor, che scartano in sicurezza i pacchetti UDP con `EACCES` senza fallback in chiaro), mantenendo comunque il DHT forzatamente spento in fail-closed e UPnP/NAT-PMP sempre disattivati sotto proxy.
- **Reannounce immediato ai tracker e al DHT sui cambi di rete**: cambiare `bindAddress`, attivare o aggiornare il proxy SOCKS5, recuperare un'interfaccia associata o attivare il DHT sotto SOCKS5 invoca ora `force_reannounce(0, ignore_min_interval | high_priority)` e `force_dht_announce()` sui soli torrent attivi non in pausa subito dopo la chiusura dei socket obsoleti (`reannounce_active_torrents`), ristabilendo i peer in pochi secondi senza toccare i torrent in pausa o gli stati di blocco. 132 test, 357 chiavi localizzate.

## [1.17.16] — 2026-11-28

### English
- **WireGuard and VPN transport optimization (`prefer_tcp` + uTP toggle)**: `libtorrent` now defaults to `mixed_mode_algorithm = prefer_tcp` with an expanded listen backlog (`listen_queue_size = 32`), preventing latency-sensitive uTP peers over VPN/WireGuard tunnels from throttling fast TCP transfers. Added a hot-swappable **uTP Protocol** toggle in **Settings > Network** (`PrefKey.utpEnabled`, backed by `vt_session_create_configured_v2` and `vt_set_utp_enabled`) to run pure TCP peer transport without restarting the session or dropping active TCP peers, eliminating `DF=1` UDP Path MTU blackholes on tunnels. 131 tests, 350 localized keys.

### Italiano
- **Ottimizzazione trasporto su WireGuard e VPN (`prefer_tcp` + interruttore uTP)**: `libtorrent` usa ora `mixed_mode_algorithm = prefer_tcp` e una coda di ascolto ampliata (`listen_queue_size = 32`), evitando che i peer uTP rallentati dalla latenza di un tunnel VPN/WireGuard strozzino le connessioni TCP veloci. Aggiunto in **Impostazioni > Rete** l'interruttore a caldo **Protocollo uTP** (`PrefKey.utpEnabled`, supportato da `vt_session_create_configured_v2` e `vt_set_utp_enabled`) per forzare il trasporto peer su TCP puro senza riavviare la sessione né disconnettere i peer TCP attivi, azzerando gli scarti UDP `DF=1` su tunnel con MTU ridotto. 131 test, 350 chiavi localizzate.

## [1.17.15] — 2026-11-27

### English
- **Priority fail-closed proxy and consistent diagnostics state**: `applySettings()` now executes SOCKS5 enforcement (`vt_fail_close_proxy` / `vt_apply_proxy_settings`) first inside the session actor and selectively records each subsystem that succeeded, ensuring an unwritable or unmounted download directory can never block fail-closed proxy enforcement or interface binding. `SessionStats.isProxyActive` now reflects `proxy.enabled` directly so the coral `SOCKS5` status-bar badge and informational (`info`) UPnP/DHT diagnostics remain visible even when `vt_fail_close_proxy` clears stale endpoint metadata, without rendering empty `":0"` endpoints.
- **UI concurrency, modal guards and selection polish**: the Inspector reconciles pending tracker additions/removals selectively against refreshed `TorrentDetail` payloads instead of clearing optimistic locks on unrelated polls, cancels stale detail fetches before tracker updates, and exposes completion callbacks; delete-confirmation alerts are included in modal shortcut guards (`hasModalOverlay`); changing filter or search prunes `selectedIDs` and `anchorID` to visible rows so bulk actions never target hidden torrents; pressing `⌘I` on a multi-selection opens the Inspector on the visible anchor instead of clearing selection; `SettingsSheet` versions debounced proxy-password edits (`ProxyPasswordSaveTracker`) so keystrokes typed while a save is in flight are never lost on close; `AddTorrentSheet` only dismisses `.add` modals; and dragging the Inspector divider updates local state live and writes `@AppStorage` once on gesture end.
- **Core, parser and network hardening**: `Preferences.warmProxyPasswordCache` treats empty cached values as absent when migrating legacy passwords and separates `hasUserProxyPasswordOverride` from `isProxyPasswordCacheLoaded` so transient Keychain failures keep retrying without overwriting user edits; `validateAllPreferences()` clamps `maxActiveTorrents > 1000` to `1000`; `finishPoll` clears `isPollInFlight` only for the active `sessionGeneration`; duplicate peer endpoints (such as multiple `"i2p"` peers) receive deterministic disambiguated IDs; `GeoIPTable.readVarint` rejects 10-byte overflow bits (`>= 2^63`); `TorrentInput.isValidTrackerURL` matches the C++ bridge's strict ASCII, `userinfo@` and IPv6 port rules; `PortReachabilityTester` streams responses via `bytes(for:)` with an immediate 64 KB ceiling and a 30 s overall poll deadline; failed drop coercions report via `onRejected`; `OpenPanelFactory` expands leading `~` paths cleanly; `copyMagnet` surfaces errors via toast; `InspectorResize.clamped` guards against `NaN`/`Infinity`; and bundle code-signature checks pre-warm off the main actor. 129 tests (68.6% region / 80.6% line coverage).

### Italiano
- **Priorità assoluta al fail-closed del proxy e stato diagnostico coerente**: `applySettings()` esegue ora per primo il blocco SOCKS5 (`vt_fail_close_proxy` / `vt_apply_proxy_settings`) nell'actor della sessione e aggiorna selettivamente i sottosistemi riusciti, garantendo che una cartella download non scrivibile o su volume smontato non impedisca mai l'entrata in fail-close o il cambio del proxy/interfaccia. `SessionStats.isProxyActive` riflette direttamente `proxy.enabled`, mantenendo visibili il badge rosso `SOCKS5` nella barra di stato e lo stato informativo (`info`) di UPnP/DHT in Diagnostica rete anche quando `vt_fail_close_proxy` azzera l'endpoint precedente, senza mai mostrare stringhe `":0"`.
- **Concorrenza UI, guardie modali e selezione**: l'Inspector riconcilia selettivamente aggiunte e rimozioni dei tracker rispetto al `TorrentDetail` aggiornato senza sbloccare prematuramente la lista su poll non correlati, cancella letture dettaglio obsolete prima della modifica e notifica il completamento; l'alert di conferma eliminazione è incluso nelle guardie modali delle scorciatoie (`hasModalOverlay`); il cambio di filtro o ricerca pota `selectedIDs` e `anchorID` alle sole righe visibili evitando azioni bulk su torrent nascosti; `⌘I` su una selezione multipla apre i dettagli sull'`anchor` visibile anziché deselezionare; `SettingsSheet` versiona il salvataggio debounced della password proxy (`ProxyPasswordSaveTracker`) evitando la perdita di caratteri digitati con salvataggio in volo; `AddTorrentSheet` chiude `activeModal` solo nello stato `.add`; e il ridimensionamento dell'Inspector aggiorna `@AppStorage` solo a fine trascinamento.
- **Indurimenti Core, parser e rete**: `Preferences.warmProxyPasswordCache` tratta la stringa vuota come assente nella migrazione legacy e separa `hasUserProxyPasswordOverride` da `isProxyPasswordCacheLoaded` preservando i tentativi di recupero dal Portachiavi senza sovrascrivere input utente; `validateAllPreferences()` clampa `maxActiveTorrents > 1000` a `1000`; `finishPoll` azzera `isPollInFlight` solo per la `sessionGeneration` corrente; gli endpoint peer duplicati (es. più peer `"i2p"`) ricevono `id` disambiguati deterministici; `GeoIPTable.readVarint` rifiuta gli overflow a 10 byte (`>= 2^63`); `TorrentInput.isValidTrackerURL` replica le regole rigorose del bridge C++ su ASCII di controllo, `userinfo@` e porte IPv6; `PortReachabilityTester` legge lo stream con tetto immediato a 64 KB (`bytes(for:)`) e deadline complessiva di 30 s; i drop non coercibili notificano `onRejected`; `OpenPanelFactory` espande `~` nei percorsi iniziali; `copyMagnet` segnala gli errori con toast; `InspectorResize.clamped` filtra `NaN`/`Infinity`; e la verifica firma del bundle viene pre-riscaldata in background. 129 test (copertura 68,6% regioni / 80,6% righe).

## [1.17.14] — 2026-11-26

### English
- **Fail-closed SOCKS5 proxy, interface binding and credential safety**: `applySettings()` now validates each preference independently so an invalid port or speed limit falls back cleanly without blocking `bindAddress` or proxy updates, surfacing inline field/section indicators in Settings. Enabling SOCKS5 with an empty host or out-of-range port (`1–65535`) explicitly engages `vt_fail_close_proxy` (clearing stale endpoint metadata, pausing the session under `anonymous_mode`, disabling DHT/UPnP/NAT-PMP, and ignoring late `socks5_alert`s from previous endpoints), while startup validation preserves misconfigured proxy host/port values when the proxy is enabled instead of falling back to `127.0.0.1:1080`. Unspecified (`0.0.0.0`, `::`) and link-local (`fe80::`) bind addresses are rejected, bound-interface guards pause before `apply_settings`, the TCP health probe never clears SOCKS5 authentication/protocol/configuration errors, and `ProxyPasswordStore` safely warms cold caches on `ioQueue` during storage migration and deletes Keychain items when cleared.
- **Engine and C++ bridge reliability**: `file_error_alert` (per-torrent `disk_errors` fallback and `upload_mode` recovery on resume/force-start) and `torrent_delete_failed_alert` are now surfaced alongside a bounded multi-alert queue (`alert_errors`) so concurrent errors are never dropped; UPnP/NAT-PMP `portmap_error_alert` no longer overwrites an active mapping established by the other transport; `vt_session_create_configured_ex` applies `max_active` in the initial `settings_pack` before loading `.resume` files; pure seeders report their true payload share ratio without dividing by protocol overhead; excluding all files (`Skip`) on an incomplete torrent keeps `finished = false` (`progress = 0`, `eta = -1`) without false completion notifications; hybrid v1+v2 torrents removed and re-added in the same session persist `.resume` cleanly; resume directories enforce `0700` with `O_NOFOLLOW`; `invalidated_status_ids` prevents stale `state_update_alert` cache races; `applyGeneration` serializes settings completion; tracker URLs are validated per RFC 3986; and GeoIP strips IPv6 `%zone` suffixes and filters `"ZZ"`.
- **UI, Inspector, list navigation and diagnostics**: the Inspector resets per-torrent state on selection change, shows a loading placeholder while detail is fetched, locks optimistic tracker edits until confirmed, and ranks multi-endpoint tracker statuses with `last_error` and tier labels; torrent rows select immediately on single click without double-click delay and handle keyboard navigation cleanly; menu/shortcut actions guard against open modals and PEX restarts; Network Diagnostics marks DHT as informational (`info`) rather than a warning when intentionally disabled by SOCKS5; `PortReachabilityTester.cancel()` aborts in-flight probes cleanly; main-window eligibility (`canBecomeMain`) and `Fmt.bytes` / `Fmt.percent` / `NaN` / speed-sort edge cases are fixed.
- **Hermetic launch/test isolation, notarization and CI tooling**: `VERTEX_DATA_DIR`, `VERTEX_DOWNLOADS_DIR` and `VERTEX_DEFAULTS_SUITE` isolate `Preferences`, SwiftUI `@AppStorage`, `check-launch.sh` and `run-tests.sh` from user folders and `UserDefaults.standard`; `make-dmg.sh` signs the `.dmg` container with Developer ID + `--timestamp` before generating `.sha256`; and build/CI scripts (`check-deps.sh` exact CVSS v3.0/v3.1 vector scoring and OpenSSL version query, `macho.sh`, `build-deps.sh`, `.gitignore` signing patterns) are hardened. 125 tests (67.3% region / 79.7% line coverage, ASan + TSan + fuzzers green).

### Italiano
- **Proxy SOCKS5 fail-closed, associazione interfaccia e sicurezza credenziali**: `applySettings()` valida ora ogni preferenza in modo indipendente così una porta o un limite non validi ripiegano sul valore precedente senza bloccare gli aggiornamenti di `bindAddress` o del proxy, mostrando indicatori inline nei campi e nelle sezioni di Impostazioni. Attivare SOCKS5 con host vuoto o porta fuori intervallo (`1–65535`) attiva esplicitamente `vt_fail_close_proxy` (azzerando i metadati del vecchio endpoint, mettendo in pausa la sessione con `anonymous_mode`, disattivando DHT/UPnP/NAT-PMP e ignorando `socks5_alert` residui), mentre la validazione all'avvio preserva host/porta non validi con proxy attivo invece di ripiegare su `127.0.0.1:1080`. Gli indirizzi di bind non specificati (`0.0.0.0`, `::`) e link-local (`fe80::`) vengono rifiutati, la guardia sull'interfaccia associata mette in pausa la sessione prima di `apply_settings`, la sonda TCP non azzera mai errori SOCKS5 di autenticazione/protocollo/configurazione e `ProxyPasswordStore` carica in sicurezza la cache fredda su `ioQueue` durante la migrazione ed elimina la voce dal Portachiavi quando viene svuotata.
- **Affidabilità del motore e del bridge C++**: `file_error_alert` (fallback `disk_errors` per torrent e uscita da `upload_mode` su ripresa/avvio forzato) e `torrent_delete_failed_alert` vengono ora esposti insieme a una coda multi-errore limitata (`alert_errors`) che evita la perdita di toast ravvicinati; `portmap_error_alert` non sovrascrive più una mappatura attiva stabilita dall'altro trasporto UPnP/NAT-PMP; `vt_session_create_configured_ex` applica `max_active` nel `settings_pack` iniziale prima del caricamento dei `.resume`; i seeder puri riportano il rapporto di condivisione reale senza dividere per l'overhead di protocollo; escludere tutti i file (`Skip`) su un torrent incompleto mantiene `finished = false` (`progress = 0`, `eta = -1`) senza notifiche di completamento spurie; i torrent ibridi v1+v2 rimossi e riaggiunti nella stessa sessione salvano regolarmente il `.resume`; la cartella resume impone permessi `0700` con `O_NOFOLLOW`; `invalidated_status_ids` elimina le race sulla cache dello snapshot; `applyGeneration` ordina i completamenti delle impostazioni; gli URL tracker vengono validati secondo RFC 3986; e GeoIP rimuove il suffisso `%zone` IPv6 e filtra `"ZZ"`.
- **Interfaccia, Inspector, navigazione elenco e diagnostica**: l'Inspector reimposta lo stato al cambio di torrent, mostra uno stato di caricamento in attesa del dettaglio, protegge le modifiche ottimistiche ai tracker fino a conferma e ordina gli endpoint multipli dei tracker esponendo `last_error` e tier; le righe selezionano subito al clic singolo senza ritardo da doppio clic e gestiscono in modo pulito la navigazione da tastiera; scorciatoie e comandi verificano modali aperte e riavvii PEX; Diagnostica rete riporta la DHT come informativa (`info`) anziché come avviso quando è disattivata intenzionalmente da SOCKS5; `PortReachabilityTester.cancel()` annulla le sonde in volo; corretti `canBecomeMain` e i casi limite di `Fmt.bytes`, `Fmt.percent`, `NaN` e ordinamento per velocità.
- **Isolamento ermetico di avvio/test, notarizzazione e strumenti CI**: `VERTEX_DATA_DIR`, `VERTEX_DOWNLOADS_DIR` e `VERTEX_DEFAULTS_SUITE` isolano `Preferences`, `@AppStorage`, `check-launch.sh` e `run-tests.sh` dalle cartelle utente e da `UserDefaults.standard`; `make-dmg.sh` firma il contenitore `.dmg` con Developer ID + `--timestamp` prima di generare lo `.sha256`; irrigiditi gli script di build e CI (`check-deps.sh` con calcolo esatto CVSS v3.0/v3.1 e query versione OpenSSL, `macho.sh`, `build-deps.sh`, pattern chiavi in `.gitignore`). 125 test (copertura 67,3% regioni / 79,7% righe, ASan + TSan + fuzzer verdi).

## [1.17.13] — 2026-11-25

### English
- **Engine upgrade to libtorrent 2.1.3**: updated the pinned BitTorrent engine with critical memory-safety and stability fixes, resolving use-after-free conditions in `pread_disk_io` and UPnP HTTP parsing, out-of-bounds writes in alert/handle management, web seed SSRF bypasses over IPv6, HTTP redirect vulnerabilities, IPv6 DHT flooding, and disk cache hash reuse during `force_recheck`.
- **Packaging and licenses**: updated CycloneDX SBOM, third-party notices and bundled license metadata for libtorrent-rasterbar 2.1.3.

### Italiano
- **Aggiornamento motore a libtorrent 2.1.3**: aggiornato il motore BitTorrent incorporato con importanti correzioni di sicurezza della memoria e stabilità, risolvendo condizioni di use-after-free in `pread_disk_io` e nel parsing HTTP UPnP, scritture fuori limite nella gestione di alert e handle, bypass SSRF per i web seed su IPv6, vulnerabilità nei redirect HTTP, flooding DHT su IPv6 e riuso di hash obsoleti della cache durante `force_recheck`.
- **Packaging e licenze**: aggiornati CycloneDX SBOM, note sulle terze parti e metadati delle licenze incluse per libtorrent-rasterbar 2.1.3.

## [1.17.12] — 2026-11-25

### English
- **Compact modal proportions**: restored the centered `700×700` cap on **Settings** and `620×650` cap on **Network Diagnostics** so neither overlay stretches across the full window on wide screens while still shrinking cleanly on the minimum `900×640` window.
- **Settings sidebar polish**: simplified the 7-item section rail by removing the redundant search field and extended the sidebar panel background seamlessly down to the footer.
- **Homebrew 7 Cask fix**: `update-homebrew-tap.sh` now targets `{{appdir}}/Vertex.app` in `postflight_steps` instead of `base: :appdir`, fixing `xattr: No such file: Vertex.app` during `brew install`.

### Italiano
- **Proporzioni compatte delle modali**: ripristinato il limite centrato `700×700` per **Impostazioni** e `620×650` per **Diagnostica rete**, così i pannelli non si allargano più a tutta finestra sugli schermi ampi pur ridimensionandosi correttamente sulla finestra minima `900×640`.
- **Rifinitura sidebar Impostazioni**: semplificata la colonna delle 7 sezioni rimuovendo il campo di ricerca ridondante ed esteso lo sfondo continuo della sidebar fino al footer.
- **Correzione Cask per Homebrew 7**: `update-homebrew-tap.sh` usa ora `{{appdir}}/Vertex.app` in `postflight_steps` invece di `base: :appdir`, risolvendo l'errore `xattr: No such file: Vertex.app` durante `brew install`.

## [1.17.11] — 2026-11-25

### English
- **SOCKS5 + interface binding hardening**: enabling SOCKS5 now also disables DHT (preventing clearnet system DNS lookups for bootstrap nodes) and restores it when the proxy is turned off. Changing `bindAddress` or proxy credentials drops open peer connections immediately, and combining `bindAddress` with SOCKS5 enforces an active fail-closed guard (pausing the session if the bound interface disappears and binding the TCP health probe to that address).
- **Settings and engine serialization**: rapid back-to-back settings edits no longer drop updates while an actor operation is in flight (`needsSettingsReapply`); external `magnet:`/`.torrent` URLs opened during startup or a PEX restart are queued and drained once ready; queued finished torrents are no longer marked as ratio-satisfied before getting an active slot; resuming a queued torrent respects `max_active`.
- **Bridge, filesystem and input safety**: `.resume` files are written with `open(O_NOFOLLOW | O_CLOEXEC, 0600)` + `fchmod` + `fsync` and read no-follow with a 10 MiB ceiling; hybrid v1+v2 torrents clean up stale `<v1>.resume` files; `vt_set_file_priority` validates metadata and file count bounds; `file_prio_alert` and `alerts_dropped_alert` persist resume state reliably across shutdown; `safeTorrentChildURL` confines Finder reveal paths inside `savePath`; GeoIP tables enforce a 16 MiB decompressed cap and overflow-checked range arithmetic; `PortReachabilityTester` uses an ephemeral `URLSession`, blocks requests when SOCKS5 is active, validates literal public IPs and brackets IPv6.
- **UI, scripts and CI**: `LSMultipleInstancesProhibited` prevents two app instances from sharing the resume directory; proxy password edits flush off the main thread without spurious Keychain writes; `AddTorrentSheet` guards against double submit; light-theme accent labels use `palette.*Text` contrast tokens; build, signing, notarization, SBOM and OSV scripts hardened across macOS/CI edge cases. 114 tests (coverage 65.7%, ASan + TSan green).

### Italiano
- **Hardening di SOCKS5 e associazione interfaccia**: l'attivazione del proxy SOCKS5 disattiva ora anche la DHT (evitando query DNS di sistema in chiaro verso i nodi di bootstrap) e la ripristina allo spegnimento del proxy. Cambiare `bindAddress` o credenziali proxy chiude subito le connessioni peer già aperte, e combinare `bindAddress` con SOCKS5 applica una guardia fail-closed attiva (pausa della sessione se l'interfaccia associata sparisce e bind della sonda TCP su quell'indirizzo).
- **Serializzazione impostazioni e ciclo di vita del motore**: modifiche ravvicinate alle impostazioni non vanno più perse mentre un'operazione dell'actor è in volo (`needsSettingsReapply`); gli URL esterni `magnet:`/`.torrent` ricevuti durante l'avvio o il riavvio PEX vengono accodati e processati appena la sessione è pronta; i torrent finiti ma in coda non vengono più marcati in anticipo per il limite rapporto; riprendere un torrent in coda rispetta `max_active`.
- **Sicurezza di bridge, filesystem e input**: i file `.resume` vengono scritti con `open(O_NOFOLLOW | O_CLOEXEC, 0600)` + `fchmod` + `fsync` e letti con `O_NOFOLLOW` entro 10 MiB; i torrent ibridi v1+v2 rimuovono eventuali `<v1>.resume` residui; `vt_set_file_priority` verifica metadati e indice file; `file_prio_alert` e `alerts_dropped_alert` salvano in modo affidabile lo stato anche in chiusura; `safeTorrentChildURL` confina i percorsi aperti nel Finder dentro `savePath`; le tabelle GeoIP impongono un tetto di 16 MiB decompressi e aritmetica senza overflow; `PortReachabilityTester` usa una `URLSession` effimera, blocca il test con proxy SOCKS5 attivo, valida l'IP pubblico letterale e racchiude IPv6 tra parentesi quadre.
- **Interfaccia, script e CI**: `LSMultipleInstancesProhibited` impedisce a due istanze dell'app di condividere la cartella di resume; il salvataggio della password proxy avviene fuori dal main thread senza scritture spurie nel Portachiavi; `AddTorrentSheet` previene il doppio invio; le etichette colorate sul tema chiaro usano i token ad alto contrasto `palette.*Text`; script di build, firma, notarizzazione, SBOM e OSV resi più robusti. 114 test (copertura 65,7%, ASan + TSan verdi).

## [1.17.10] — 2026-11-21

### English
- **Proxy password hardening**: the containing folder is forced to 0700 even on existing installs (1.17.8 only set it when creating the folder), and reads use `O_RDONLY | O_NOFOLLOW`, `fstat` and `fchmod` on the descriptor: a symlink is ignored and its target is neither read nor chmod'ed. The file is capped at 64 KiB.
- **Launch smoke test**: CI executes the signed bundle for five seconds after signing and fails if it exits early or logs dyld errors; a static check also rejects hardened runtime without a Team ID. This closes the gap that let 1.17.7 and 1.17.8 ship unlaunchable.

### Italiano
- **Hardening della password proxy**: la cartella viene forzata a 0700 anche sulle installazioni esistenti (la 1.17.8 la impostava solo alla creazione), e la lettura usa `O_RDONLY | O_NOFOLLOW`, `fstat` e `fchmod` sul descrittore: un symlink viene ignorato e il file puntato non viene né letto né chmodato. Il file è limitato a 64 KiB.
- **Smoke test di avvio**: la CI esegue il bundle firmato per cinque secondi dopo la firma e fallisce se esce subito o registra errori dyld; un controllo statico rifiuta anche hardened runtime senza Team ID. Chiude il buco che ha fatto uscire 1.17.7 e 1.17.8 non avviabili.

## [1.17.9] — 2026-11-21

### English
- **Launch fix**: releases signed with a self-signed identity are no longer built with the hardened runtime. That combination made macOS refuse the bundled libtorrent at launch ("different Team IDs"), so 1.17.7 and 1.17.8 did not start. Developer ID builds keep the hardened runtime and timestamp.

### Italiano
- **Correzione all'avvio**: le release firmate con un'identità self-signed non vengono più compilate con l'hardened runtime. Quella combinazione faceva rifiutare a macOS la libtorrent inclusa ("different Team IDs"), quindi 1.17.7 e 1.17.8 non si avviavano. Le build Developer ID mantengono hardened runtime e timestamp.

## [1.17.8] — 2026-11-21

### English
- **Proxy password file**: the file backend is now created with mode 0600 from the first byte (temporary file with `O_EXCL | O_NOFOLLOW`, `fsync`, atomic rename) inside a 0700 folder, and a file found with group/other access is tightened to 0600 on read. Previously it briefly had the default 0644.
- **Resume files**: a symlink named `*.resume` is no longer followed at startup; only regular files are loaded.
- **Docs**: the threat model now lists the Cask/release trust chain, the missing hardened runtime and the on-demand port test, and describes GeoIP as IPv4 + IPv6; HANDOFF figures refreshed.
- **Architecture records**: ADR 0002 documents why the snapshot reads the `state_update_alert` cache (with the cold-cache fallback and its benchmark) and ADR 0003 the adaptive polling cadence and its testable policy.

### Italiano
- **File della password proxy**: il backend su file nasce con permessi 0600 fin dal primo byte (file temporaneo con `O_EXCL | O_NOFOLLOW`, `fsync`, rinomina atomica) in una cartella 0700, e un file trovato con accesso a gruppo/altri viene ristretto a 0600 alla lettura. Prima aveva per un attimo i permessi 0644 predefiniti.
- **File di resume**: un symlink chiamato `*.resume` non viene più seguito all'avvio; si caricano solo file regolari.
- **Documentazione**: il modello di minaccia elenca ora la catena di fiducia Cask/release, l'assenza dell'hardened runtime e il test porta su richiesta, e descrive GeoIP come IPv4 + IPv6; aggiornati i numeri di HANDOFF.
- **Registri di architettura**: l'ADR 0002 documenta perché lo snapshot legge la cache di `state_update_alert` (con il ripiego a cache fredda e il benchmark) e l'ADR 0003 la cadenza adattiva del polling e la sua policy testabile.

## [1.17.7] — 2026-11-21

### English
- **List density**: Settings → Appearance now offers Comfortable (default) and Compact rows. Compact tightens list spacing, row padding and the progress ring (7/9/42 → 4/5/36 pt), persisted across launches.
- **First-run onboarding**: an empty library shows three compact steps (add, download folder, optional proxy) and a direct link to Settings.
- **Inspector badges**: the tracker tab now shows its count too, and files/peers/trackers share one `InspectorBadge` counter.
- **Animated segmented thumb**: segmented controls (appearance, density, inspector tabs) use a single shared thumb that slides between segments instead of repainting each segment.
- **RootView coverage**: the event guards, deletion prompt, drop policy and inspector width now live in `RootActions`/`InspectorResize` and are unit-tested; the demo sheet/toast/select hooks and the dynamic-type branch are exercised by the renderer. `RootView` line coverage 49.4% → 62.2%, total 65.5% (CI floor 63%).

### Italiano
- **Densità elenco**: Impostazioni → Aspetto offre righe Comode (predefinite) e Compatte. Compatta riduce spaziatura, padding e anello di progresso (7/9/42 → 4/5/36 pt), con la scelta persistita.
- **Onboarding al primo avvio**: la libreria vuota mostra tre passi compatti (aggiungi, cartella, proxy opzionale) e un collegamento diretto alle Impostazioni.
- **Badge dell'inspector**: anche il tab Tracker mostra il conteggio; file, peer e tracker usano un unico contatore `InspectorBadge`.
- **Thumb animato dei segmenti**: i controlli segmentati (aspetto, densità, tab inspector) usano un unico thumb condiviso che scivola tra i segmenti invece di ridipingere ogni segmento.
- **Copertura RootView**: le guardie degli eventi, il prompt di eliminazione, la policy del drop e la larghezza dell'inspector ora stanno in `RootActions`/`InspectorResize` e sono testate: gli hook demo (sheet, toast, select) e il ramo del tipo dinamico sono esercitati dal renderer. Copertura righe di `RootView` 49,4% → 62,2%, totale 65,5% (soglia CI 63%).

## [1.17.6] — 2026-11-21

### English
- **Settings search**: a field above the settings rail filters sections by their localized title, ignoring case and accents; an empty query shows everything and a no-match query says so instead of leaving a blank rail.
- **Diagnostics checklist**: the network diagnostics window starts with a four-row summary (listening, UPnP/NAT-PMP, SOCKS5, DHT) with ok/warning/error/info status, so the first question ("is anything wrong?") is answered before the detailed cards.
- **Bridge mutation fuzzing**: the suite now throws 300 mutated magnets and 60 mutated `.torrent` files at a real session, keeping the snapshot decodable; it runs under the address/thread sanitizers in CI.
- **UI coverage**: render states for the empty library, loading, unavailable engine and success/error toasts, plus the two settings-search states. Line coverage 62.2% → 64.0% locally.
- **Flakes found by the stress harness**: the two-torrent setup waits for full progress (the seeding state can lag behind the piece check), the reachability tester reports a partial result after two stable polls instead of waiting for all 15, and the queue test asserts "one running, one queued" instead of which torrent wins the slot. `waitForCompletion` now has a 90s ceiling.
- **50-run stability**: `Scripts/stress-tests.sh` builds once and runs the suite 50 times; the run found and fixed the flakes above before turning green.

### Italiano
- **Ricerca nelle impostazioni**: un campo sopra il rail filtra le sezioni per titolo localizzato, ignorando maiuscole e accenti; una ricerca vuota mostra tutto e una senza risultati lo dice invece di lasciare il rail vuoto.
- **Checklist diagnostica**: la finestra di diagnostica rete inizia con un riepilogo a quattro righe (ascolto, UPnP/NAT-PMP, SOCKS5, DHT) con stato ok/attenzione/errore/info, così la prima domanda ("c'è qualcosa che non va?") ha risposta prima delle schede dettagliate.
- **Fuzz mutazionale del bridge**: la suite invia 300 magnet e 60 file `.torrent` mutati a una sessione reale, verificando che lo snapshot resti decodificabile; gira sotto i sanitizer ASan/TSan in CI.
- **Copertura UI**: stati di rendering per libreria vuota, caricamento, motore non disponibile e toast successo/errore, più i due stati della ricerca impostazioni. Copertura righe 62,2% → 64,0% in locale.
- **Flake trovati dallo stress harness**: il setup dei due torrent aspetta il progresso completo (lo stato seeding può arrivare dopo il check dei pezzi), il tester di raggiungibilità riporta un risultato parziale dopo due poll stabili invece di aspettare tutti e 15, e il test della coda verifica "uno attivo, uno in coda" invece di quale torrent vince lo slot. `waitForCompletion` ha ora un tetto di 90 s.
- **Stabilità su 50 run**: `Scripts/stress-tests.sh` compila una volta ed esegue la suite 50 volte; il ciclo ha trovato e fatto correggere i flake prima di diventare verde.

## [1.17.5] — 2026-11-21

### English
- **Settings sheet split**: the 1052-line file is now a 73-line shell plus content (436), rows (432) and models (137) files, all under 800 lines; no behavior change, all sections still rendered by the suite.
- **Stability harness**: `Scripts/stress-tests.sh N` runs the whole suite repeatedly, keeping logs in `.build/stress`; 20 consecutive runs were green locally (100 tests each), on top of the TSan/ASan jobs in CI.
- **IPv6 country flags**: the bundled DB-IP Lite data now includes IPv6 (369,798 ranges, 479 KB). Endpoints are parsed with `inet_pton`; private/ULA, link-local, multicast and IPv4-mapped addresses are handled, and the inspector shows the flag for IPv6 peers too.
- **Repository hygiene**: `Models.swift` is split into `TorrentModels`, `SessionModels` and `ListModels`; a `.swift-format` baseline (4 spaces, 120 columns, multiline strings untouched) is enforced in CI with `--strict`; release notes older than 1.11.0 moved to `CHANGELOG-archive.md`; the stale Swift 6 report and the unused `captionSemiboldText` token are gone.
- **Tap automation without a PAT**: the Homebrew tap repository now has an hourly workflow that reads the latest Vertex release with its own token and updates `Casks/vertex.rb` (version + checksum). The optional step in the Vertex release job remains for immediate updates when `HOMEBREW_TAP_TOKEN` is configured.

### Italiano
- **SettingsSheet diviso**: il file da 1052 righe ora è uno shell da 73 più content (436), rows (432) e models (137), tutti sotto le 800 righe; nessun cambio di comportamento, tutte le sezioni restano renderizzate dalla suite.
- **Harness di stabilità**: `Scripts/stress-tests.sh N` esegue la suite ripetutamente, con log in `.build/stress`; 20 run consecutivi verdi in locale (100 test ciascuno), oltre ai job TSan/ASan della CI.
- **Bandiere IPv6**: i dati DB-IP Lite inclusi ora coprono anche IPv6 (369.798 range, 479 KB). Gli endpoint sono interpretati con `inet_pton`; indirizzi privati/ULA, link-local, multicast e IPv4-mapped sono gestiti, e l'inspector mostra la bandiera anche per i peer IPv6.
- **Igiene del repository**: `Models.swift` è diviso in `TorrentModels`, `SessionModels` e `ListModels`; una baseline `.swift-format` (4 spazi, 120 colonne, stringhe multiriga intatte) è imposta in CI con `--strict`; le note di release precedenti alla 1.11.0 sono in `CHANGELOG-archive.md`; rimossi il report obsoleto su Swift 6 e il token inutilizzato `captionSemiboldText`.
- **Tap automatico senza PAT**: il repository del tap Homebrew ha ora un workflow orario che legge l'ultima release di Vertex con il proprio token e aggiorna `Casks/vertex.rb` (versione + checksum). Lo step opzionale nel job di release di Vertex resta per l'aggiornamento immediato quando `HOMEBREW_TAP_TOKEN` è configurato.

## [1.17.4] — 2026-11-21

### English
- **Fuzzing beyond escaping**: the harness now also checks save-path normalization (trim, `~`, file→folder) and a deterministic Swift fuzzer feeds 10,000 mutated snapshot/detail payloads to the JSON decoders. 96 tests.
- **SBOM and dependency advisories**: `Scripts/generate-sbom.sh` emits a CycloneDX 1.5 SBOM from the same hashes `build-deps.sh` verifies; CI uploads it with every build and attaches it to releases. A weekly workflow queries OSV for the pinned versions and fails only on HIGH/CRITICAL findings (Boost 1.92.0 currently reports two low/medium OSS-Fuzz findings in modules Vertex does not use).
- **Stable signing**: the three signing secrets are configured, so CI builds and releases use the self-signed identity instead of ad-hoc. Gatekeeper still warns: removing that requires a Developer ID and notarization.

### Italiano
- **Fuzzing oltre l'escaping**: l'harness ora verifica anche la normalizzazione dei percorsi (trim, `~`, file→cartella) e un fuzzer Swift deterministico invia 10.000 payload mutati di snapshot/dettaglio ai decoder JSON. 96 test.
- **SBOM e avvisi sulle dipendenze**: `Scripts/generate-sbom.sh` produce un SBOM CycloneDX 1.5 dagli stessi hash verificati da `build-deps.sh`; la CI lo carica a ogni build e lo allega alle release. Un workflow settimanale interroga OSV per le versioni fissate e fallisce solo su HIGH/CRITICAL (Boost 1.92.0 ha due segnalazioni OSS-Fuzz low/medium in moduli che Vertex non usa).
- **Firma stabile**: i tre secret di firma sono configurati, quindi build e release CI usano l'identità self-signed invece della firma ad-hoc. Gatekeeper avvisa ancora: per toglierlo servono Developer ID e notarizzazione.

## [1.17.3] — 2026-11-21

### English
- **UI coverage**: the headless renderer now walks every settings section, the three inspector tabs with real trackers/peers, the row states (downloading, seeding, queued, error), the file-mode add sheet and an empty status bar. Line coverage rises from 56.1% to 62.2% locally, and the CI floor moves from 54.5% to 60.5%.

### Italiano
- **Copertura UI**: il renderer headless ora percorre tutte le sezioni delle impostazioni, i tre tab dell'inspector con tracker/peer reali, gli stati delle righe (download, seed, in coda, errore), la sheet di aggiunta in modalità file e una status bar vuota. La copertura righe sale dal 56,1% al 62,2% in locale e la soglia CI passa dal 54,5% al 60,5%.

## [1.17.2] — 2026-11-20

### English
- **Presentation logic leaves the views**: peer-flag labels, tracker input validation, file-priority labels and the diagnostics rules (UPnP disabled reason, external port to probe) now live in `Utilities/Presentation.swift` with unit tests. The inspector and the diagnostics window call the shared code instead of duplicating switches; the project's line coverage rises from 55.4% to 56.1% locally.
- **Fuzzing for the snapshot encoder**: `Fuzz/strings_fuzzer.cpp` drives `json_escape` and the RFC 3629 UTF-8 validator with the invariants the encoder relies on (no unescaped quote/backslash, no raw control bytes, output always valid UTF-8, plain ASCII unchanged). `Scripts/run-fuzz.sh` uses libFuzzer when the toolchain ships it and falls back to a seeded mutation driver under ASan/UBSan; CI runs it for 60 s on every non-tag build. Locally: 10.2 million mutations in 40 s with no violation.

### Italiano
- **La logica di presentazione esce dalle viste**: etichette dei flag peer, validazione del tracker, etichette delle priorità file e regole della diagnostica (motivo UPnP disattivato, porta esterna da testare) ora vivono in `Utilities/Presentation.swift` con test unitari. Inspector e diagnostica chiamano il codice condiviso invece di duplicare gli switch; la copertura righe sale dal 55,4% al 56,1% in locale.
- **Fuzzing per l'encoder dello snapshot**: `Fuzz/strings_fuzzer.cpp` esercita `json_escape` e il validatore UTF-8 RFC 3629 con gli invarianti su cui conta l'encoder (niente virgolette o backslash non escapati, niente byte di controllo grezzi, output sempre UTF-8 valido, ASCII semplice invariato). `Scripts/run-fuzz.sh` usa libFuzzer quando la toolchain lo include e altrimenti un driver mutazionale con ASan/UBSan; la CI lo esegue per 60 s su ogni build non di release. In locale: 10,2 milioni di mutazioni in 40 s senza violazioni.

## [1.17.1] — 2026-11-20

### English
#### Security & Reliability
- **Network leak test**: a loopback tracker stub and a SOCKS5 stub add a magnet whose only tracker is the direct stub, then assert that with the proxy enabled the tracker receives **zero** direct TCP connections while the proxy is contacted. The inverse run without a proxy requires the tracker to be reached, so the negative assertion cannot pass vacuously. This proves the fail-closed promise at the network level, not just at the bridge.
- **Sanitizers on every change**: the entire suite runs under ThreadSanitizer and AddressSanitizer in CI on every non-tag build (`Scripts/run-sanitizers.sh thread|address`). 91 tests pass under both; the pinned C++ dependencies stay uninstrumented on purpose, so the report covers the Swift code and the bridge we own.
- **DMG creation survives a busy runner**: `hdiutil create` intermittently returns "Resource busy" when another job is releasing a volume. The script retries three times with a short backoff instead of failing a green build.

#### Notes
- The snapshot benchmark keeps its p95 ceiling only outside sanitizers: instrumented builds measure the instrumentation (56 ms under ASan, 154 ms under TSan), not the poll.

### Italiano
#### Sicurezza e Affidabilità
- **Test di leak di rete**: un tracker su loopback e uno stub SOCKS5 aggiungono un magnet che ha come unico tracker lo stub diretto, poi verificano che con il proxy attivo il tracker riceva **zero** connessioni TCP dirette mentre il proxy viene contattato. L'esecuzione inversa senza proxy richiede che il tracker sia raggiunto, quindi l'asserzione negativa non può passare per caso. È la promessa fail-closed provata a livello di rete, non solo sul bridge.
- **Sanitizer su ogni modifica**: l'intera suite gira sotto ThreadSanitizer e AddressSanitizer in CI su ogni build non di release (`Scripts/run-sanitizers.sh thread|address`). 91 test passano con entrambi; le dipendenze C++ fissate restano volutamente non strumentate, così il report copre il codice Swift e il bridge nostro.
- **La DMG sopravvive a un runner occupato**: `hdiutil create` ogni tanto restituisce "Resource busy" mentre un altro job rilascia un volume. Lo script ritenta tre volte con un breve backoff invece di far fallire una build verde.

#### Note
- Il benchmark dello snapshot mantiene la soglia p95 solo fuori dai sanitizer: le build strumentate misurano la strumentazione (56 ms con ASan, 154 ms con TSan), non il poll.

## [1.17.0] — 2026-11-20

### English
#### Features
- **The session has one owner**: a new `SessionController` actor owns the libtorrent pointer. Creation, polling, detail reads and commands all run through it, off the main thread; the old serial queue, pointer box and poll counters are gone. A stale result from a previous session can no longer be applied to the new one.
- **Adaptive polling**: 800 ms while data is moving or a download is unfinished, 1.6 s for an idle library, 2.5 s when the app is in the background.
- **Snapshot built from state updates**: libtorrent now reports only the torrents that changed (`post_torrent_updates` + `state_update_alert`) instead of querying every handle on every poll. Measured on this machine with 300 idle torrents: p50 1.0 ms, p95 1.2 ms for the whole poll + JSON encode (debug bridge). A benchmark test keeps the O(N) regression out.

#### Security & Reliability
- **Stable signing without a Developer account**: CI can import a self-signed certificate from secrets (`Scripts/make-signing-cert.sh` / `import-signing-cert.sh`), giving the bundle a stable identity so macOS stops treating every update as a different app. It does not remove the Gatekeeper warning: that still requires a Developer ID and notarization.
- **Optional file storage for the SOCKS5 password**: a `0600` file in Application Support next to the Keychain, opt-in from Settings, written and migrated on a serial queue. The UI states that the file is not encrypted.
- **Bridge hardening**: every public entry point takes a mutex, so any caller (app, CLI, tests) can share one session safely; asynchronous errors are queued (up to 8) instead of overwriting each other; resume data is capped at 10 MiB, `fsync`ed before the atomic rename, and a corrupt/oversize file is quarantined as `.bad` instead of silently discarded.
- **Fail-closed proxy left as is**: a missing host still fails the session, and changing the proxy closes the peers opened before the change.

#### Build, CI & Docs
- **Warnings are errors in CI** and the coverage floor is now 54.5% (54.6% on the CI toolchain, 55.4% locally). CI compiles with `-warnings-as-errors` on the canonical Swift 6.1 toolchain.
- **89 tests** (was 80): malformed magnet/oversize input, invalid detail ids, the 300-torrent snapshot benchmark with cache-freshness checks, the adaptive polling policy and drag-and-drop validation.
- **Documentation**: `docs/adr/0001-session-actor.md` records the ownership decision and `docs/threat-model.md` lists assets, adversaries, mitigations and what stays out of scope.
- **Structure**: `TorrentEngine+Actions` was split into actions and settings, both under 800 lines; structured `os.Logger` categories log session lifecycle and failures with dynamic values marked private.

#### Known limits
- No notarization: without an Apple Developer account the first launch still needs "Open Anyway"; the Homebrew Cask removes the quarantine.
- Country flags cover IPv4 only; IPv6 peers show the generic badge (the lookup is offline in both cases).

### Italiano
#### Novità e Funzionalità
- **La sessione ha un solo proprietario**: un nuovo actor `SessionController` possiede il puntatore libtorrent. Creazione, polling, lettura dettagli e comandi passano tutti da lì, fuori dal main thread; la vecchia coda seriale, la scatola del puntatore e i contatori dei poll non esistono più. Un risultato della sessione precedente non può più essere applicato a quella nuova.
- **Polling adattivo**: 800 ms quando i dati si muovono o un download è incompleto, 1,6 s per una libreria inattiva, 2,5 s con l'app in background.
- **Snapshot costruito dagli aggiornamenti di stato**: libtorrent segnala solo i torrent cambiati (`post_torrent_updates` + `state_update_alert`) invece di interrogare ogni handle a ogni poll. Misurato su questa macchina con 300 torrent inattivi: p50 1,0 ms, p95 1,2 ms per poll + codifica JSON (bridge debug). Un test benchmark impedisce il ritorno al percorso O(N).

#### Sicurezza e Affidabilità
- **Firma stabile senza account Developer**: la CI può importare un certificato self-signed dai secret (`Scripts/make-signing-cert.sh` / `import-signing-cert.sh`), dando al bundle un'identità stabile così macOS non tratta ogni aggiornamento come un'app diversa. Non rimuove l'avviso di Gatekeeper: per quello servono Developer ID e notarizzazione.
- **Storage su file opzionale per la password SOCKS5**: file `0600` in Application Support accanto al Portachiavi, attivabile dalle Impostazioni, scritto e migrato su una coda seriale. L'interfaccia dichiara che il file non è cifrato.
- **Bridge più solido**: ogni entry point pubblico prende un mutex, quindi qualsiasi chiamante (app, CLI, test) può condividere una sessione in sicurezza; gli errori asincroni finiscono in coda (fino a 8) invece di sovrascriversi; il resume data è limitato a 10 MiB, `fsync`ato prima della rinomina atomica e un file corrotto o troppo grande viene messo in quarantena `.bad` invece di essere scartato in silenzio.
- **Proxy fail-closed invariato**: un host mancante fa fallire la sessione e cambiare proxy chiude i peer aperti prima della modifica.

#### Build, CI e Documentazione
- **I warning sono errori in CI** e la soglia di copertura è ora 54,5% (54,6% sulla toolchain CI, 55,4% in locale). La CI compila con `-warnings-as-errors` sulla toolchain canonica Swift 6.1.
- **89 test** (erano 80): magnet malformati e input enormi, id di dettaglio inesistenti, benchmark dello snapshot con 300 torrent e verifica della freschezza della cache, politica di polling adattivo e validazione del drag&drop.
- **Documentazione**: `docs/adr/0001-session-actor.md` registra la decisione di ownership e `docs/threat-model.md` elenca beni, avversari, mitigazioni e ciò che resta fuori perimetro.
- **Struttura**: `TorrentEngine+Actions` è stato diviso in azioni e impostazioni, entrambi sotto le 800 righe; categorie `os.Logger` strutturate registrano ciclo di vita e fallimenti con i valori dinamici marcati privati.

#### Limiti noti
- Nessuna notarizzazione: senza account Apple Developer il primo avvio richiede ancora "Apri comunque"; la Cask di Homebrew rimuove la quarantena.
- Le bandiere coprono solo IPv4; i peer IPv6 mostrano il badge generico (la lookup è offline in entrambi i casi).

## [1.16.0] — 2026-11-20

### English
#### Features
- **Offline country flags for peers**: the Inspector peer list now shows an ISO country flag for IPv4 peers and a local-network badge for LAN addresses. The table is generated from DB-IP Lite (CC BY 4.0) by `Scripts/build-geoip.sh` and bundled at build time, so no peer address ever leaves the machine. Adds ~656 KB to the bundle; attribution is in `THIRD_PARTY_NOTICES.md` and the in-app licenses.
- **Clearer Inspector**: the download folder is always visible (selectable path with a reveal button), and the four identical icon circles are replaced by a Pause/Resume control plus a "More actions" menu (Finder, Move files, Copy magnet, Remove).
- **Selected rows read at a glance**: a leading mint bar and a stronger fill, so the active row is visible in the light theme too.

#### Security & Reliability
- **SOCKS5 actually fails closed**: enabling or changing the proxy now closes the peer connections opened before the change; applying settings alone kept them running over the real address. A proxy request without a host fails explicitly instead of silently configuring clearnet, both at runtime and at session creation.
- **Keychain**: "no item" is now distinct from "read failed", so a transient failure no longer caches an empty password for the whole process. The engine retries off the main thread with backoff and re-applies the configuration; writes from the settings sheet no longer run on the main actor.
- **Engine lifecycle**: a PEX restart diffs against the configuration used to create the session (no port rebind or UPnP reset on every toggle), the fallback branch applies edits made during the restart, and a session that cannot be restored shows the retry view instead of an empty library. Add/move completions are always answered, commands and batch operations report when they cannot be queued or when individual torrents fail, and a storage move is confirmed only when the save path actually changes.

#### Build, Release & CI
- **Atomic builds**: the app is assembled in a staging bundle and swapped in only after verification, so a failed build no longer destroys the last good artifact; a failed dependency build restores the previous prefix instead of deleting it.
- **Release pipeline**: new lint job (`bash -n`, ShellCheck errors) and plist/strings validation; dependency cache disabled on tags; opt-in signed-release gate; notarization is mandatory when enabled; idempotent release uploads. `verify-bundle.sh` verifies every Mach-O individually, and `notarize.sh` derives the expected DMG, verifies the app inside the mounted image, uses a timeout, dumps notary logs on rejection, retries stapling and runs `spctl`.

#### Accessibility & UI
- Modals use minimum sizes with a scrollable settings rail, the window minimum is 900×640, Esc closes settings/diagnostics, and Return no longer closes the settings sheet while editing a field.
- VoiceOver: selected state announced for filter chips, segmented controls and the settings rail; torrent rows expose state, progress and pause/remove actions; error and success toasts are announced.
- Contrast and typography: readable muted text for the paused state, neutral pills, an accent bar on toasts with two-line details, and clearer row metrics.

#### Tests
- 80 tests (was 74), including the GeoIP table, proxy peer-drop/empty-host and add-during-shutdown. Flaky patterns removed: ephemeral ports, stable-window assertions instead of fixed sleeps, complete preference backup, escaped JSON fixtures. Coverage no longer fails a green suite, and a clean release build works again.

### Italiano
#### Novità e Funzionalità
- **Bandiere dei paesi offline per i peer**: la lista Peer dell'Inspector mostra la bandiera ISO per i peer IPv4 e un badge di rete locale per gli indirizzi LAN. La tabella è generata da DB-IP Lite (CC BY 4.0) con `Scripts/build-geoip.sh` e inclusa nel bundle in fase di build: nessun indirizzo dei peer lascia la macchina. Aggiunge ~656 KB al bundle; l'attribuzione è in `THIRD_PARTY_NOTICES.md` e nelle licenze dell'app.
- **Inspector più chiaro**: la cartella di download è sempre visibile (percorso selezionabile con pulsante di apertura) e i quattro cerchi-icona identici diventano un controllo Pausa/Riprendi più un menu "Altre azioni" (Finder, Sposta file, Copia magnet, Rimuovi).
- **Righe selezionate leggibili a colpo d'occhio**: barra laterale mint e riempimento più deciso, così la riga attiva si distingue anche in tema chiaro.

#### Sicurezza e Affidabilità
- **SOCKS5 davvero fail-closed**: attivare o cambiare il proxy ora chiude le connessioni peer aperte prima della modifica; applicare solo le impostazioni le lasciava attive sull'indirizzo reale. Una richiesta di proxy senza host fallisce esplicitamente invece di configurare il clearnet in silenzio, sia a runtime sia alla creazione della sessione.
- **Portachiavi**: "nessun elemento" è ora distinto da "lettura fallita", quindi un errore transitorio non memorizza più una password vuota per tutto il processo. L'engine ritenta fuori dal main con backoff e riapplica la configurazione; le scritture dal foglio impostazioni non girano più sul main actor.
- **Ciclo di vita del motore**: il riavvio PEX confronta con la configurazione usata per creare la sessione (niente rebind della porta né reset UPnP a ogni toggle), il ramo di fallback applica le modifiche fatte durante il riavvio e una sessione non ripristinabile mostra la vista di retry invece di una libreria vuota. Le completion di aggiunta/spostamento rispondono sempre, comandi e operazioni batch segnalano quando non possono essere accodati o quando singoli torrent falliscono, e lo spostamento è confermato solo quando il percorso di salvataggio cambia davvero.

#### Build, Rilascio e CI
- **Build atomiche**: l'app viene assemblata in un bundle di staging e sostituita solo dopo la verifica, quindi una build fallita non distrugge più l'ultimo artefatto valido; una build delle dipendenze fallita ripristina il prefix precedente invece di cancellarlo.
- **Pipeline di rilascio**: nuovo job di lint (`bash -n`, errori ShellCheck) e validazione di plist/strings; cache delle dipendenze disabilitata sui tag; gate opzionale per le release firmate; notarizzazione obbligatoria quando abilitata; upload di release idempotente. `verify-bundle.sh` verifica ogni Mach-O singolarmente e `notarize.sh` deriva la DMG attesa, verifica l'app dentro l'immagine montata, usa un timeout, scarica i log in caso di rifiuto, ritenta lo stapling ed esegue `spctl`.

#### Accessibilità e UI
- Le modali usano dimensioni minime con rail delle impostazioni scrollabile, il minimo della finestra è 900×640, Esc chiude impostazioni/diagnostica e Return non chiude più il foglio impostazioni mentre si modifica un campo.
- VoiceOver: stato selezionato annunciato per chip filtro, controlli segmentati e rail impostazioni; le righe torrent espongono stato, progresso e azioni pausa/rimuovi; i toast di errore e successo vengono annunciati.
- Contrasto e tipografia: testo attenuato leggibile per lo stato in pausa, pillole neutre, barra d'accento sui toast con dettaglio su due righe e metriche di riga più chiare.

#### Test
- 80 test (erano 74), inclusi tabella GeoIP, chiusura peer/assenza host nel proxy e aggiunta durante lo shutdown. Rimossi i pattern fragili: porte effimere, verifiche su finestra temporale al posto di sleep fissi, backup completo delle preferenze, fixture JSON con escaping. La coverage non fa più fallire una suite verde e la build release pulita funziona di nuovo.

## [1.15.0] — 2026-11-19

### English
#### Features
- **Multi-selection & batch actions**: select multiple torrents in the list with `⌘`-click (toggle), `⇧`-click / `⇧↑`/`⇧↓` (contiguous range), or `⌘A` (select all visible rows when the list has focus). Includes a contextual batch bar above the list, multi-row context menus, and batch `⌘P` (pause/resume) and `⌘⌫` (remove with confirmation).
- **Live Peers tab in Inspector**: new **Peers** tab alongside *Files* and *Trackers* showing connected peers' client software, selectable `IP:port`, completion percentage, discovery source (`DHT`, `PEX`, `LSD`, `Tracker`), BitTorrent state flags (`D`, `d`, `U`, `u`, `O`, `S`, `I`, `P`, `E` with localized tooltips), and live download/upload rates.
- **Optional macOS completion notifications**: new **Settings → Behavior → Completion notifications** toggle (`UNUserNotificationCenter`). Verifies the app bundle's code signature via `Security` (`SecStaticCode`), safely staying disabled on ad-hoc/CLI builds and activating automatically when signed with a Developer ID.

#### Security, Persistence & Fixes
- **Zero-window SOCKS5 startup configuration**: added `vt_session_create_configured`, applying SOCKS5 proxy settings and `anonymous_mode` directly inside the initial `lt::settings_pack` before `lt::session` starts and before `.resume` files are loaded, eliminating any startup clearnet window.
- **Race-free resume flush on quit**: `vt_session_destroy` now drains and writes any `save_resume_data_alert` already queued prior to shutdown (fixing the `need_save_resume_data()` race on rapid `⌘Q`), and `vt_control` triggers immediate resume persistence on pause/resume/dequeue/sequential changes.
- **Safe storage relocation**: `vt_move_storage` checks for existing target files beforehand and uses `fail_if_exist` instead of `always_replace_files`, preventing silent overwrites.
- **Dynamic User-Agent version**: `Vertex/<version>` is now passed dynamically from `AppInfo.version` at session startup.
- **Row layout & release script**: calibrated `TorrentRow` wide-metrics threshold on row width (`>= 780 pt`) and hardened `Scripts/update-homebrew-tap.sh` to always fetch the canonical GitHub Release `.sha256` when run locally.

### Italiano
#### Novità e Funzionalità
- **Selezione multipla e azioni di gruppo**: seleziona più torrent nella lista con `⌘`-clic (aggiungi/rimuovi), `⇧`-clic / `⇧↑`/`⇧↓` (intervallo contiguo) o `⌘A` (seleziona tutti i torrent visibili quando la lista ha il focus). Include barra contestuale rapida sopra la lista, menu contestuale multiplo e supporto batch per `⌘P` (pausa/riprendi) e `⌘⌫` (rimozione con conferma).
- **Tab *Peer* in tempo reale nell'Inspector**: nuovo terzo tab **Peer** accanto a *File* e *Tracker* con software client remoto, `IP:porta` copiabile, percentuale di completamento, sorgente (`DHT`, `PEX`, `LSD`, `Tracker`), flag di stato BitTorrent (`D`, `d`, `U`, `u`, `O`, `S`, `I`, `P`, `E` con tooltip localizzato) e velocità `↓`/`↑` in tempo reale.
- **Notifiche native macOS opzionali al completamento**: nuova preferenza **Impostazioni → Comportamento → Notifiche di completamento** (`UNUserNotificationCenter`). Verifica staticamente la firma del bundle tramite `Security` (`SecStaticCode`), restando disattivata in sicurezza sulle build ad-hoc/CLI e attivandosi automaticamente sui bundle firmati con Developer ID.

#### Sicurezza, Persistenza e Correzioni
- **Configurazione SOCKS5 fin dal primo istante d'avvio**: introdotta `vt_session_create_configured`, che applica proxy SOCKS5 e `anonymous_mode` direttamente nella `lt::settings_pack` iniziale prima dell'avvio di `lt::session` e del caricamento dei `.resume`, azzerando qualsiasi finestra di traffico in chiaro all'avvio.
- **Flush `.resume` senza race condition in chiusura**: `vt_session_destroy` drena e salva su disco anche i `save_resume_data_alert` già accodati prima dello shutdown (risolvendo la race su `need_save_resume_data()` in caso di `⌘Q` immediato), e `vt_control` avvia il salvataggio immediato su pausa/ripresa/coda/sequenziale.
- **Spostamento file sicuro**: `vt_move_storage` controlla preventivamente la presenza di file omonimi nella cartella di destinazione e usa `fail_if_exist` al posto di `always_replace_files`, evitando sovrascritture silenziose.
- **User-Agent dinamico**: la versione `Vertex/<version>` viene ora passata dinamicamente da `AppInfo.version` alla creazione della sessione.
- **Layout riga e script di rilascio**: ricalibrata la soglia delle colonne estese di `TorrentRow` sulla larghezza effettiva della riga (`>= 780 pt`) e messo in sicurezza `Scripts/update-homebrew-tap.sh` affinché in locale scarichi sempre il `.sha256` canonico dalla GitHub Release.

## [1.14.2] — 2026-11-18

### English
#### Localization, Accessibility & Fixes
- **Grammar & agreement**: fixed plural/singular concordances across the application when counts equal 1:
  - Active torrents in status bar (`Active: 1` / `1 attivo` instead of `1 attivi`).
  - DHT node counter (`DHT · 1 node` / `DHT · 1 nodo` instead of `1 nodes` / `1 nodi`).
  - Network reachability external node checks (`Port reachable (%ld of %ld external node)` / `Porta raggiungibile da 1 nodo esterno...`).
  - Multi-file inspector selection counter (`1 of %ld selected` / `1 di %ld selezionato`).
- **Runtime error translation**:
  - Introduced `RuntimeErrorLocalizer` mapping POSIX disk errors (space, permissions, I/O), libtorrent data verification failures, SOCKS5 proxy handshake alerts, and UPnP/NAT-PMP router errors to the active UI language.
  - Eliminated false positive duplicate errors in `localizedError` (filesystem errors are no longer flagged as duplicate torrents) and mapped `"Parametri non validi."` properly.
  - Intercepted raw libtorrent bdecode and metadata errors (`missing info-hash`, `missing info-dictionary`, `not a dictionary`, `bencoded`, etc.) into localized user-friendly messages.
- **Accessibility & VoiceOver**:
  - Added localized accessibility labels and tooltips to the search field clear button, toast dismissal button, and add sheet clear button.
  - Accessible labels for settings numeric/decimal inputs and toggles.
  - Unified accessibility element reading for the `"Completed · Paused"` state pill.
- **Table cleanup & Info.plist**:
  - Removed 11 dead/orphaned keys from `Localizable.strings`.
  - Added document type UTI mapping (`org.bittorrent.torrent`) in `InfoPlist.strings` and synchronized base values in `Info.plist`.
  - Upgraded `Scripts/check-localization.sh` to enforce format specifier parity, identity mapping, and absence of orphaned keys.
  - Fully bilingual `README.txt` (Licenses) and `THIRD_PARTY_NOTICES.md`.

### Italiano
#### Localizzazione, Accessibilità e Correzioni
- **Grammatica e concordanze**: corrette le concordanze singolare/plurale in tutta l'applicazione per valori unitari:
  - Torrent attivi nella barra di stato (`1 attivo` anziché `1 attivi`).
  - Contatore nodi DHT (`DHT · 1 nodo` anziché `DHT · 1 nodi`).
  - Diagnostica raggiungibilità porta (`Porta raggiungibile da 1 nodo esterno...` e `Nessun nodo esterno ha raggiunto la porta (1 verificato)...`).
  - Contatore selezione file nell'inspector (`1 di %ld selezionato` anziché `selezionati`).
- **Traduzione errori a runtime**:
  - Introdotto `RuntimeErrorLocalizer` che traduce gli errori POSIX su disco (spazio esaurito, permessi, I/O), fallimenti di verifica hash/pezzi corrotti, alert di handshake SOCKS5 ed errori UPnP/NAT-PMP nella lingua dell'interfaccia.
  - Eliminati i falsi positivi per torrent duplicato in `localizedError` (errori generici di filesystem non vengono più scambiati per torrent duplicati) e tradotti correttamente `"Parametri non validi."`.
  - Intercettati gli errori grezzi di bdecode e metadati di libtorrent (`missing info-hash`, `missing info-dictionary`, `not a dictionary`, `bencoded`, ecc.) traducendoli in messaggi comprensibili.
- **Accessibilità e VoiceOver**:
  - Aggiunte etichette VoiceOver e tooltip localizzati ai pulsanti di svuotamento ricerca, chiusura toast e svuotamento campo magnet.
  - Etichette accessibili per campi numerici/decimali e interruttori nelle Impostazioni.
  - Lettura unificata della pillola di stato `"Completato · In pausa"` per VoiceOver.
- **Pulizia tabelle e Info.plist**:
  - Rimosse 11 chiavi orfane da `Localizable.strings`.
  - Mappato l'UTI dei documenti (`org.bittorrent.torrent`) in `InfoPlist.strings` e sincronizzati i valori base in `Info.plist`.
  - Potenziato `Scripts/check-localization.sh` con verifica di corrispondenza specifier, identità chiavi italiane e rifiuto chiavi orfane.
  - Resi bilingui `README.txt` (Licenze) e `THIRD_PARTY_NOTICES.md`.

## [1.14.1] — 2026-11-15

### English
#### Localization & UI
- **Complete bilingual localization coverage**: audited and localized all missing UI strings throughout the application, ensuring 100% parity between Italian and English interfaces:
  - System menu bar (`AppCommands`): localized all menus (*Torrent*, *View*, *File*, *About*, *Settings*).
  - Modal headers (`ModalHeader`): dynamically localized titles and subtitles across Settings, Network Diagnostics, and Add Torrent sheets.
  - Initial and empty state views (`EmptyStateView`, `NoResultsView`, `DropOverlay`): localized all empty library prompts, search reset buttons, and drag-and-drop feedback.
  - Contextual menus and inspector (`TorrentRow`, `InspectorView`): localized reannounce, reveal, magnet copy, storage move, details header, and error status banners.
  - Settings sheet (`SettingsSheet`): localized active torrent limit suffix (`0 = all` / `0 = tutti`), folder selection prompt, and navigation buttons.
  - Accessibility labels: mapped formatted VoiceOver share ratio strings (`LF("rapporto %@", ...)`).
- **Fully bilingual changelog**: translated and formatted all 45 historical release entries in `CHANGELOG.md` with dedicated English and Italian sections.

### Italiano
#### Localizzazione e UI
- **Copertura integrale della localizzazione bilingue**: revisionate e localizzate tutte le stringhe dell'interfaccia utente, garantendo parità al 100% tra italiano e inglese:
  - Barra dei menu di sistema (`AppCommands`): localizzati tutti i menu (*Torrent*, *Vista*, *File*, *Informazioni*, *Impostazioni*).
  - Intestazioni delle modali (`ModalHeader`): titoli e sottotitoli tradotti dinamicamente nelle schermate Impostazioni, Diagnostica rete e Aggiungi torrent.
  - Viste di stato iniziale e vuoto (`EmptyStateView`, `NoResultsView`, `DropOverlay`): tradotti tutti i messaggi per libreria vuota, azzeramento filtri e overlay di rilascio drag-and-drop.
  - Menu contestuali e inspector (`TorrentRow`, `InspectorView`): localizzati i comandi annuncia ai tracker, mostra nel Finder, copia magnet, sposta file, intestazione dettagli e banner di errore.
  - Scheda Impostazioni (`SettingsSheet`): localizzato il suffisso per i torrent attivi (`0 = tutti` / `0 = all`), selezione cartella e pulsanti di navigazione.
  - Etichette di accessibilità: mappate le stringhe formattate per VoiceOver del rapporto di condivisione (`LF("rapporto %@", ...)`).
- **Changelog interamente bilingue**: tradotte e formattate tutte le 45 versioni storiche in `CHANGELOG.md` con sezioni dedicate in italiano e in inglese.

## [1.14.0] — 2026-11-13

### English
#### Features
- **Move storage while downloading or seeding (`move_storage`)**:
  - Added `vt_move_storage` command in the C++ bridge and native support for `storage_moved_alert`, with immediate resume data updates and persistence.
  - New **"Move Files…"** option accessible from the row context menu, the *Torrent* system menu, and the Inspector (dedicated button with `folder.badge.gearshape` icon).
  - The operation is asynchronous, non-blocking for the user interface, and displays a toast notification with a quick action to reveal the new folder in Finder.
- **Share ratio limit to stop seeding automatically**:
  - New preference under **Settings → Behavior → Stop seeding at ratio** (`0.0 = never`).
  - Automatically pauses completed torrents once the target share ratio is reached and notifies about seed completion.
  - Respects manual user intent: if a torrent past the threshold is explicitly resumed, it is not repeatedly re-paused in a loop.

#### Improvements & Tests
- Updated bilingual documentation (`README.md`, `README.it.md`) reflecting support for moving files and ratio limits.
- Extended the test suite with 2 new scenarios (71 tests total): preference validation test for ratio limit and end-to-end loopback transfer integration test with physical disk storage relocation and bit-for-bit file verification.

### Italiano
#### Novità e Funzionalità
- **Spostamento file su disco a download/seed iniziato (`move_storage`)**:
  - Aggiunto il comando `vt_move_storage` nel bridge C++ e il supporto nativo a `storage_moved_alert`, con aggiornamento e persistenza immediata del resume data.
  - Nuova opzione **"Sposta file…"** raggiungibile dal menu contestuale della riga, dal menu di sistema *Torrent* e dall'Inspector (pulsante dedicato con icona `folder.badge.gearshape`).
  - L'operazione è asincrona, non blocca l'interfaccia utente e mostra una notifica toast con azione rapida per aprire la nuova cartella nel Finder.
- **Limite di share ratio per fermare il seeding in automatico**:
  - Nuova preferenza **Impostazioni → Comportamento → Ferma seed al rapporto** (`0.0 = mai`).
  - Mette automaticamente in pausa i torrent completati una volta raggiunto il rapporto di condivisione target e notifica l'avvenuto completamento del seed.
  - Rispetta le azioni manuali dell'utente: se un torrent oltre la soglia viene ripreso esplicitamente, non viene rimesso in pausa a ciclo continuo.

#### Migliorie e Test
- Aggiornata la documentazione bilingue (`README.md`, `README.it.md`) riflettendo il supporto a spostamento file e limite di ratio.
- Estesa la suite di test con 2 nuovi scenari (71 test totali): test di validazione preferenze per il limite di ratio e test d'integrazione di trasferimento su loopback con spostamento effettivo dello storage su disco e verifica bit-per-bit dei file.

## [1.13.0] — 2026-11-11

### English
#### Features
- **Force start queued torrents**: introduced `force_start` command in the C++ bridge and engine.
  The row context menu now includes "Start Now (Ignore Queue)" and the Inspector features a
  dedicated primary "Start Now" button, allowing immediate downloads by bypassing queue limits
  without modifying global preferences.
- **Fully asynchronous directory I/O**: moved folder validation and creation (`preparedDestination`)
  entirely to the serial background `sessionQueue`, removing all synchronous disk and stat operations
  from the `MainActor` when adding `.torrent` files and magnet links to prevent UI freezes on SMB shares,
  NAS volumes, or slow external drives.

#### Fixes & Robustness
- **Immediate file priority persistence**: `vt_set_file_priority` and `vt_set_all_file_priorities` now trigger
  immediate resume data persistence (`save_info_dict`), ensuring exclusions ("Do Not Download") or high
  priorities survive premature app termination before periodic auto-saves.
- **SOCKS5 proxy probe throttling**: reduced TCP probe frequency to ~8 s when the proxy is healthy (keeping
  ~2.4 s during error states), eliminating rapid reconnect log spam on Tor daemons and local proxies.
- **Diagnostics and port test**: disabled external port testing when an active SOCKS5 proxy is configured
  (non-applicable and a source of confusion for anonymized traffic) with contextual explanations for split-tunneling setups.
- **C++ User-Agent & Fingerprint**: synchronized with the current application release version.
- **Test suite**: fixed defaults dictionary backup/restore in `PreferencesTests` and added integration coverage
  for `force_start`.

#### Appearance & Graphics
- **Progress details on paused/queued rows**: downloaded bytes and progress percentage are now always displayed
  for partial torrents even in wide window mode, preventing progress metrics from disappearing.
- **Consistent ratio on completed torrents**: the center column in wide windows displays the actual ratio (`×...`)
  instead of the clock/dash placeholder for all completed torrents.
- **Cleaner horizontal progress tracks**: `ProgressTrack` is no longer drawn for torrents at 0% progress or waiting for metadata.
- **Files Inspector**: added dedicated semantic icons by file type (video, audio, text, archives, images) and individual numeric percentage indicators.
- **Light theme contrast & depth**: raised search field with white background and subtle drop shadows on torrent cards.

### Italiano
#### Novità e Funzionalità
- **Avvio forzato dei torrent in coda**: introdotto il comando `force_start` nel bridge C++ e nell'engine.
  Nel menu contestuale della riga compare ora "Avvia ora (ignora coda)" e nell'Inspector il pulsante
  primario dedicato "Avvia ora", consentendo di avviare immediatamente un download scavalcando i limiti di coda
  senza dover modificare le preferenze globali.
- **I/O cartelle completamente asincrono**: spostata la validazione e creazione cartelle (`preparedDestination`)
  interamente sulla coda seriale di background `sessionQueue`, rimuovendo ogni operazione di disco e stat
  sincrona dal `MainActor` durante l'aggiunta di file `.torrent` e link magnet per prevenire qualsiasi freeze
  della UI su volumi SMB, NAS o dischi esterni lenti.

#### Correzioni e Robustezza
- **Persistenza immediata priorità file**: `vt_set_file_priority` e `vt_set_all_file_priorities` richiedono ora
  il salvataggio immediato del resume data (`save_info_dict`), garantendo che le esclusioni ("Non scaricare") o le
  priorità alte sopravvivano anche a una chiusura anticipata dell'app prima del salvataggio periodico.
- **Throttling sonda proxy SOCKS5**: ridotta la frequenza del probe TCP a ~8 s quando il proxy è sano (mantenendo
  ~2,4 s in stato di errore), eliminando il log di connessioni/disconnessioni rapide ripetute su demoni Tor e proxy locali.
- **Diagnostica e test porta**: disabilitato il test porta esterno in presenza di proxy SOCKS5 attivo (non applicabile
  e fonte di potenziale confusione per il traffico anonimizzato) con spiegazione contestuale per configurazioni split-tunneling.
- **User-Agent C++ e Fingerprint**: sincronizzati con la versione corrente dell'applicazione.
- **Test suite**: corretto il backup/restore del dizionario dei defaults in `PreferencesTests` e aggiunta copertura
  d'integrazione per `force_start`.

#### Aspetto e Grafica
- **Dettaglio progresso nelle righe in pausa/coda**: mostrati sempre i byte scaricati e la percentuale per torrent parziali
  anche in modalità finestra estesa (`wide`), evitando che il progresso scompaia dalla riga.
- **Rapporto coerente sui completati**: la colonna centrale nelle finestre estese mostra il rapporto effettivo (`×...`)
  invece del segnaposto orologio con trattino per tutti i torrent completati.
- **Pulizia visiva tracce orizzontali**: `ProgressTrack` non viene più disegnata per i torrent allo 0% o in attesa di metadati.
- **Inspector file**: aggiunte icone semantiche dedicate per tipo di file (video, audio, testo, archivi, immagini) e indicatore
  della percentuale numerica individuale.
- **Profondità e contrasto tema chiaro**: campo di ricerca con sfondo bianco rialzato e micro-ombre morbide sulle card dei torrent.

## [1.12.0] — 2026-11-11

### English
#### Accessibility & Typography
- **System Semantic Typography (Dynamic Type)**: migrated `Typography` from fixed-point
  values (8…13.5 pt) to system semantic text styles (`Font.system(.largeTitle/.title2/.title3/.headline/.body/.subheadline/.callout/.caption/.caption2)`
  with `.rounded` and `.monospaced` variants), removing all direct `.system(size:)` calls
  from views and enabling accessibility scaling across the entire application.
- **Adaptive layouts for columns and controls**:
  - `TorrentRow`: replaced fixed widths for metrics and speed columns (`82 / 62 / 66 / 88 pt`)
    with `frame(minWidth:)` + `.fixedSize(horizontal: true, vertical: false)` and `.layoutPriority(1)`
    on the title/metadata column.
  - `StatusBarView`: converted fixed height (`40 pt`) to `frame(minHeight: 40)` with vertical
    padding and `.fixedSize` on information clusters, maintaining compact threshold below `1120 pt`.
  - `SettingsSheet`: made the sidebar flexible (`minWidth: 168, idealWidth: 176, maxWidth: 210`) and
    converted numeric and proxy fields to `frame(minWidth:maxWidth:minHeight:)` with `.layoutPriority(1)`
    on descriptive labels.
  - `InspectorView`, `HeaderBar`, `AddTorrentSheet`, `NetworkDiagnosticsView`, `Components`,
    `ModalChrome`, `SegmentedPicker`: converted buttons, chips, segmented pickers, and search fields
    to `minHeight` with vertical padding.
- **Rendering verification & tests**: extended `ViewRenderingSupport` with headless minimum-width
  variants (`980 pt`) in `.dynamicTypeSize(.large)` and `.dynamicTypeSize(.xxLarge)` and added `DEBUG`
  overrides for `VERTEX_DYNAMIC_TYPE`, `VERTEX_WINDOW_WIDTH`, and `VERTEX_WINDOW_HEIGHT`.

### Italiano
#### Accessibilità e Tipografia
- **Tipografia semantica di sistema (Dynamic Type)**: migrata `Typography` dai valori a dimensione
  fissa (8…13.5 pt) ai text style semantici di sistema (`Font.system(.largeTitle/.title2/.title3/.headline/.body/.subheadline/.callout/.caption/.caption2)`
  con varianti `.rounded` e `.monospaced`), rimuovendo tutte le dichiarazioni `.system(size:)` dirette
  dalle viste e abilitando lo scaling di accessibilità su tutta l'applicazione.
- **Layout adattivi per colonne e controlli**:
  - `TorrentRow`: sostituite le larghezze fisse delle metriche e della colonna velocità (`82 / 62 / 66 / 88 pt`)
    con `frame(minWidth:)` + `.fixedSize(horizontal: true, vertical: false)` e `.layoutPriority(1)`
    sulla colonna del titolo/metadati.
  - `StatusBarView`: convertita l'altezza fissa (`40 pt`) in `frame(minHeight: 40)` con padding
    verticale e `.fixedSize` sui gruppi informativi, mantenendo la soglia compatta sotto `1120 pt`.
  - `SettingsSheet`: resa elastica la sidebar (`minWidth: 168, idealWidth: 176, maxWidth: 210`) e
    convertiti i campi numerici e proxy a `frame(minWidth:maxWidth:minHeight:)` con `.layoutPriority(1)`
    sulle etichette descrittive.
  - `InspectorView`, `HeaderBar`, `AddTorrentSheet`, `NetworkDiagnosticsView`, `Components`,
    `ModalChrome`, `SegmentedPicker`: convertiti pulsanti, chip, picker segmentati e campi di ricerca
    a `minHeight` con padding verticale.
- **Test e verifica di rendering**: esteso `ViewRenderingSupport` con varianti headless a larghezza
  minima (`980 pt`) in `.dynamicTypeSize(.large)` e `.dynamicTypeSize(.xxLarge)` e aggiunti in `DEBUG`
  gli override `VERTEX_DYNAMIC_TYPE`, `VERTEX_WINDOW_WIDTH` e `VERTEX_WINDOW_HEIGHT`.

## [1.11.0] — 2026-11-10

### English
#### Architecture & Concurrency
- **Migration to Swift 6 language mode**: package adopts `swift-tools-version: 6.0` and
  `swiftLanguageModes: [.v6]`, enabling complete static data race verification
  (`strict concurrency`) across all modules (`CTorrent`, `VertexKit`, `Vertex`, `VertexTestRunner`).
- **`@MainActor` isolation**: formalized main-thread isolation on `OpenPanelFactory`
  (file and folder pickers), `AppAppearance` (app and window appearance management),
  view local state (`UIState<Value>`, `DotGridCache`), and associated handlers.
- **Thread safety & `Sendable` types**:
  - `TorrentDropHandler` adopts `@Sendable @MainActor` closures and conforms `TorrentDropItem` to `Sendable`,
    ensuring safe drag-and-drop file and magnet transfers between AppKit threads and the UI.
  - Safe synchronization of the C++ session pointer (`vt_session*`) between the engine and the dedicated
    serial queue using `SessionPointerBox`.
  - The `compactWidthThreshold` in `StatusBarView` is declared `nonisolated` for compliant
    usage within the `Sendable` closure of `.onGeometryChange`.
- **Modernized test suite**:
  - Introduced `AsyncBox` to isolate and synchronize asynchronous callback assertions on `@MainActor`
    without region data races.
  - Test runner counters protected with `nonisolated(unsafe)` and `onMain` constrained to `Sendable` types.
- **Build requirements**: updated source build requirement to Swift 6.0+
  (included in Xcode 16.0+ and Command Line Tools for macOS Sequoia).

### Italiano
#### Architettura e Concorrenza
- **Migrazione a Swift 6 language mode**: il package adotta `swift-tools-version: 6.0` e
  `swiftLanguageModes: [.v6]`, abilitando la verifica statica completa contro i data race
  (`strict concurrency`) su tutti i moduli (`CTorrent`, `VertexKit`, `Vertex`, `VertexTestRunner`).
- **Isolamento `@MainActor`**: esplicitato l'isolamento del thread principale su `OpenPanelFactory`
  (pannelli di selezione file e cartelle), `AppAppearance` (gestione aspetto dell'app e delle finestre),
  sullo stato locale delle viste (`UIState<Value>`, `DotGridCache`) e sugli handler associati.
- **Thread-safety e tipi `Sendable`**:
  - `TorrentDropHandler` adotta closure `@Sendable @MainActor` ed estende `TorrentDropItem` a `Sendable`,
    garantendo il passaggio sicuro dei file e magnet trascinati tra i thread di AppKit e la UI.
  - Sincronizzazione sicura del puntatore di sessione C++ (`vt_session*`) tra il motore e la coda seriale
    dedicata tramite `SessionPointerBox`.
  - La soglia `compactWidthThreshold` in `StatusBarView` è dichiarata `nonisolated` per l'uso
    conforme nella closure `Sendable` di `.onGeometryChange`.
- **Suite di test modernizzata**:
  - Introdotto `AsyncBox` per isolare e sincronizzare le asserzioni delle callback asincrone su `@MainActor`
    senza data race di regione.
  - Contatori del test runner protetti con `nonisolated(unsafe)` e `onMain` vincolato a tipi `Sendable`.
- **Requisiti di build**: aggiornato il requisito per la compilazione dai sorgenti a Swift 6.0+
  (incluso in Xcode 16.0+ e Command Line Tools per macOS Sequoia).

## [1.10.2] — 2026-11-10

### English
#### Appearance & Graphics
- **Distinct paused completed state**: when a 100% completed torrent is manually paused,
  the outer ring remains 100% green while the inner icon displays a grey pause `⏸` instead
  of the checkmark `✓`, and the status pill displays "Completed" in green alongside "· Paused"
  in subtle grey, clearly conveying at a glance that the torrent is both completed and paused.

### Italiano
#### Aspetto e Grafica
- **Stato completato in pausa distinto**: quando un torrent completato al 100% viene fermato in
  pausa manuale, il cerchio esterno rimane verde al 100% ma l'icona interna mostra la pausa `⏸` in
  grigio anziché la spunta `✓`, e la pillola indica "Completato" in verde affiancato da "· In pausa"
  in grigio tenue, rendendo evidente a colpo d'occhio che il torrent è sia finito sia fermato.

## [1.10.1] — 2026-11-10

### English
#### Appearance & Graphics
- **"Completed" ring and status**: introduced a natural green circular ring with checkmark ✓
  (`TorrentPhase.completed`) for all 100% finished torrents, both when manually paused and
  when active without uploading peers (`uploadRate == 0 B/s`).
  The purple `Seeding` ring (↑) activates dynamically whenever uploading is underway.
- **Row progress track**: aligned the horizontal progress bar (`ProgressTrack`) exclusively
  with the content area (with a 69 pt leading inset), eliminating overlap and visual clipping over the `ProgressRing`.
- **Settings modal**: resized modal height to 540 pt (from 700 pt) to eliminate bottom dead space
  and prevent the modal from hugging window borders at minimum dimensions.
- **Inspector details**: the Inspector header reuses the row's colored status pill and the statistics grid is made more compact.
- **Light theme filters**: increased contrast for unselected filter chips in light theme.

#### Fixes
- **Queued torrent control consistency**: in the row context menu and Inspector, the pause button for a queued torrent explicitly displays "Exclude from Queue" (instead of "Resume" or "Pause").
- **Tracker error localization**: translated and mapped tracker editor bridge error messages in Italian and English ("Tracker URL is too long", "Invalid tracker URL", "Too many trackers").
- **Resume data persistence for trackers**: `vt_set_trackers` explicitly triggers immediate resume data persistence (`save_info_dict`), ensuring persistence even on immediate app quits.
- **Size consistency with skipped files**: for torrents with files set to "Skip", size and downloaded bytes reflect only wanted files (`total_wanted`), matching the percentage progress.
- **SOCKS5 Proxy TCP probe**: added guards checking host, port, and enabled state when asynchronous probe results arrive to prevent overwriting status with stale responses.
- **Localization script**: extended `check-localization.sh` to automatically verify C++ error strings assigned to `last_error`.

### Italiano
#### Aspetto e Grafica
- **Anello e stato "Completato"**: introdotta la comparsa naturale dell'anello circolare verde con
  spunta ✓ (`TorrentPhase.completed`) per tutti i torrent completati al 100%, sia quando sono
  fermati in pausa manuale, sia quando sono attivi ma senza peer in upload (`uploadRate == 0 B/s`).
  L'anello viola `In seed` (↑) si attiva dinamicamente quando c'è upload in corso.
- **Traccia di avanzamento nella riga**: allineata la barra orizzontale di progresso (`ProgressTrack`)
  esclusivamente all'area dei contenuti (con rientro di 69 pt a sinistra), eliminando l'intersezione
  e il taglio visivo sul `ProgressRing`.
- **Modale Impostazioni**: altezza riproporzionata a 540 pt (anziché 700 pt) per eliminare lo spazio
  vuoto inferiore ed evitare che la modale tocchi quasi i bordi della finestra a dimensioni minime.
- **Dettagli Inspector**: l'intestazione dell'Inspector riutilizza la pillola di stato colorata
  della riga e la griglia delle statistiche è resa più compatta.
- **Filtri in tema chiaro**: aumentato il contrasto dei chip di filtro non selezionati nel tema chiaro.

#### Corretto
- **Coerenza controlli torrent in coda**: nel menu contestuale della riga e nell'Inspector il pulsante
  di pausa per un torrent in coda indica esplicitamente "Escludi dalla coda" (anziché "Riprendi" o "Pausa").
- **Localizzazione errori tracker**: tradotti e mappati in italiano e inglese i messaggi di errore
  del bridge per il tracker editor ("URL del tracker troppo lungo", "URL del tracker non valido", "Troppi tracker").
- **Persistenza resume data per i tracker**: `vt_set_trackers` richiede esplicitamente il salvataggio
  immediato del resume data (`save_info_dict`), garantendo la persistenza anche in caso di chiusura immediata.
- **Coerenza dimensione con file esclusi**: per torrent con file impostati su "Skip", dimensione e byte
  scaricati riflettono i soli file richiesti (`total_wanted`), allineandosi al progresso percentuale.
- **Sonda TCP Proxy SOCKS5**: aggiunta guardia su host, porta e stato attivo all'arrivo dei risultati
  della sonda asincrona per prevenire sovrascritture di stato con vecchie risposte.
- **Script di localizzazione**: `check-localization.sh` esteso alla verifica automatica delle stringhe
  di errore C++ assegnate a `last_error`.

## [1.10.0] — 2026-11-09

### English
#### Features
- **Active torrents queue**: new setting under **Performance → Active Torrents** (0 = all
  together). Above the limit, torrents wait and the row shows the **Queued** badge;
  when a slot frees up, they start automatically in order of addition.
  - The limit is enforced by libtorrent with `active_limit`/`active_downloads`/`active_seeds`
    (new `vt_set_active_limit`), with `dont_count_slow_torrents` disabled so the number of active
    rows always matches the setting.
  - Torrents are now **auto-managed**: manual pause exits the queue (`unset auto_managed`),
    so the queue manager does not restart them; ▶ puts them back in queue.
  - On a queued torrent row, the pause button means **Exclude from Queue** (new `dequeue` command),
    not "stop a transfer" (there is none running).
  - Queued torrents no longer end up under "Paused": they remain in the list filter where they will run
    (Downloading or Seeding), so "Paused" continues to mean "stopped by user".
  - After pause, resume, exclusion, and removal, slots are reassigned immediately (`nudge_auto_manage`);
    libtorrent's periodic recalculation remains at 30 s.

#### Developer Notes
- `docs/queue-and-limits.md` documents the implementation, known limits (single global limit,
  non-reorderable FIFO order, counters treating queue as paused), and test-covered invariants.
- **Compatibility**: zero migration required. Existing installations have `maxActiveTorrents = 0`
  (all torrents active), keeping 1.9.2 behavior until a limit is set. Resumed torrents preserve
  previous session flags; a torrent that was manually paused in 1.9.2 remains paused (does not enter queue).

### Italiano
#### Novità
- **Coda dei torrent attivi**: nuova impostazione **Prestazioni → Torrent attivi** (0 = tutti
  insieme). Sopra il limite i torrent restano in attesa e la riga mostra la pill **In coda**;
  quando uno slot si libera partono da soli, in ordine di aggiunta.
  - Il limite è applicato da libtorrent con `active_limit`/`active_downloads`/`active_seeds`
    (nuova `vt_set_active_limit`), con `dont_count_slow_torrents` disattivato perché il numero
    di righe attive corrisponda sempre all'impostazione.
  - I torrent ora sono **auto-managed**: una pausa manuale esce dalla coda
    (`unset auto_managed`), quindi il gestore non li riavvia più; ▶ li rimette in coda.
  - Sulla riga di un torrent in coda il pulsante di pausa significa **Escludi dalla coda**
    (nuovo comando `dequeue`), non "ferma un trasferimento" (non ce n'è uno in corso).
  - I torrent in coda non finiscono più in "In pausa": restano nel filtro della lista in cui
    gireranno (Download o Seed), così "In pausa" continua a significare "fermato da te".
  - Dopo pausa, ripresa, esclusione e rimozione lo slot viene riassegnato subito
    (`nudge_auto_manage`); il ricalcolo periodico di libtorrent resta a 30 s.

#### Note per gli sviluppatori
- `docs/queue-and-limits.md` descrive l'implementazione, i limiti noti (limite unico, ordine
  FIFO non riordinabile, contatori che contano la coda come pausa) e le invarianti coperte dai
  test.
- **Compatibilità**: nessuna migrazione. Le installazioni esistenti hanno
  `maxActiveTorrents = 0` (tutti i torrent attivi), quindi il comportamento resta quello della
  1.9.2 finché non si imposta un limite. I torrent ripresi dalla resume data mantengono i flag
  della sessione precedente; un torrent che nella 1.9.2 era in pausa manuale resta in pausa
  (non entra in coda).

## [1.9.2] — 2026-11-09

### English
#### Fixes
- **"Completed" filter**: libtorrent reports a finished torrent as *seeder* (state 5) and
  reserves state 4 for complete downloads with filtered files, causing the chip to remain at 0 and
  rendering `TorrentPhase.completed` dead code. `Torrent.phase` now distinguishes pure seeders
  (5) from complete downloads with excluded files (4), and "Completed" is the single overlapping
  filter: it counts all finished torrents, including seeding ones, matching qBittorrent and
  Transmission behavior. "Downloading", "Seeding", and "Paused" remain mutually exclusive and row
  badges are unaffected.
- **Sort by name**: the arrow inverted sorting logic compared to other criteria (Z→A with an upward
  arrow). Now `ascending` has consistent meaning across all criteria, and choosing "Name" starts with
  A→Z (`TorrentSort.defaultAscending`).
- **Non-blocking torrent addition**: `vt_add_magnet` and `vt_add_torrent_file` execute on `sessionQueue`;
  the result — including duplicates — returns to `AddTorrentSheet` via callback, which closes only when
  a torrent is accepted. Previously, `.torrent` parsing and bridge calls blocked the main thread, and the
  sheet dismissed even on failure.
- **Bridge**: `write_resume_impl` rejects an empty `resume_dir` (which used to write `<hash>.resume`
  into the process working directory); removed unreachable `peer_connect_alert` branch because the
  `connect` category is not enabled in the alert mask (proxy error resets remain handled by the TCP probe).
- **Accessibility**: hidden row actions are excluded from the accessibility tree; the "Remove…"
  context menu item routes through the same trash confirmation instead of deleting immediately.

#### Appearance
- **Light theme contrast**: accent colors were tuned for dark backgrounds and had text contrast
  between 1.4:1 and 3.2:1 on light backgrounds (mint 1.44, green 1.50, amber 1.71, coral 2.43,
  blue 2.65, violet 3.18). `Palette` now exposes `mintText`/`violetText`/`coralText`/`amberText`/
  `greenText`/`blueText` variants (≥5.2:1) used by speed indicators, status badges, errors, proxy badges,
  and statistics; saturated colors remain reserved for rings, gradients, and fills.
- **Default theme**: set to "System" instead of "Dark", preventing a Mac in light mode from launching
  the app in dark mode.
- **Typography**: 25 typographic tokens with 0.2–0.5 pt spacing increments are consolidated into six
  steps (8/9/10/10.5/11/12); introduced new `rowTitle`/`rowMeta` tokens for torrent rows.
- **Row progress bar**: thin (2.5 pt) track anchored at the bottom of the card, rendered only when
  progress is available; the ring remains the primary indicator.

### Italiano
#### Corretto
- **Filtro "Completati"**: libtorrent riporta un torrent finito come *seeder* (state 5) e
  riserva lo stato 4 ai download completi con pezzi filtrati, quindi il chip restava a 0 e
  `TorrentPhase.completed` era codice morto. `Torrent.phase` ora distingue il seeder puro
  (5) dal download completo con file esclusi (4), e "Completati" è l'unico filtro
  sovrapposto: conta tutti i torrent finiti, seed compresi, come fanno qBittorrent e
  Transmission. "Download", "Seed" e "In pausa" restano mutuamente esclusivi e le pill di
  riga non cambiano.
- **Ordinamento per nome**: la freccia invertiva il criterio rispetto agli altri
  ordinamenti (Z→A con la freccia in su). Ora `ascending` significa la stessa cosa per tutti
  i criteri e selezionare "Nome" parte da A→Z (`TorrentSort.defaultAscending`).
- **Aggiunta non bloccante**: `vt_add_magnet`/`vt_add_torrent_file` girano su `sessionQueue`;
  l'esito — duplicato compreso — arriva a `AddTorrentSheet` via callback, che chiude solo a
  torrent accettato. Prima il parsing del `.torrent` e la chiamata al bridge bloccavano il
  main thread, e la sheet si chiudeva anche quando l'aggiunta falliva.
- **Bridge**: `write_resume_impl` rifiuta una `resume_dir` vuota (scriveva `<hash>.resume`
  nella working directory del processo); rimosso il ramo `peer_connect_alert`, irraggiungibile
  perché la categoria `connect` non è nella maschera degli alert (il reset dell'errore proxy
  resta affidato alla sonda TCP).
- **Accessibilità**: le azioni di riga nascoste escono dal tree di accessibilità; il menu
  contestuale "Rimuovi…" passa dalla stessa conferma del cestino invece di eliminare subito.

#### Aspetto
- **Contrasto nel tema chiaro**: i colori accentati erano tarati sul fondo scuro e come testo
  stavano tra 1,4:1 e 3,2:1 sul fondo chiaro (mint 1,44, verde 1,50, ambra 1,71, corallo 2,43,
  blu 2,65, viola 3,18). `Palette` espone ora le varianti `mintText`/`violetText`/`coralText`/
  `amberText`/`greenText`/`blueText` (≥5,2:1) usate da velocità, pill di stato, errori, badge
  proxy e statistiche; i colori saturi restano per ring, gradienti e riempimenti.
- **Tema di default**: "Sistema" invece di "Scuro", così un Mac in tema chiaro non apre
  l'app in scuro.
- **Tipografia**: i 25 token a 0,2–0,5 pt di distanza sono consolidati in sei gradini
  (8/9/10/10,5/11/12); nuovi token `rowTitle`/`rowMeta` per la riga del torrent.
- **Barra di progresso nella riga**: traccia sottile (2,5 pt) ancorata al fondo della card,
  disegnata solo mentre c'è progresso da mostrare; il ring resta l'indicatore principale.

## [1.9.1] — 2026-11-09

### English
#### Fixes
- **List focus ring**: removed system blue glow introduced with keyboard navigation;
  focus remains indicated by the selected row.
- **Launch & appearance**: saved appearance is now applied in `applicationWillFinishLaunching`
  and window chrome in `viewDidMoveToWindow`, preventing a visible first-frame transition
  on initial launch following an update.

### Italiano
#### Corretto
- **Focus ring della lista**: rimosso l'alone blu di sistema introdotto con la navigazione
  da tastiera; il focus resta indicato dalla riga selezionata.
- **Avvio e aspetto**: l'aspetto salvato viene applicato in `applicationWillFinishLaunching`
  e il chrome della finestra in `viewDidMoveToWindow`, evitando la transizione visibile
  del primo frame al primo avvio dopo l'aggiornamento.

## [1.9.0] — 2026-11-09

### English
#### Features
- **Sidebar settings**: vertical rail with Folders, Performance, Network, SOCKS5 Proxy,
  Behavior, Appearance, and About; each section features its own panel and scroll view,
  ensuring Proxy and trailing sections are never hidden below the fold.
- **Resizable Inspector**: drag handle between list and details (320–520 pt), resize cursor,
  and adjustable action for VoiceOver.
- **Revamped torrent list**: per-row status pills (Metadata, Downloading, Seeding, Paused,
  Completed), hidden zero speeds, ratio (`×…`) in the right column, extended columns
  (size, time/ratio, peers/seeds) on wide windows, inline version in header, and consistent sort controls.
- **Three-level file priorities**: Skip / Normal / High per file, with dedicated menus and icons in the inspector.
- **Actionable toasts**: addition → "Open Folder", completion → "Reveal in Finder"; remain visible for 7 s and dismiss upon action.
- **Non-blocking launch**: libtorrent session is initialized on `sessionQueue`, with loading placeholder and persistent error view with "Retry".
- **Keyboard navigation**: `↑`/`↓` navigate list selection and scroll the selected row into view.
- **Responsive status bar**: compact layout below 1120 pt; speed limits are shown in KB/s as typed and speeds no longer wrap.
- **Accessibility**: VoiceOver labels on icon buttons and "Reduce Motion" honored by all animations (selection, hover, toasts, modals, filters, sidebar, buttons).
- **Diagnostics**: disabled UPnP/NAT-PMP state (by user choice or active proxy) is distinguished from mapping errors, eliminating false alarms.

#### Fixes
- **SOCKS5 authentication (RFC 1929)**: when the **Username** field is populated, the bridge configures
  libtorrent with `socks5_pw` type, ensuring credentials are sent. Without username, it defaults to `socks5`.
  Actual status is exposed in the snapshot (`proxy.auth`) and in Network Diagnostics as an `RFC 1929` badge.
- **UPnP/NAT-PMP leak prevention with active proxy**: port, limits, DHT, or interface updates no longer
  re-enable router mapping (`vt_apply_settings_ex` forces mapping off while proxy is active).
- **SOCKS5 errors**: proxy alerts reported by libtorrent are no longer cleared by the TCP reachability probe;
  the badge also reflects handshake errors.
- **Proxy probe**: replaced `Darwin.select`/`fd_set` with `poll`, removing the `FD_SETSIZE` limit and out-of-bounds write risks.
- **UI**: contrast of secondary text and borders in light theme, ETA "—" for seeding torrents, filter counters always visible, limits shown in KB/s as typed, sparkline hidden when traffic is zero.

#### Robustness
- **Opening files from Finder**: AppDelegate waits (up to 5 s) for session readiness before consuming `.torrent`/magnet files, preventing drops during asynchronous launch.
- **Toast deduplication**: addition errors are no longer shown twice (synchronous return + `alert_error`).
- **Modals**: `⌘O` and `⌘F` are ignored while a modal is open; the underlying view is disabled so focus cannot escape the modal.

#### Security
- **Proxy password in Keychain**: SOCKS5 password is no longer saved in plaintext in `UserDefaults`;
  it is migrated to the Keychain on first launch (removed from defaults only after successful write) and debounced when edited in Settings.

### Italiano
#### Novità
- **Impostazioni a sidebar**: rail verticale con Cartelle, Prestazioni, Rete, Proxy SOCKS5,
  Comportamento, Aspetto, Informazioni; ogni sezione ha il proprio pannello e il proprio
  scroll, quindi Proxy e le sezioni finali non restano più nascoste sotto la piega.
- **Inspector ridimensionabile**: maniglia di trascinamento tra lista e dettagli (320–520 pt),
  cursore di resize e azione regolabile per VoiceOver.
- **Lista torrent rinnovata**: pill di stato per riga (Metadati, Download, Seed, In pausa,
  Completato), velocità a zero nascoste, rapporto (`×…`) nella colonna di destra, colonne
  estese (dimensione, tempo/rapporto, peer/seed) sulle finestre larghe, versione inline
  nell'header e controllo di ordinamento coerente.
- **Priorità file a tre livelli**: Skip / Normale / Alta per singolo file, con menu e icone
  dedicate nell'inspector.
- **Toast azionabili**: aggiunta → “Apri cartella”, completamento → “Mostra nel Finder”;
  restano visibili 7 s e si chiudono dopo l'azione.
- **Avvio non bloccante**: la sessione libtorrent viene creata su `sessionQueue`, con
  placeholder di caricamento e vista di errore persistente con “Riprova”.
- **Navigazione da tastiera**: `↑`/`↓` spostano la selezione nella lista e portano la riga
  selezionata in vista.
- **Barra di stato responsive**: layout compatto sotto 1120 pt; i limiti sono mostrati in
  KB/s come digitati e le velocità non vanno più a capo.
- **Accessibilità**: etichette VoiceOver sui pulsanti a icona e “Riduci movimento” rispettato
  da tutte le animazioni (selezione, hover, toast, modali, filtri, sidebar, pulsanti).
- **Diagnostica**: lo stato UPnP/NAT-PMP disattivato (per scelta o per proxy) è distinto
  dall'errore di mapping, senza falsi allarmi.

#### Corretto
- **Autenticazione SOCKS5 (RFC 1929)**: con il campo **Utente** compilato il bridge configura
  libtorrent con il tipo `socks5_pw`, quindi le credenziali vengono realmente inviate. Senza
  username resta `socks5`. Lo stato effettivo è esposto nello snapshot (`proxy.auth`) e nella
  Diagnostica rete come badge `RFC 1929`.
- **Anti-leak UPnP/NAT-PMP con proxy attivo**: un aggiornamento di porta, limiti, DHT o
  interfaccia non riattiva più la mappatura sul router (`vt_apply_settings_ex` forza la
  disattivazione finché il proxy è attivo).
- **Errori SOCKS5**: gli alert del proxy riportati da libtorrent non vengono più cancellati
  dalla sonda TCP di raggiungibilità; il badge riflette anche gli errori di handshake.
- **Sonda proxy**: `Darwin.select`/`fd_set` sostituiti da `poll`, eliminando il limite
  `FD_SETSIZE` e il rischio di scritture fuori bounds.
- **UI**: contrasto di testi secondari e bordi nel tema chiaro, ETA “—” per i torrent in seed,
  contatori dei filtri sempre visibili, limite mostrato in KB/s come digitato, sparkline
  nascosta quando il traffico è zero.

#### Robustezza
- **Apertura file da Finder**: l'AppDelegate attende (max 5 s) che la sessione sia pronta
  prima di consumare i `.torrent`/magnet, evitando di perderli durante l'avvio asincrono.
- **Deduplica dei toast**: un errore di aggiunta non viene più mostrato due volte (ritorno
  sincrono + `alert_error`).
- **Modali**: `⌘O` e `⌘F` sono ignorati mentre una modale è aperta; la vista sottostante è
  disabilitata, così il focus non esce dalla modale.

#### Sicurezza
- **Password proxy nel Portachiavi**: la password SOCKS5 non è più salvata in chiaro in
  `UserDefaults`; viene migrata al Keychain al primo avvio (rimossa solo dopo una scrittura
  riuscita) e salvata con debounce dal pannello Impostazioni.

## [1.8.3] — 2026-11-08

### English
#### Diagnostics & UX
- **Automatic SOCKS5 green badge restoration on proxy restart**: when Tor or the SOCKS5
  proxy is restarted following an outage, the active TCP probe immediately clears both the
  recorded error in Swift and the error state in the C++ bridge (`vt_clear_proxy_error`).
  The badge reverts to mint green instantly without remaining frozen in the previous poll's error state.

### Italiano
#### Diagnostica e UX
- **Ripristino automatico badge SOCKS5 verde al riavvio del proxy**: quando Tor o il
  proxy SOCKS5 vengono riaccesi dopo un'interruzione, la sonda TCP attiva pulisce
  immediatamente sia l'errore registrato in Swift sia lo stato d'errore nel bridge
  C++ (`vt_clear_proxy_error`). Il badge torna verde menta all'istante senza
  rimanere congelato sullo stato d'errore del poll precedente.

## [1.8.2] — 2026-11-07

### English
#### Diagnostics & UX
- **Active SOCKS5 proxy health check**: added periodic asynchronous TCP reachability checks
  to the configured proxy server (e.g. Tor on `127.0.0.1:9050`).
  If the proxy is shut down or unresponsive, the `SOCKS5` badge in the status bar and the
  card in `NetworkDiagnosticsView` immediately turn coral/warning with the corresponding
  error message, reverting to green as soon as the proxy resumes operation.

### Italiano
#### Diagnostica e UX
- **Health-check attivo del proxy SOCKS5**: aggiunto un controllo TCP asincrono e
  periodico verso il server/proxy configurato (ad es. Tor su `127.0.0.1:9050`).
  Se il proxy viene spento o non risponde, il badge `SOCKS5` nella barra di stato
  e la card in `NetworkDiagnosticsView` diventano immediatamente corallo/avviso
  con il messaggio di errore, tornando verdi appena il proxy riprende a funzionare.

## [1.8.1] — 2026-11-07

### English
#### Security & UX
- **Strict Kill-Switch with `anonymous_mode`**: when the SOCKS5 proxy is active, libtorrent
  enables `anonymous_mode = true`. If the SOCKS5 server (or Tor) drops or is offline, all
  existing and future connections are terminated immediately without falling back to plaintext
  connections (total fail-closed behavior).
- **Proxy warning badge and diagnostics**: captured `lt::socks5_alert` in the C++ bridge;
  if the proxy is unreachable or rejects connections, the `SOCKS5` badge in the status bar
  turns coral (`Theme.coral`) with an alert icon and explicit tooltip. The card in
  `NetworkDiagnosticsView` also reflects the connection error state.

### Italiano
#### Sicurezza e UX
- **Kill-Switch rigoroso con `anonymous_mode`**: quando il proxy SOCKS5 è attivo,
  libtorrent imposta `anonymous_mode = true`. Se il server SOCKS5 (o Tor) cade o
  è spento, qualsiasi connessione esistente o futura viene troncata all'istante
  senza fallback sulla connessione in chiaro (fail-closed totale).
- **Badge di warning e diagnostica proxy**: catturato `lt::socks5_alert` nel
  bridge C++; se il proxy è irraggiungibile o rifiuta le connessioni, il badge
  `SOCKS5` nella barra di stato diventa corallo (`Theme.coral`) con icona di
  avviso e tooltip esplicito. Anche la card in `NetworkDiagnosticsView` mostra lo
  stato d'errore di connessione.

## [1.8.0] — 2026-11-07

### English
Privacy & anonymity release: comprehensive SOCKS5 proxy support (Tor, VPN proxies, SSH tunnels).

#### Features
- **SOCKS5 Proxy**: new option in Network Settings to route all torrent traffic through a SOCKS5
  proxy (with optional RFC 1929 authentication support).
- **Anti-Leak / Fail-Closed**: libtorrent routes all tracker connections, peer connections, and hostname
  resolutions through the configured proxy (`proxy_hostnames`, `proxy_tracker_connections`, `proxy_peer_connections`).
  UPnP and NAT-PMP are automatically disabled to prevent router local IP leaks.
- **Diagnostics and StatusBar**: proxy status display in `NetworkDiagnosticsView` and SOCKS5 indicator in `StatusBarView`.

#### C++ Bridge
- New `vt_apply_proxy_settings` API dynamically configuring libtorrent proxy settings.
- Proxy state (`enabled`, `type`, `hostname`, `port`) included in the JSON snapshot.

#### Tests
- SOCKS5 configuration tests in `CTorrentBridgeTests`.
- Live integration test `SOCKS5 Proxy live: routing fail-closed con proxy non raggiungibile`
  in `TorrentIntegrationTests`. Automated test suite: 63/63 passed.

### Italiano
Release privacy & anonimato: supporto completo per proxy SOCKS5 (Tor, VPN proxy, tunnel SSH).

#### Novità
- **Proxy SOCKS5**: nuova opzione nelle impostazioni di rete per instradare tutto il
  traffico torrent verso un proxy SOCKS5 (con supporto opzionale all'autenticazione RFC 1929).
- **Anti-Leak / Fail-Closed**: libtorrent instrada tutte le connessioni verso tracker, peer
  e risoluzione degli hostname attraverso il proxy configurato (`proxy_hostnames`,
  `proxy_tracker_connections`, `proxy_peer_connections`). UPnP e NAT-PMP vengono
  automaticamente disabilitati per prevenire leak dell'IP locale del router.
- **Diagnostica e StatusBar**: visualizzazione dello stato proxy in `NetworkDiagnosticsView`
  e indicatore SOCKS5 nella `StatusBarView`.

#### Bridge C++
- Nuova API `vt_apply_proxy_settings` che configura a caldo il proxy libtorrent.
- Inclusione dello stato proxy (`enabled`, `type`, `hostname`, `port`) nello snapshot JSON.

#### Test
- Test di configurazione SOCKS5 in `CTorrentBridgeTests`.
- Test d'integrazione live `SOCKS5 Proxy live: routing fail-closed con proxy non raggiungibile`
  in `TorrentIntegrationTests`. Suite automatica: 63/63 test superati.

## [1.7.0] — 2026-11-06

### English
Architectural release: complete modularization of `TorrentEngine` and live regression tests on network binding and kill-switch.

#### Architecture & Maintenance
- **`TorrentEngine` modularization**: split the monolithic file into four specialized files without altering concurrency guarantees or `sessionQueue` semantics:
  - `Preferences.swift`: keys, defaults, preferences validation, and session configuration;
  - `TorrentEngine.swift`: `@Published` reactive state, session lifecycle, and serial queue primitives;
  - `TorrentEngine+Polling.swift`: polling loop management, `PollState`, snapshots, and detail loading;
  - `TorrentEngine+Actions.swift`: user commands, file management, and applied preferences.

#### Tests
- **WireGuard binding live test**: new integration test verifying runtime fail-closed behavior (no data leaks) upon tunnel interface shutdown and subsequent deterministic download resumption upon address restoration.
- **Dynamic `bindAddress` test**: verified dynamic switching of listening address in `EngineTests` with `listenError` handling and automatic recovery.
- Automated test suite: 61/61 passed.

### Italiano
Release architetturale: modularizzazione completa di `TorrentEngine` e test di
regressione live sul binding di rete e kill-switch.

#### Architettura e Manutenzione
- **Modularizzazione di `TorrentEngine`**: diviso il file monolitico in quattro
  file specializzati senza alterare la concorrenza né le garanzie di `sessionQueue`:
  - `Preferences.swift`: chiavi, default, validazione preferenze e configurazione di sessione;
  - `TorrentEngine.swift`: stato reattivo `@Published`, ciclo vitale della sessione e primitive di coda seriale;
  - `TorrentEngine+Polling.swift`: gestione del loop di polling, `PollState`, snapshot e caricamento dettagli;
  - `TorrentEngine+Actions.swift`: comandi utente, gestione file e preferenze applicate.

#### Test
- **Test live sul binding WireGuard**: nuovo test d'integrazione che verifica a caldo
  il comportamento fail-closed (nessun leak di dati) alla caduta dell'interfaccia tunnel
  e la successiva ripresa deterministica del download al ripristino dell'indirizzo.
- **Test dinamico `bindAddress`**: verifica della commutazione a caldo dell'indirizzo di
  ascolto in `EngineTests` con gestione di `listenError` e ripristino automatico.
- Suite automatica: 61/61 test superati.

## [1.6.2] — 2026-11-05

### English
#### Fixes
- **Port and counter formatting**: removed thousands grouping separators from `IP:port`
  in the Network Diagnostics panel (`Text(verbatim:)` on `"\(publicIP):\(testPort)"`, which
  under Italian locale displayed e.g. `89.168.20.17:51.413` instead of `89.168.20.17:51413`)
  and from numeric counter badges.

### Italiano
#### Correzioni
- **Formattazione porta e contatori**: rimosso il separatore delle migliaia da
  `IP:porta` nel pannello Diagnostica rete (`Text(verbatim:)` su
  `"\(publicIP):\(testPort)"`, che con localizzazione italiana mostrava es.
  `89.168.20.17:51.413` invece di `89.168.20.17:51413`) e dai badge numerici di
  conteggio.

## [1.6.1] — 2026-11-04

### English
Responsiveness release: instant application termination.

#### Performance
- **Instant window dismissal**: `applicationShouldTerminate` hides windows immediately (`orderOut`)
  upon receiving `Cmd-Q`, while resume saving and engine shutdown continue in the background.
- **Exit tracker timeout**: libtorrent `stop_tracker_timeout` reduced from 5 s to 1 s to prevent
  slow or unreachable trackers from hanging process shutdown.
- **Resume saving in `vt_session_destroy`**: replaced fixed polling (`sleep_for(40ms)`) with reactive
  `wait_for_alert` and skipped regenerating resume data already updated on disk (`!need_save_resume_data()`).

### Italiano
Release di reattività: chiusura dell'applicazione istantanea.

#### Prestazioni
- **Chiusura finestra immediata**: `applicationShouldTerminate` nasconde subito
  le finestre (`orderOut`) all'invio di `Cmd-Q`, mentre il salvataggio del
  resume e l'arresto del motore proseguono in background.
- **Timeout tracker in uscita**: `stop_tracker_timeout` di libtorrent ridotto da
  5 s a 1 s per evitare che tracker lenti o irraggiungibili trattengano il
  processo alla chiusura.
- **Salvataggio resume in `vt_session_destroy`**: sostituito il polling fisso
  (`sleep_for(40ms)`) con `wait_for_alert` reattivo e saltata la rigenerazione
  dei resume già aggiornati su disco (`!need_save_resume_data()`).

## [1.6.0] — 2026-11-04

### English
Feature and concurrency release: reversible sorting in filter bar, quick "Select All / None" file selection in details, and fully asynchronous user operations on session queue.

#### Features
- **Reversible sorting**: dedicated button in filter bar reverses ascending/descending order for all criteria (Recent, Name, Size, Progress, Speed); reselecting active menu item also toggles order direction.
- **Quick file selection ("Select All / None")**: multi-file torrent details panel displays a toolbar with selected file counts and `Select All` / `Select None` buttons, backed by an atomic bulk call in the C++ bridge (`vt_set_all_file_priorities` / `prioritize_files`).

#### Performance & Concurrency
- **Asynchronous operations on `sessionQueue`**: `pause`, `resume`, `reannounce`, `toggleSequential`, `remove`, `setFilePriority`, `setAllFilePriorities`, `copyMagnet`, and `applySettings` are queued asynchronously on `sessionQueue` (`enqueueSessionOperation`) with atomic `vt_last_error` retrieval, preventing synchronous waits on `@MainActor` while polls are inflight.

#### Tests
- Extended `ModelsTests` (reverse sorting across all criteria) and `EngineTests` (bulk file priorities and asynchronous commands). Suite 60/60 passed; 221 aligned localized keys (IT/EN).

### Italiano
Release funzionale e di concorrenza: ordinamento invertibile nella barra filtri,
selezione rapida "Tutti / Nessuno" dei file nei dettagli e operazioni utente
completamente asincrone sulla coda di sessione.

#### Novità
- **Ordinamento invertibile**: nella barra filtri un pulsante dedicato inverte
  l'ordine crescente/decrescente per tutti i criteri (Recenti, Nome, Dimensione,
  Progresso, Velocità); anche riselezionare la voce attiva nel menu inverte la
  direzione.
- **Selezione rapida file ("Tutti / Nessuno")**: nel pannello dettagli dei
  torrent multi-file compare una barra con il conteggio dei file selezionati e i
  pulsanti `Tutti` e `Nessuno`, supportati da una chiamata bulk atomica nel
  bridge C++ (`vt_set_all_file_priorities` / `prioritize_files`).

#### Prestazioni e Concorrenza
- **Operazioni asincrone su `sessionQueue`**: `pause`, `resume`, `reannounce`,
  `toggleSequential`, `remove`, `setFilePriority`, `setAllFilePriorities`,
  `copyMagnet` e `applySettings` vengono accodate in modo asincrono su
  `sessionQueue` (`enqueueSessionOperation`) con lettura atomica di
  `vt_last_error`, evitando qualsiasi attesa sincrona sul `@MainActor` mentre un
  poll è in volo.

#### Test
- Estesi `ModelsTests` (ordinamento invertito per tutti i criteri) ed
  `EngineTests` (priorità file bulk e comandi asincroni). Suite 60/60; 221 chiavi
  localizzate allineate (IT/EN).

## [1.5.9] — 2026-11-04

### English
Polish release: sparkline decay to zero following transfer completion, unified RFC 3629 UTF-8 validator and `getifaddrs`, comprehensive bridge validation error mapping, and consistent UI dividers.

#### Fixes
- **Idle sparkline**: when transfers end and speeds drop to `0 B/s`, history continues appending zero samples until the curve flattens to zero before skipping idle polls, preventing the status bar graph from remaining frozen on the last wave.
- **Localized errors**: mapped C++ bridge validation messages (`exceeds maximum size`, `not a regular file`, `cannot stat`, `Invalid parameters`, invalid or unwritable destination folder) in `TorrentEngine.localizedError(_:)` to Italian and English localized keys.

#### Maintenance
- **UTF-8 / C++ Detail**: unified RFC 3629 state machine into `utf8_sequence_length`, shared between `is_valid_utf8` and `json_escape`; in `vt_detail_json` the `metadata` flag is retrieved directly from `handle.torrent_file()` without an extra `handle.status()` call.
- **Network interfaces**: `LocalNetwork.primaryIPv4Address()` reuses `ipv4Interfaces()`, eliminating the secondary `getifaddrs`/`getnameinfo` loop.
- **Engine & UI**: `toast` made `private(set)`, removed unreachable `deinit` in `TorrentEngine`, and replaced remaining 1 px manual dividers with `Hairline(palette:)` in `InspectorView` and `StatusBarView`.

#### Tests
- New test in `EngineTests` verifying zero decay in `downloadHistory` after traffic ceases and subsequent suspension of idle updates. Suite 60/60 passed.

### Italiano
Release di rifinitura: decay della sparkline a zero dopo un trasferimento,
unificazione del validatore UTF-8 RFC 3629 e di `getifaddrs`, mappatura completa
degli errori di validazione del bridge e uniformità dei divisori UI.

#### Correzioni
- **Sparkline in idle**: quando un trasferimento termina e le velocità scendono a
  `0 B/s`, la history continua ad aggiungere campioni nulli finché la curva non
  si appiattisce a zero prima di attivare lo skip dell'idle poll, evitando che il
  grafico nella barra di stato resti congelato sull'ultima onda.
- **Errori localizzati**: mappati in `TorrentEngine.localizedError(_:)` i messaggi
  di validazione del bridge C++ (`exceeds maximum size`, `not a regular file`,
  `cannot stat`, `Parametri non validi`, cartella di destinazione non valida o non
  scrivibile) sulle chiavi localizzate in italiano e inglese.

#### Manutenzione
- **UTF-8 / Dettaglio C++**: unificata la macchina a stati RFC 3629 in
  `utf8_sequence_length`, condivisa tra `is_valid_utf8` e `json_escape`; in
  `vt_detail_json` il flag `metadata` viene ricavato direttamente da
  `handle.torrent_file()` senza una seconda chiamata a `handle.status()`.
- **Interfacce di rete**: `LocalNetwork.primaryIPv4Address()` riutilizza
  `ipv4Interfaces()` eliminando il secondo loop `getifaddrs`/`getnameinfo`.
- **Engine e UI**: `toast` reso `private(set)`, rimosso il `deinit` irraggiungibile
  in `TorrentEngine` e sostituiti gli ultimi divisori manuali da 1 px con
  `Hairline(palette:)` in `InspectorView` e `StatusBarView`.

#### Test
- Nuovo test in `EngineTests` che verifica lo scorrimento a zero di
  `downloadHistory` dopo il termine del traffico e il successivo arresto delle
  pubblicazioni in idle. Suite 60/60.

## [1.5.8] — 2026-11-04

### English
Reliability release: multiple shutdown completions, diagnostic session creation errors, encoded `request_id`, and DMG without deprecation warnings.

#### Fixes
- **Shutdown**: all completion handlers requested during shutdown are queued and invoked; a secondary request no longer overwrites the first during PEX session restarts.
- **Session creation**: `vt_session_create_full` returns error messages to the caller; directory creation uses `std::error_code` and file system errors (including `FileManager` errors) route to toast notifications instead of being reduced to "engine unavailable".
- **Port diagnostics**: `request_id` from check-host.net is URL-path-encoded as a single path segment, preventing special characters from distorting request URLs.
- **Localization**: torrent removal dialog and network diagnostics text explicitly use `L()`; keys were already present in both languages.

#### Tests
- New tests covering concurrent completions during PEX restart, session creation failure with invalid paths, and `request_id` encoding. Suite 60/60 passed.

#### Tools
- **DMG without warnings**: `Scripts/make-dmg.sh` uses `diskutil image create/attach` and `diskutil eject` when available (macOS 26+), eliminating `hdiutil` deprecation warnings; macOS 15 runners retain fallback to `hdiutil`.

### Italiano
Release di affidabilità: completion di shutdown multiple, errori di creazione sessione
diagnostici, `request_id` codificato e DMG senza warning di deprecazione.

#### Correzioni
- **Shutdown**: tutte le `completion` richieste durante lo shutdown vengono accodate e
  chiamate; una seconda richiesta non sovrascrive più la prima mentre è in corso un
  riavvio della sessione per PEX.
- **Creazione sessione**: `vt_session_create_full` espone un messaggio d'errore al
  chiamante; la creazione delle directory usa `std::error_code` e gli errori del file
  system (inclusi quelli di `FileManager`) arrivano al toast invece di essere ridotti a
  "motore non disponibile".
- **Diagnostica porta**: il `request_id` di check-host.net viene codificato come singolo
  segmento di path, quindi caratteri speciali non possono alterare l'URL.
- **Localizzazione**: il dialogo di rimozione del torrent e il testo della diagnostica
  di rete usano esplicitamente `L()`; le chiavi erano già presenti in entrambe le lingue.

#### Test
- Nuovi test per completion concorrenti durante il riavvio PEX, errore di creazione
  sessione con percorso non valido e codifica del `request_id`. Suite 60/60.

#### Strumenti
- **DMG senza warning**: `Scripts/make-dmg.sh` usa `diskutil image create/attach` e
  `diskutil eject` quando disponibili (macOS 26+), eliminando i warning di deprecazione
  di `hdiutil`; sulle runner macOS 15 resta il fallback a `hdiutil`.

## [1.5.7] — 2026-11-03

### English
Robustness release: strict UTF-8 validation in bridge, zero-wait shutdown, and off-main-actor detail loading.

#### Fixes
- **UTF-8 / JSON**: `json_escape` validates RFC 3629 and replaces non-compliant bytes or sequences with `�`; exported `vt_json_escape` and `vt_is_valid_utf8`.
- **Shutdown**: a `save_resume_data_failed_alert` with valid handle but unrequested id no longer decrements `pending`; prevents prematurely releasing another torrent's slot and exiting before save completion. Invalid handles remain tolerated to avoid hanging the final 3-second timeout.
- **Detail loading**: `loadDetail` uses `sessionQueue.async` and no longer blocks `MainActor`; `pollNowForTesting` preserves deterministic synchronous execution.

#### Tests
- New UTF-8 test covering ASCII, emoji, 2/3/4-byte overlong sequences, surrogates, values beyond U+10FFFF, isolated continuation bytes, and truncated sequences.
- `EngineTests` wait for asynchronous detail updates using `waitUntil`. Suite 58/58 passed.

### Italiano
Release di robustezza: validazione UTF-8 rigorosa nel bridge, shutdown senza attese
inutili e caricamento del dettaglio fuori dal main actor.

#### Correzioni
- **UTF-8 / JSON**: `json_escape` valida RFC 3629 e sostituisce byte o sequenze non
  conformi con `�`; esportate `vt_json_escape` e `vt_is_valid_utf8`.
- **Shutdown**: un `save_resume_data_failed_alert` con handle valido ma id non richiesto
  non decrementa più `pending`; evita di liberare lo slot di un altro torrent e di
  uscire prima del salvataggio. Gli handle invalidi restano perdonati per non bloccare
  i 3 secondi finali.
- **Dettaglio**: `loadDetail` usa `sessionQueue.async` e non blocca più il MainActor;
  `pollNowForTesting` mantiene il percorso sincrono deterministico.

#### Test
- Nuovo test UTF-8 con ASCII, emoji, overlong 2/3/4 byte, surrogati, valori oltre
  U+10FFFF, continuation isolate e sequenze troncate.
- `EngineTests` attendono il dettaglio asincrono con `waitUntil`. Suite 58/58.

## [1.5.6] — 2026-11-03

### English
Bugfix release: restores unknown ETA sentinel, previously zeroed out by JSON clamping in 1.5.4. No changes to core features; suite advances to 57 tests.

#### Fixes
- **Unknown ETA**: `Torrent.init(from:)` no longer clamps `eta` to zero. The bridge emits
  `-1` when ETA cannot be computed (paused torrents, metadata retrieval, checking, or zero payload rate);
  clamping to zero caused the inspector to display "Completed" under "Time Remaining" for unfinished torrents.
  The sentinel remains `-1` (values below are mapped to `-1`) and the UI correctly displays "—".

#### Tests
- New test "Snapshot JSON Decoding: unknown ETA preserves -1": decodes a paused torrent and one without metadata, verifying that `eta` remains `-1` and `Fmt.eta` yields "—". Suite 57/57 passed.

### Italiano
Release di correzione: ripristina il sentinella dell'ETA sconosciuta, azzerato dal clamp
JSON introdotto nella 1.5.4. Nessuna modifica alle funzioni principali; la suite passa a
57 test.

#### Correzioni
- **ETA sconosciuta**: `Torrent.init(from:)` non clampa più `eta` a zero. Il bridge emette
  `-1` quando l'ETA non è calcolabile (torrent in pausa, in recupero metadati, in verifica
  o senza velocità di payload); con il clamp a zero l'inspector mostrava "Completato" in
  "Tempo rimasto" per torrent non finiti. Il sentinella resta `-1` (valori inferiori
  vengono riportati a `-1`) e la UI torna a mostrare "—".

#### Test
- Nuovo test "Snapshot JSON Decoding: ETA sconosciuta conserva -1": decodifica un torrent
  in pausa e uno senza metadati, verifica che `eta` resti `-1` e che `Fmt.eta` restituisca
  "—". Suite 57/57.

## [1.5.5] — 2026-11-03

### English
#### Fixes
- **Asynchronous errors**: `last_error` remains reserved for synchronous operations;
  `add_torrent`/`torrent_error` use `last_alert_error`, exposed in snapshot as `alert_error`
  and displayed once by the UI without overwriting current error state.
- **Paste magnet**: if clipboard does not contain a magnet link, only the add dialog opens without redundant error toast.
- **Configuration**: preference validation executes once on launch; `currentConfiguration()` only reads.
  Settings are applied only when modified, and save path is touched only when changed.
- **Paths**: Swift utilizes `vt_normalize_save_path`, matching C++ engine normalization (trim, `~`, file/`.torrent`, fallback).

#### Performance
- **Torrent list**: exclusive category is computed once per torrent; filtering and counting remain single-pass.
- **Details**: file progress uses libtorrent piece granularity (`piece_granularity`), lighter than per-block estimates.
- **Idle polling**: state publication is skipped when `PollState` is unchanged and details refresh every 15 polls instead of every 3; history uses a single helper.

#### Maintenance
- **Build**: `--show-bin-path` is queried after the single build step, avoiding a second compilation pass.
- **C++ bridge**: single macro for the catch/`last_error` contract.
- **Scripts**: shared `macho_dependencies` and `macho_rpaths` in `Scripts/lib/macho.sh`, used by `build.sh`, `build-deps.sh`, and `verify-bundle.sh`.
- **CI**: dependency cache key includes `Scripts/app.env` and `Scripts/lib/macho.sh`.
- **UI**: `Typography` scale and replacement of 89 repeated hardcoded fonts; verified demo screenshots for Settings and Diagnostics.

### Italiano
#### Correzioni
- **Errori asincroni**: `last_error` resta riservato alle operazioni sincrone;
  `add_torrent`/`torrent_error` usano `last_alert_error`, esposto dallo snapshot come
  `alert_error` e mostrato una volta dalla UI, senza sovrascrivere l'errore corrente.
- **Incolla magnet**: se gli appunti non contengono un magnet, si apre solo la finestra
  di aggiunta; niente toast ridondante.
- **Configurazione**: la validazione delle preferenze avviene una volta all'avvio;
  `currentConfiguration()` legge soltanto. Le impostazioni vengono applicate solo se
  cambiate e il percorso di salvataggio viene toccato solo quando cambia.
- **Percorsi**: Swift usa `vt_normalize_save_path`, la stessa normalizzazione C++ del
  motore (trim, `~`, file/`.torrent`, fallback).

#### Prestazioni
- **Lista torrent**: la categoria esclusiva viene calcolata una volta per torrent;
  filtro e conteggi restano in una sola passata.
- **Dettaglio**: il progresso dei file usa la granularità pezzo di libtorrent
  (`piece_granularity`), più economica delle stime per blocco.
- **Poll in idle**: la pubblicazione è saltata quando `PollState` non cambia e il
  dettaglio si aggiorna ogni 15 poll invece di ogni 3; la history usa un helper unico.

#### Manutenzione
- **Build**: `--show-bin-path` viene interrogato dopo l'unica compilazione, non come
  secondo build.
- **Bridge C++**: un'unica macro per il contratto catch/`last_error`.
- **Script**: `macho_dependencies` e `macho_rpaths` condivisi in `Scripts/lib/macho.sh`,
  usati da `build.sh`, `build-deps.sh` e `verify-bundle.sh`.
- **CI**: la chiave cache delle dipendenze include `Scripts/app.env` e
  `Scripts/lib/macho.sh`.
- **UI**: scala tipografica `Typography` e sostituzione di 89 font hardcoded ripetuti;
  screenshot demo di Impostazioni e Diagnostica verificati.

## [1.5.4] — 2026-11-02

### English
#### Security
- **Preferences**: `validateAllPreferences()` verifies port, speed limits, bind address,
  appearance, and download path on launch. Corrupted plists or migration bugs leaving out-of-range
  values are reset to defaults before the engine reads them, preventing broken configurations from launching the session.
- **JSON decoding**: `Torrent.init(from:)` clamps `progress` to [0,1] and counters to non-negative values
  before reaching the UI and sorting pipeline.
- **UTF-8**: `is_valid_utf8` validates strings prior to `json_escape`, preventing undecodable JSON in Swift.
- **Tests**: test coverage for preferences validation on startup.

### Italiano
#### Sicurezza
- **Preferenze**: `validateAllPreferences()` controlla all'avvio porta, limiti di
  velocità, bind address, aspetto e percorso di download. Un plist corrotto o un
  bug di migrazione che lascia un valore fuori range viene ripristinato alla
  default prima che l'engine lo legga, evitando che una configurazione rotta
  avvii la sessione.
- **Decodifica JSON**: `Torrent.init(from:)` clampa `progress` in [0,1] e i
  contatori a valori non negativi prima che raggiungano la UI e la pipeline di
  ordinamento.
- **UTF-8**: `is_valid_utf8` valida le stringhe prima di `json_escape`, evitando
  JSON non decodificabile da Swift.
- **Test**: copertura della validazione delle preferenze all'avvio.

## [1.5.3] — 2026-11-02

### English
#### Security
- **Bind address**: `isValidIPv4` rejects `0.0.0.0`, loopback (`127.x`), link-local (`169.254.x`),
  shortened forms (`192.168.1`), and leading zeros (`192.168.001.001`): only canonical literal addresses bind the engine.
- **Magnet**: `vt_add_magnet` rejects magnet URIs exceeding 8 KiB before passing to libtorrent.
- **Torrent files**: `vt_add_torrent_file` canonicalizes paths, verifies regular file status, and caps size at 10 MiB before loading.

### Italiano
#### Sicurezza
- **Bind address**: `isValidIPv4` rifiuta ora `0.0.0.0`, loopback (`127.x`),
  link-local (`169.254.x`), forme corte (`192.168.1`) e leading zeros
  (`192.168.001.001`): solo indirizzi letterali e canonici vincolano l'engine.
- **Magnet**: `vt_add_magnet` rifiuta URI magnet superiori a 8 KiB prima di
  passarli a libtorrent.
- **File torrent**: `vt_add_torrent_file` canonicalizza il percorso, verifica
  che sia un file regolare e ne cappa la dimensione a 10 MiB prima del caricamento.

## [1.5.2] — 2026-11-02

### English
#### Security
- **vt_control**: the `action` string incoming from the Swift layer is mapped to an
  `enum class ControlAction` (explicit allowlist) and handled via exhaustive `switch`.
  Any unrecognized action is rejected as `unknown`. Removed `if/else` chain vulnerable to command injection.

### Italiano
#### Sicurezza
- **vt_control**: la stringa `action` in arrivo dal layer Swift viene mappata a un
  `enum class ControlAction` (allowlist esplicita) e gestita tramite `switch`
  esaurivo. Ogni stringa non riconosciuta viene rifiutata come `unknown`. Rimossa
  la catena `if/else` vulnerabile a command injection.

## [1.5.1] — 2026-11-02

### English
#### Fixes
- **Network**: `LocalNetwork` applies identical exclusion rules (loopback and link-local `169.254.x.x`)
  both to binding selection and diagnostics, ensuring unusable addresses never leak into either list.
- **Engine**: `lastAppliedPollID` counter resets when sessions are recreated (e.g. on PEX toggles),
  keeping stale poll guards effective rather than relying on global monotonic counters.
- **Bridge**: `find_handle` resolves SHA-1 ids in O(1) via `session::find_torrent` instead of iterating
  over all torrents and formatting hex strings; V2 hashes (64 hex characters) use general lookup.
- **Bridge**: `removed_ids` maintains an `unordered_set` alongside the deque, ensuring O(1) membership checks and removals.

#### Deduplication
- **UI**: `SegmentedPicker` is now a generic component under `Sources/VertexKit/Design/SegmentedPicker.swift`,
  reused across the three views where it was previously duplicated (InspectorView, SettingsSheet, AddTorrentSheet).
- **Preferences**: `currentConfiguration()` writes to `UserDefaults` only when normalization actually alters values, not on every call.
- **State**: libtorrent codes `1`/`2`/`7` are replaced by `LibtorrentStateCode` enum in `Models.swift`, utilized in both `Torrent.phase` and completion toasts.

#### Performance
- **Idle polling**: `PollState` conforms to `Equatable`; polling skips publication when payload is identical to prior state; chart history stops appending during idle.
- **Settings**: `vt_set_default_save_path` is called only when download folder changes, avoiding redundant `create_directories` + `access(W_OK)` syscalls on unrelated field changes.

#### Documentation
- `HANDOFF.txt` §17 synchronized with technical debt state: 12 entries marked resolved or partially resolved.

#### Tests
- 55 tests, all passed.

### Italiano
#### Correzioni
- **Rete**: `LocalNetwork` applica la stessa regola di esclusione (loopback e
  link-local `169.254.x.x`) sia al menu di associazione sia alla diagnostica,
  così un indirizzo non usabile non può più filtrare in nessuna delle due liste.
- **Engine**: il contatore `lastAppliedPollID` viene azzerato quando la sessione
  viene ricreata (es. per il cambio di PEX), così la guardia dei poll obsoleti
  rimane significativa invece di contare sul fatto che il contatore sia monotono.
- **Bridge**: `find_handle` risolve un id SHA-1 in O(1) tramite `session::find_torrent`
  invece di scorrere tutti i torrent e allocare una stringa hex per ciascuno; i
  hash V2 (64 caratteri) scivolano nel percorso generale.
- **Bridge**: `removed_ids` mantiene un `unordered_set` accanto al deque, così i
  test di appartenenza e la rimozione sono O(1) invece di essere lineari.

#### Duplicazione
- **UI**: `SegmentedPicker` è ora un componente generico in
  `Sources/VertexKit/Design/SegmentedPicker.swift`, riutilizzato dalle tre viste
  che lo avevano duplicato (InspectorView, SettingsSheet, AddTorrentSheet).
- **Preferenze**: `currentConfiguration()` scrive su `UserDefaults` solo quando la
  normalizzazione modifica effettivamente il valore, non a ogni chiamata.
- **Stato**: i codici libtorrent `1`/`2`/`7` sono sostituiti dall'enum
  `LibtorrentStateCode` in `Models.swift`, usato sia in `Torrent.phase` sia nel
  toast di completamento.

#### Prestazioni
- **Poll in idle**: `PollState` è `Equatable` e il poll salta la pubblicazione
  quando il payload è identico a quello precedente; gli storici dei grafici
  si fermano in idle invece di appendere a ogni poll.
- **Impostazioni**: `vt_set_default_save_path` viene chiamato solo quando la
  cartella di download è cambiata, evitando un syscall `create_directories` +
  `access(W_OK)` a ogni debounce di un campo non correlato.

#### Documentazione
- `HANDOFF.txt` §17 sincronizzato con lo stato reale del debito tecnico: 12 voci
  segnate come risolte o parzialmente risolte dai punti precedenti.

#### Test
- 55 test, tutti superati.

## [1.5.0] — 2026-10-30

### English
#### Additions
- **Binding to local address**: new "Network Interface" setting binds the engine to a single IPv4 address,
  configuring both `listen_interfaces` and `outgoing_interfaces`. libtorrent drops incoming traffic on other interfaces,
  enabling client usage behind CGNAT with WireGuard tunnels and VPS port forwarding.
- Diagnostics: displays bound address and reports `listen_failed_alert` messages when binding fails (e.g. tunnel inactive).
  The client does not fall back to other interfaces.
- Bridge: `vt_session_create_full` and `vt_apply_settings_ex` accept `bind_address`; snapshot exposes `bind_address` and `listen_error`.
- Status bar: port icon switches to a shield badge when bound to an address.

#### Tests
- 55 tests, all passed: local address binding, unavailable address error handling, dynamic binding removal, preference normalization, and bound diagnostics rendering.

### Italiano
#### Aggiunte
- **Associazione a un indirizzo locale**: la nuova impostazione «Interfaccia di rete» vincola
  il motore a un solo indirizzo IPv4, impostando sia `listen_interfaces` sia
  `outgoing_interfaces`. libtorrent rifiuta il traffico in arrivo sulle altre interfacce,
  quindi il client resta utilizzabile dietro CGNAT con un tunnel WireGuard e il port
  forwarding su un VPS.
- Diagnostica: mostra l'indirizzo associato e, quando l'ascolto fallisce (per esempio perché
  il tunnel è spento), riporta il messaggio di `listen_failed_alert`. Il client non ripiega
  sulle altre interfacce.
- Bridge: `vt_session_create_full` e `vt_apply_settings_ex` accettano `bind_address`; lo
  snapshot espone `bind_address` e `listen_error`.
- Barra di stato: l'icona della porta diventa uno scudo quando il client è associato a un
  indirizzo.

#### Test
- 55 test, tutti superati: ascolto su un indirizzo locale, errore su un indirizzo non
  disponibile, rimozione dell'associazione a caldo, normalizzazione della preferenza e
  rendering della diagnostica associata.

## [1.4.0] — 2026-10-28

### English
#### Changes
- Exclusive list filters: each torrent belongs to a single category, with "Paused" taking precedence;
  a seeding torrent is no longer double-counted in "Completed".
- Diagnostics: `vt_set_file_priority` validates index and priority, `vt_apply_settings_ex` and priority catch-alls populate `last_error`, tracker statistics support V2.
- Deduplication: centralized magnet/.torrent input handling, drag-and-drop, picker panels, portmap state, path normalization, and modal chromes.
- Performance: all `vt_*` bridge calls route through a serial queue; polling no longer blocks MainActor and stale poll results are dropped.
- Cleanup: removed unused forward declarations, parameters, and plist keys; build hashes computed once; shared helpers for test stubs.
- Tests: load smoke test with 5,000 synthetic torrents and 100 consecutive polls.

### Italiano
#### Modifiche
- Filtri della lista esclusivi: ogni torrent ha una sola categoria, con "In pausa" che
  prevale; un torrent in seed non è più contato anche in "Completati".
- Diagnostica: `vt_set_file_priority` valida indice e priorità, `vt_apply_settings_ex` e il
  catch-all della priorità valorizzano `last_error`, le statistiche tracker usano anche V2.
- Duplicazione: input magnet/.torrent, drag&drop, pannelli di scelta, stato portmap,
  normalizzazione dei percorsi e chrome delle modali sono centralizzati.
- Performance: tutte le chiamate `vt_*` passano da una coda seriale; il poll non blocca più
  il main actor e i risultati obsoleti vengono ignorati.
- Pulizia: rimosse forward declaration, parametri e chiavi plist inutilizzati; hash di build
  calcolati una volta; helper condiviso per gli stub dei test.
- Test: smoke di carico con 5.000 torrent sintetici e 100 poll consecutivi.

## [1.3.9] — 2026-10-27

### English
Maintenance release focused on snapshot payload optimization and polling overhead. No changes to core features; automated test suite remains at 51 tests.

#### Maintenance
- Lighter snapshot: removed `state`, `files`, `total_download`, and `total_upload` fields never read by UI. State uses `state_code` and file count comes from details.
- Polling: removed `query_torrent_file` and per-torrent `torrent_file` locks; `find_handle` directly uses info hashes.
- Magnet: URI constructed from minimal `add_torrent_params` without serializing resume data.
- Resume: directory created once and recreated only if saving fails.
- UI: `DotGrid` caches paths by dimension; filtering and counters calculated in a single pass.
- Cleanup: removed unused parameters, unused callbacks, redundant `#if DEBUG` branches, and test warnings.
- Build: `build.sh` verifies `Info.plist` and `Scripts/app.env` declare matching minimum macOS versions.

### Italiano
Release di manutenzione focalizzata sul payload dello snapshot e sul costo del
polling. Nessuna modifica alle funzioni principali; la suite automatica resta a
51 test.

#### Manutenzione
- Snapshot più leggero: rimossi `state`, `files`, `total_download` e `total_upload`,
  campi mai letti dalla UI. Lo stato usa `state_code` e il conteggio dei file arriva
  dal dettaglio.
- Polling: rimossi `query_torrent_file` e il lock di `torrent_file` per torrent;
  `find_handle` usa direttamente gli info hash.
- Magnet: l'URI viene costruito da un `add_torrent_params` minimale, senza
  serializzare il resume data.
- Resume: la directory viene creata una volta e ricreata solo se il salvataggio
  fallisce.
- UI: `DotGrid` memorizza il percorso per dimensione; filtri e conteggi vengono
  calcolati in una sola passata.
- Pulizia: rimossi parametri e callback inutilizzati, rami `#if DEBUG` ridondanti
  e un warning nei test.
- Build: `build.sh` verifica che `Info.plist` e `Scripts/app.env` dichiarino la
  stessa versione minima di macOS.

## [1.3.8] — 2026-10-27

### English
Maintenance release: no changes to core features, but reduced duplication in UI state, C++ bridge, and build scripts. Automated suite advances to 51 tests.

#### Maintenance
- Single source of truth for preferences (`PrefDefault`) shared by defaults registration, `@AppStorage`, and theme.
- Unified UI state: torrent selection in engine, modals in single `ActiveModal`, polling snapshots in unified `PollState`, and single-pass filter counts.
- Debounced settings application with immediate flush on panel dismissal.
- Filtering, search, and sorting pipeline moved to models and covered by unit tests.
- C++ bridge: shared helpers for torrent addition, network settings, and port mapping reset; removed `vt_session_create`, `vt_session_create_ex`, and `vt_apply_settings` in favor of `vt_session_create_full` and `vt_apply_settings_ex`.
- Application parameters centralized in `Scripts/app.env` and consumed by build, DMG creation, bundle verification, and CI. New localization parity check in CI.
- Removed dead code and unused APIs; aligned README and fixtures.

#### Tests
- New `EngineTests` suite with isolated libtorrent sessions: magnet and file additions, selection and details, file priorities, pause/resume, commands on removed torrents, PEX session restart, and asynchronous shutdown.
- Targeted test for cleared detail view when torrent reading fails or stale responses arrive.
- New `PortReachabilityTests` suite with injected HTTP loader: open and closed ports, HTTP errors, invalid services, missing nodes, partial timeouts, resets, empty IP, non-HTTP responses, and malformed payloads.
- Headless rendering of critical SwiftUI views via `ImageRenderer`, extended to `RootView`, top bar and filters, empty states, no results, and drop overlays.
- New `AppCommandsTests` suite: verifies command → notification mapping, filter payloads, `NotificationCenter` posting, `RootView` notification routing, and menu bar tree construction.
- Headless rendering variants of `RootView` with settings, diagnostics, add sheets, removal confirmations, details, drop overlays, empty search results, and filters. Network diagnostics rendered in mapped, partially errored, unmapped, and global error UPnP/NAT-PMP states.
- UPnP/NAT-PMP smoke test executed only when `VERTEX_TEST_UPNP=1` (configured in CI): does not require actual router mapping and validates snapshot consistency. Locally the gate remains closed, creating no router port mappings.
- Test hooks and suites available exclusively in DEBUG: release builds remain untouched.

### Italiano
Release di manutenzione: nessuna modifica alle funzioni principali, ma meno
duplicazione nello stato dell'interfaccia, nel bridge C++ e negli script di
build. La suite automatica passa a 51 test.

#### Manutenzione
- Preferenze con un'unica fonte (`PrefDefault`) condivisa da registrazione dei default,
  `@AppStorage` e tema.
- Stato dell'interfaccia unificato: selezione del torrent nell'engine, modali in un solo
  `ActiveModal`, snapshot del polling in un unico `PollState` e conteggi dei filtri in una
  passata.
- Applicazione delle impostazioni con debounce e flush immediato alla chiusura del pannello.
- Pipeline di filtro, ricerca e ordinamento spostata nei modelli e coperta dai test.
- Bridge C++: helper condivisi per aggiunta torrent, impostazioni di rete e reset del
  port mapping; rimossi `vt_session_create`, `vt_session_create_ex` e `vt_apply_settings`
  in favore di `vt_session_create_full` e `vt_apply_settings_ex`.
- Parametri dell'app centralizzati in `Scripts/app.env` e usati da build, DMG, verifica del
  bundle e CI. Nuovo controllo di parità delle localizzazioni in CI.
- Rimossi codice morto e API non più usate; README e fixture allineati.

#### Test
- Nuova suite `EngineTests` con sessioni libtorrent isolate: aggiunta da magnet e file,
  selezione e dettaglio, priorità dei file, pausa/ripresa, comandi su torrent rimossi,
  riavvio della sessione per PEX e shutdown asincrono.
- Test mirato per il dettaglio svuotato quando la lettura del torrent fallisce o arriva
  una risposta obsoleta.
- Nuova suite `PortReachabilityTests` con loader HTTP iniettato: porta aperta e chiusa,
  errori HTTP, servizio non valido, nodi assenti, timeout parziali, reset, IP vuoto,
  risposte non HTTP e payload malformati.
- Rendering headless delle viste SwiftUI critiche tramite `ImageRenderer`, ora esteso a
  `RootView`, barra superiore e filtri, stati vuoti, nessun risultato e overlay di drop.
- Nuova suite `AppCommandsTests`: verifica il mapping comando → notifica, il payload dei
  filtri, l'invio sul `NotificationCenter`, il routing delle notifiche di `RootView` e la
  costruzione dell'albero dei menu.
- Rendering headless delle varianti di `RootView` con impostazioni, diagnostica, sheet di
  aggiunta, conferma di rimozione, dettagli, overlay di drop, ricerca senza risultati e
  filtri. La diagnostica di rete viene renderizzata anche negli stati UPnP/NAT-PMP
  mappato, parzialmente in errore, non mappato ed errore globale.
- Smoke test UPnP/NAT-PMP eseguito solo con `VERTEX_TEST_UPNP=1` (impostato in CI): non
  richiede che il router mappi davvero e verifica solo la coerenza dello snapshot. In
  locale il gate resta chiuso, quindi non vengono creati mapping sul router dell'utente.
- Gli hook e le suite sono disponibili solo in DEBUG: il comportamento delle build di
  release resta invariato.

## [1.3.7] — 2026-10-27

### English
Minor stabilization release for user interface and network diagnostics.

#### Fixes
- Details panel no longer retains stale data when reading updated torrent information fails: resets to empty state rather than displaying obsolete values.
- UPnP and NAT-PMP port mapping errors are separated for TCP and UDP, explicitly indicating the transport protocol that triggered them. Successful mapping on one protocol no longer clears errors from the other.
- Default download folder for C++ session updates immediately when changed in preferences, ensuring torrents added without explicit path and resume data restores use the current destination.

#### Tests
- Added separate error decoding for TCP and UDP port mapping errors.
- Added C++ bridge test for default save path updates and its application when adding magnet links without destination.

### Italiano
Piccola release di stabilizzazione dell'interfaccia e della diagnostica di rete.

#### Corretto
- Il pannello dettagli non mantiene più i dati del torrent selezionato quando la lettura
  aggiornata fallisce: viene svuotato invece di mostrare informazioni obsolete.
- Gli errori di mappatura UPnP/NAT-PMP sono separati per TCP e UDP e indicano il trasporto
  che li ha prodotti. Un mapping riuscito non cancella più l'errore dell'altro protocollo.
- La cartella di download predefinita della sessione C++ viene aggiornata quando cambia
  nelle preferenze, così anche i torrent aggiunti senza percorso esplicito e il
  caricamento dei resume data usano la destinazione corrente.

#### Test
- Aggiunta la decodifica degli errori di mappatura separati per TCP e UDP.
- Aggiunto un test del bridge per l'aggiornamento della cartella di salvataggio
  predefinita e per il suo uso nell'aggiunta di un magnet senza destinazione.

## [1.3.6] — 2026-10-27

### English
Bugfix release for libtorrent session lifecycle and network settings validation.

#### Fixes
- Session destruction (PEX toggle and app termination) no longer runs on the main thread: saving resume data no longer blocks the UI for up to 3 seconds.
- PEX toggles recreate the session in the background; if the new session fails to start, Vertex restores the previous setting and session when possible.
- Port and speed limits are validated before application. Invalid values are rejected and trigger error messages.
- Errors returned by `vt_apply_settings_ex` are no longer ignored.
- Diagnostics displays DHT as disabled when the corresponding toggle is off.
- Updated startup error message: no longer references external libtorrent installations, which are bundled.

#### Tests
- Added validation for KB/s speed limits and port numbers.
- Added integration test for resume data reloading after PEX toggle.

### Italiano
Release di correzione per il ciclo di vita della sessione libtorrent e la validazione
delle impostazioni di rete.

#### Corretto
- La distruzione della sessione (cambio PEX e chiusura dell'app) non avviene più sul
  main thread: il salvataggio del resume data non blocca più l'interfaccia per un massimo
  di 3 secondi.
- Il cambio PEX ricrea la sessione in background; se la nuova sessione non parte,
  Vertex ripristina la preferenza e la sessione precedente quando possibile.
- Porta e limiti di velocità vengono validati prima dell'applicazione. I valori non
  validi non vengono applicati e producono un messaggio di errore.
- Gli errori restituiti da `vt_apply_settings_ex` non vengono più ignorati.
- La diagnostica mostra DHT come disattivato quando il relativo toggle è spento.
- Aggiornato il messaggio di errore all'avvio: non fa più riferimento a un'installazione
  esterna di libtorrent, che è inclusa nel bundle.

#### Test
- Aggiunta la validazione dei limiti KB/s e delle porte.
- Aggiunto un test d'integrazione per il ricaricamento del resume dopo un cambio PEX.

## [1.3.5] — 2026-10-26

### English
Release dedicated to discovery feature controls and CI infrastructure update to Node.js 24.

#### Fixes
- Separated controls for DHT, Peer Exchange, and Local Service Discovery.
- PEX toggle now genuinely enables or disables the `ut_pex` extension by recreating the libtorrent session with resume data, rather than solely toggling `enable_dht`.
- Added LSD toggle, dynamically applied via `enable_lsd`.

#### CI
- Updated GitHub Actions to versions running Node.js 24 runtime (`checkout` 7.0.1, `cache` 6.1.0, `upload-artifact` 7.0.2, `download-artifact` 8.0.2), removing Node.js 20 deprecation notices.

### Italiano
Release dedicata al controllo delle funzioni di discovery e all'aggiornamento
dell'infrastruttura CI a Node.js 24.

#### Corretto
- Separati i controlli DHT, Peer Exchange e Local Service Discovery.
- Il toggle PEX ora abilita o disabilita realmente l'estensione `ut_pex` ricreando la
  sessione libtorrent con resume data, invece di limitarsi a cambiare `enable_dht`.
- Aggiunto il toggle LSD, applicato a caldo tramite `enable_lsd`.

#### CI
- Aggiornate le GitHub Actions a versioni con runtime Node.js 24
  (`checkout` 7.0.1, `cache` 6.1.0, `upload-artifact` 7.0.2,
  `download-artifact` 8.0.2), eliminando gli avvisi di deprecazione di Node.js 20.

## [1.3.4] — 2026-10-26

### English
Release focused on integration testing, coverage reporting, and reproducible build toolchains in matching CI environments.

#### Documentation
- Clarified reproducibility scope: pinned dependency source code and canonical build produced by CI, without claiming bit-for-bit identical app or DMG binaries on arbitrary machines. Local DMG builds are not directly comparable to published assets.

#### Tests
- Added deterministic loopback integration tests with two libtorrent sessions: v1/v2 transfers, pause/resume, resume after restart, file priorities, removal with `delete_files`, multiple torrents, and failure paths.
- Added v1/v2 torrent fixtures in `Tests/Fixtures`, without external trackers or networks.
- `./build.sh test` produces JUnit reports (`dist/test-results.xml`) and LLVM/LCOV coverage (`dist/coverage/`); CI uploads both artifacts.
- Pause/resume test verifies state transitions without depending on local peer reconnection, preventing timeouts on slower CI runners.

#### Build & CI
- Added `Scripts/toolchain.env` with canonical Xcode, CMake, macOS, and runner image versions.
- Added `Scripts/check-toolchain.sh`: CI uses `--strict` mode on release tags and reports discrepancies on development builds.
- CI explicitly selects Xcode 16.4 and no longer installs unversioned CMake; cached dependencies are invalidated on toolchain changes.
- Pinned GitHub Actions to immutable SHAs.

### Italiano
Release focalizzata su test d'integrazione, report coverage e toolchain di build
riproducibile a parità di ambiente CI.

#### Documentazione
- Chiarita la portata della riproducibilità: sorgenti delle dipendenze fissati e build
  canonica prodotta dalla CI, senza la promessa di app o DMG identici bit-per-bit su
  macchine arbitrarie. Una DMG locale non è confrontabile con l'asset pubblicato.

#### Test
- Aggiunti test d'integrazione deterministici su loopback con due sessioni libtorrent:
  trasferimenti v1/v2, pausa/ripresa, resume dopo riavvio, priorità file, rimozione con
  `delete_files`, torrent multipli e failure path.
- Aggiunte fixture torrent v1/v2 in `Tests/Fixtures`, senza tracker o rete esterna.
- `./build.sh test` produce ora un report JUnit (`dist/test-results.xml`) e coverage
  LLVM/LCOV (`dist/coverage/`); la CI carica entrambi gli artefatti.
- Il test pausa/ripresa verifica la transizione di stato senza dipendere dalla
  riconnessione del peer locale, evitando un timeout su runner CI più lenti.

#### Build e CI
- Aggiunto `Scripts/toolchain.env` con Xcode, CMake, macOS e immagine runner canonici.
- Aggiunto `Scripts/check-toolchain.sh`: la CI usa la modalità `--strict` sui tag di
  release e segnala le differenze sulle build di sviluppo.
- La CI seleziona esplicitamente Xcode 16.4 e non installa più CMake senza versione
  fissata; le dipendenze in cache vengono invalidate quando cambia il toolchain.
- Le GitHub Actions sono fissate a SHA immutabili.

## [1.3.3] — 2026-10-25

### English
#### Additions
- Pinned engine dependencies built from source: `Scripts/deps.env` pins libtorrent 2.1.2, OpenSSL 3.5.9, and Boost 1.92.0 with SHA-256 checksums.
- `Scripts/build-deps.sh` builds dependencies from source targeting macOS 15.0 and installs them into `.build/vertex-deps`; Homebrew bottles are no longer used.
- `Scripts/verify-bundle.sh` verifies bundle self-sufficiency: zero Homebrew dependencies or build paths, presence of all bundled dylibs, `minos` matching `Info.plist`, uniform architecture, and valid code signature. Executed by `build.sh`, `make-dmg.sh`, and CI.
- C++ bridge tests decode real JSON snapshots with `VertexSnapshot` in addition to verifying libtorrent session lifecycle.
- Tag-driven CI/CD workflow: pushes to `main` build verified artifacts; only `v*` tags trigger GitHub Releases. Published release assets are never overwritten.

#### Changes
- Minimum deployment target bumped to **macOS 15.0** across `Package.swift`, `Info.plist`, README, CI, and packaging scripts.
- `build.sh` copies full dylib closure for the engine and rewrites paths generically without hardcoded OpenSSL versions.
- `make-dmg.sh` verifies bundle integrity both before creating DMG and after mounting it.
- CI runner updated to `macos-15`, with cache for pinned dependencies.
- Updated `THIRD_PARTY_NOTICES.md` and licensing for OpenSSL 3.5.x.

#### Fixes
- macOS 14 DMG from 1.3.2 could link Homebrew OpenSSL 3 or contain dylibs targeting macOS 27. Bundle verification blocks both issues.

### Italiano
#### Aggiunto
- Dipendenze del motore fissate e compilate dai sorgenti: `Scripts/deps.env` fissa
  libtorrent 2.1.2, OpenSSL 3.5.9 e Boost 1.92.0 con checksum SHA-256.
- `Scripts/build-deps.sh` compila le dipendenze dai sorgenti con deployment target
  macOS 15.0 e le installa in `.build/vertex-deps`; non usa più le bottiglie Homebrew.
- `Scripts/verify-bundle.sh` verifica che il bundle sia autosufficiente: nessuna
  dipendenza Homebrew o percorso di build, presenza di ogni dylib inclusa, `minos`
  coerente con `Info.plist`, architettura uniforme e firma valida. Viene eseguito
  da `build.sh`, `make-dmg.sh` e dalla CI.
- Il test del bridge decodifica uno snapshot JSON reale con `VertexSnapshot`, oltre
  a verificare il ciclo di vita della sessione libtorrent.
- Workflow CI/CD guidato dai tag: i push su `main` producono un artefatto verificato,
  mentre solo i tag `v*` creano una GitHub Release. Gli asset pubblicati non vengono
  sovrascritti.

#### Modificato
- Requisito minimo portato a **macOS 15.0** in `Package.swift`, `Info.plist`, README,
  CI e script di packaging.
- `build.sh` copia l'intera chiusura delle dylib del motore e riscrive i percorsi in
  modo generico, senza versioni hardcoded di OpenSSL.
- `make-dmg.sh` verifica il bundle sia prima di creare la DMG sia dopo averla montata.
- Runner CI aggiornato a `macos-15`, con cache delle dipendenze fissate.
- `THIRD_PARTY_NOTICES.md` e le licenze aggiornati a OpenSSL 3.5.x.

#### Corretto
- Il DMG macOS 14 della 1.3.2 poteva dipendere da OpenSSL 3 di Homebrew, oppure
  contenere dylib compilate per macOS 27. La nuova verifica blocca entrambi i casi.

## [1.3.2] — 2026-10-25

### English
#### Additions
- Automated versioned test runner (`VertexTestRunner`, executable via `./build.sh test`) covering formatters, models, snapshot JSON deserialization, preferences, and `CTorrent` C++ bridge lifecycle.
- GitHub Actions CI/CD workflow running on `macos-14` (Apple Silicon M1) runner building, testing, and verifying bundle integrity on every commit and pull request.
- Modular architecture with `VertexKit` library target and `package` access level in SwiftPM.
- Quick local test command: `./build.sh test`.

#### Changes
- Minimum deployment target set to macOS 14.0 in `Package.swift`.
- Explicitly set `TORRENT_ABI_VERSION=2` for C++ bridge compilation.

### Italiano
#### Aggiunto
- Suite di test automatica versionata (`VertexTestRunner`, eseguibile con `./build.sh test`)
  che copre formattatori, modelli, deserializzazione snapshot JSON, preferenze e ciclo vitale
  del bridge C++ `CTorrent`.
- Workflow di CI/CD con GitHub Actions su runner `macos-14` (Apple Silicon M1) che compila,
  esegue i test e valida l'integrità del bundle ad ogni commit e pull request.
- Architettura modulare con il target libreria `VertexKit` e visibilità `package` in SwiftPM.
- Comando `./build.sh test` per l'esecuzione rapida dei test locali.

#### Modificato
- Deployment target minimo configurato su macOS 14.0 in `Package.swift`.
- Impostato esplicitamente `TORRENT_ABI_VERSION=2` per la compilazione del bridge C++.

## [1.3.1] — 2026-10-24

### English
#### Additions
- Application version and build number displayed in window header, under Settings → About, and in About Vertex dialog.

#### Fixes
- Newly added torrents no longer start in paused state when "Start paused" option is disabled: libtorrent's `add_torrent_params::default_flags` includes `paused`; the bridge now explicitly clears this flag when pause is not requested.

### Italiano
#### Aggiunto
- La versione dell’app (versione e build) è visibile nell’intestazione, in Impostazioni →
  Informazioni e nel pannello Informazioni su Vertex.

#### Corretto
- I nuovi torrent non partono più in pausa quando l’opzione “Avvia in pausa” è disattivata:
  `add_torrent_params::default_flags` di libtorrent include `paused`; ora il bridge lo
  azzera esplicitamente quando la pausa non è richiesta.

## [1.3.0] — 2026-10-23

### English
#### Additions
- Bilingual user interface: Italian when system language is Italian, English for all other system languages (with fallback to English). UI strings, engine messages, errors, formats, and document names localized via `Localizable.strings` and `InfoPlist.strings`.
- Documentation: English README (`README.md`, default on GitHub) and Italian README (`README.it.md`), with language switching links.

#### Fixes
- Ports and counts no longer use thousands grouping separators; settings numeric fields do not display number grouping.

### Italiano
#### Aggiunto
- Interfaccia bilingue: italiano se il sistema è in italiano, inglese per qualsiasi altra
  lingua (con fallback sull’inglese). Sono localizzati testi della UI, messaggi del motore,
  errori, formati e nomi dei documenti tramite `Localizable.strings` e `InfoPlist.strings`.
- Documentazione: README in inglese (`README.md`, predefinito su GitHub) e in italiano
  (`README.it.md`), con link per cambiare lingua.

#### Corretto
- Porte e conteggi non usano più il separatore delle migliaia; il campo numerico delle
  Impostazioni non mostra raggruppamenti.

## [1.2.3] — 2026-10-22

### English
#### Fixes
- Network diagnostics: port mapping error on one transport protocol no longer resets port mapping on the other. UPnP and NAT-PMP indices both restart from 0, so mapping matching now compares both transport and index.
- Progress bar and ETA no longer stutter with large piece sizes: snapshot queries `query_accurate_download_counters` again.
- Opening a magnet link or `.torrent` file while the application is already running no longer opens a second window: main scene is a single `Window` rather than a `WindowGroup`.
- `⌘P` and `⌘⌫` shortcuts no longer trigger on the first torrent when nothing is selected, do not trigger behind Settings/Diagnostics/Add sheets, and show an alert if no torrent is selected.
- `build.sh` no longer ignores `codesign` errors, signs dylibs and the app without `--deep`, and validates bundle integrity.
- Port reachability probe sends `Vertex/<version>` as User-Agent instead of `Vertex/1.1`.

### Italiano
#### Corretto
- Diagnostica rete: un errore di mapping su un trasporto non azzera più anche il mapping
  dell’altro. Gli indici UPnP e NAT-PMP ripartono entrambi da 0, quindi ora si confronta
  anche il trasporto oltre all’indice.
- Barra di avanzamento ed ETA non procedono più a scatti con pezzi grandi: lo snapshot
  richiede di nuovo `query_accurate_download_counters`.
- Aprire un link magnet o un file `.torrent` con l’app già attiva non crea più una seconda
  finestra: la scena principale è una `Window` singola invece di una `WindowGroup`.
- `⌘P` e `⌘⌫` non agiscono più sul primo torrent quando non c’è selezione, non agiscono
  dietro Impostazioni/Diagnostica/Aggiungi e mostrano un avviso se manca la selezione.
- `build.sh` non ignora più gli errori di `codesign`, firma le dylib e l’app senza `--deep`
  e verifica il bundle.
- Il test di raggiungibilità invia `Vertex/<versione>` come User-Agent, non più `Vertex/1.1`.

## [1.2.2] — 2026-10-22

### English
#### Fixes
- Session retains metadata across restarts: resume data now includes info dict (`save_info_dict`). Previously, torrents added from files returned without metadata (0 size, no files) until re-fetched; paused torrents remained without metadata.
- Temporary toast notifications remain visible above Settings and Diagnostics sheets.
- Settings (⌘,) opens properly even when the Network Diagnostics sheet is already open.

#### Changes
- Lighter polling: torrent status is requested once per poll and only for active fields, without pieces/verified pieces or distributed copies estimates.
- Removed torrents list waiting for late alerts is capped (256-entry FIFO).
- `make-dmg.sh` unmounts DMG and cleans up staging directory even on build failures.
- Drag & drop updated to `loadObject(ofClass:)`: zero deprecation warnings on macOS 27.

### Italiano
#### Corretto
- La sessione riprende i metadati dopo il riavvio: il resume data include ora l’info dict
  (`save_info_dict`). Prima i torrent aggiunti da file tornavano senza metadati (dimensione 0,
  nessun file) fino a un nuovo recupero; i torrent in pausa restavano senza metadati.
- I messaggi temporanei (toast) restano visibili sopra i pannelli Impostazioni e Diagnostica.
- Impostazioni (⌘,) si apre correttamente anche con il pannello Diagnostica aperto.

#### Modificato
- Polling più leggero: lo stato dei torrent viene richiesto una sola volta per poll e solo
  per i campi usati, senza pieces/verified pieces né stime di copie distribuite.
- La lista dei torrent rimossi in attesa di alert tardivi è limitata (FIFO da 256 voci).
- `make-dmg.sh` smonta la DMG e rimuove lo staging anche in caso di errore.
- Drag & drop aggiornato a `loadObject(ofClass:)`: nessun warning di deprecazione su macOS 27.

## [1.2.1] — 2026-10-22

### English
#### Fixes
- Network diagnostics: displayed and copied endpoint uses mapped external port when available, rather than solely local port.
- UPnP/NAT-PMP port mapping: error on one mapping no longer resets the other protocol; matching occurs by mapping index.
- More robust local IP detection: excludes virtual/tunnel interfaces and link-local addresses, correctly identifies RFC 1918 range.
- Completion toast: checking torrents are no longer counted as active for completion toasts, even when paused.

### Italiano
#### Corretto
- Diagnostica rete: l’endpoint visualizzato e copiato usa la porta esterna mappata quando
  disponibile, non solo la porta locale.
- Mapping UPnP/NAT-PMP: un errore su un mapping non azzera più anche l’altro protocollo;
  il matching avviene tramite l’indice del mapping.
- Rilevamento IP locale più robusto: escluse interfacce virtuali/tunnel e link-local,
  intervallo RFC 1918 corretto.
- Completamento: i torrent in verifica non vengono più conteggiati come attivi per il
  toast, anche quando sono in pausa.

## [1.2] — 2026-10-22

### English
#### Additions
- **Network Diagnostics** panel with actual port, local IP, UPnP/NAT-PMP status, and external TCP reachability testing via check-host.net.
- Access to diagnostics from status bar port button, from Settings → Network, and via `⌘⇧D`.
- CGNAT notice and instructions for port forwarding / UPnP in diagnostics panel.
- C++ bridge exposes effective port, listening state, and UPnP/NAT-PMP mapping status.

#### Changes
- Saved UPnP/NAT-PMP setting applied on launch.
- README and release notes updated with network diagnostics.

### Italiano
#### Aggiunto
- Pannello **Diagnostica rete** con porta effettiva, IP locale, stato UPnP/NAT-PMP e test TCP
  di raggiungibilità esterna tramite check-host.net.
- Accesso alla diagnostica dalla porta nella barra di stato, da Impostazioni → Rete e con `⌘⇧D`.
- Avviso CGNAT e istruzioni per port forwarding / UPnP nel pannello.
- Il bridge espone porta effettiva, stato di ascolto e mapping UPnP/NAT-PMP.

#### Modificato
- L’impostazione UPnP/NAT-PMP salvata viene applicata all’avvio.
- README e note di release aggiornati con la diagnostica di rete.

## [1.1] — 2026-10-21

### English
#### Additions
- Handling of `magnet:` links opened from browser or Finder, with URI scheme registration.
- Bring application to foreground when receiving an external link.

#### Fixes
- Late resume alerts no longer recreate files of deleted torrents, including during shutdown.
- Resume button clears error state prior to restarting torrents.
- Clearer message for already existing torrents.
- "Download completed" toast no longer displays for torrents already complete at launch.
- Speed limits and listening port validated to prevent overflows and invalid values.
- Details panel no longer redraws unnecessarily on every poll.

#### Changes
- Destination folder, start paused, and sequential download options in add sheet apply only to current torrent; defaults remain in Settings.
- Optimized details panel updates.

### Italiano
#### Aggiunto
- Gestione dei link `magnet:` aperti dal browser o dal Finder, con registrazione dello schema.
- Apertura dell'app in primo piano quando arriva un link esterno.

#### Corretto
- Gli alert di resume tardivi non ricreano più i file dei torrent rimossi, nemmeno durante la chiusura.
- Il pulsante Riprendi azzera lo stato di errore prima di riavviare un torrent.
- Messaggio più chiaro per i torrent già presenti.
- Il toast “Download completato” non viene più mostrato per torrent già completi al lancio.
- I limiti di velocità e la porta di ascolto vengono validati per evitare overflow e valori non validi.
- Il pannello dettagli non viene più ridisegnato inutilmente a ogni poll.

#### Modificato
- Cartella di destinazione, avvio in pausa e download sequenziale nella finestra di aggiunta valgono solo per il torrent corrente; i default restano nelle Impostazioni.
- Aggiornamento del pannello dettagli ottimizzato.

## [1.0] — 2026-10-21

### English
- Initial public release of Vertex: native macOS BitTorrent client powered by libtorrent 2.1,
  featuring magnet/`.torrent` handling, search, filters, resume data, file priorities, trackers,
  speed limits, and light/dark/system themes.

#### Developer Notes
- `docs/swift6-and-typography.md` records measurements for Swift 6 migration
  (`-strict-concurrency=complete`: 45 warnings across 7 files, with order of work) and the roadmap
  for transitioning from fixed-point fonts to system text styles.
- `docs/queue-and-limits.md` contains the queue/limits design for torrents (recommended option:
  libtorrent auto-manager, highlighting the critical edge case of manually pausing a queued torrent)
  and invariants to verify. Unimplemented in this release.
- Release 1.9.2 does not alter data format: resume data and preferences remain compatible with 1.9.1.
  Keys `uiFilter`/`uiSort`/`uiSortAscending`/`uiInspectorWidth` are created on first use; default
  appearance switches to "System" only for new installations (existing user choices are preserved).

### Italiano
- Prima release pubblica di Vertex: client BitTorrent nativo per macOS con libtorrent 2.1,
  gestione magnet/file `.torrent`, ricerca, filtri, resume data, priorità dei file, tracker,
  limiti di velocità e tema chiaro/scuro/sistema.

#### Note per gli sviluppatori
- `docs/swift6-and-typography.md` registra la misura della migrazione a Swift 6
  (`-strict-concurrency=complete`: 45 warning in 7 file, con l'ordine di lavoro) e il piano
  per passare dai font a dimensione fissa ai text style di sistema.
- `docs/queue-and-limits.md` contiene il design della coda/limiti per torrent (opzione
  consigliata: auto-manager di libtorrent, con il punto critico della pausa manuale su un
  torrent in coda) e le invarianti da verificare. Non è implementata.
- La release 1.9.2 non cambia il formato dei dati: resume data e preferenze sono compatibili
  con la 1.9.1. Le chiavi `uiFilter`/`uiSort`/`uiSortAscending`/`uiInspectorWidth` vengono
  create al primo utilizzo; l'aspetto predefinito passa a "Sistema" solo per le installazioni
  nuove (chi ha già scelto un tema lo mantiene).

