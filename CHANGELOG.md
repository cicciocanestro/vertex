# Changelog

## [2.3.0] — 2026-12-30

### English
- **Rename a torrent's folder, or its file when it has no folder**, from its menu, while downloading or seeding. The name changes on disk too, and nothing existing is overwritten.
- **Long file names now wrap** in the inspector and when adding a `.torrent`, instead of being cut in the middle.

### Italiano
- **Rinomina la cartella di un torrent, o il suo file se non ha una cartella**, dal suo menu, anche durante download e seed. Il nome cambia anche su disco e nulla di esistente viene sovrascritto.
- **I nomi lunghi dei file ora vanno a capo** nel pannello dettagli e quando aggiungi un `.torrent`, invece di essere tagliati al centro.

## [2.2.0] — 2026-12-27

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

## Archive

Le release dalla 1.23.3 in giù sono in [CHANGELOG-archive.md](CHANGELOG-archive.md).
