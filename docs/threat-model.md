# Modello di minaccia

Vertex è un client BitTorrent nativo che dichiara di non inviare telemetria.
Questo documento elenca cosa protegge, da chi e cosa resta fuori perimetro.

## Beni da proteggere

1. **Indirizzo IP dell'utente** verso peer, tracker e DHT.
2. **Contenuto dei download** e nomi dei file (rivelano interessi e abitudini).
3. **Password SOCKS5**, salvata nel Portachiavi o in un file `0600`.
4. **Integrità del bundle**: l'app distribuita non deve essere sostituita o
   modificata da terzi.

## Avversari

| Avversario | Capacità | Mitigazione |
|---|---|---|
| Peer malevoli nel swarm | Inviano messaggi BEP malformati, nomi con escape, metadati enormi | Parsing libtorrent, limiti sul `.resume`, escaping JSON nel bridge |
| Rete locale / ISP | Osserva le query DNS quando il tunnel cade | Con un `bindAddress` assente la sessione va in pausa e la DHT si spegne, con o senza proxy: nessun nome di tracker o di bootstrap viene risolto. Un nuovo indirizzo della VPN viene solo proposto, mai adottato da solo |
| Rete locale / ISP | Osserva connessioni in chiaro | Il proxy SOCKS5 è **fail-closed**: senza host la sessione non parte, non c'è fallback silenzioso; con il proxy attivo UPnP/NAT-PMP e la LSD sono sempre disattivati, il DHT è disattivato per default (opt-in esplicito via `UDP ASSOCIATE`) e un eventuale `bindAddress` assente blocca la sessione |
| Processo locale non privilegiato | Legge file nella home | Password in Portachiavi per default; file opzionale creato `0600` in una cartella forzata a `0700` anche se preesistente (con `O_DIRECTORY\|O_NOFOLLOW` + `fchmod`). La lettura usa `O_NOFOLLOW`, `fstat` e `fchmod` sul descrittore: un symlink viene ignorato e il file puntato non viene né letto né modificato; dichiarato non cifrato |
| Sito che distribuisce il DMG | Sostituisce il binario | La DMG è compilata solo dalla CI pubblica e porta un'attestazione di provenienza GitHub, verificabile con `gh attestation verify` (README, "Verificare il download"); firma self-signed stabile; checksum SHA-256 contro la corruzione |
| Torrent con percorsi ostili, cartelle con symlink | Far spostare nel Cestino file dell'utente | La rimozione con i file non cancella mai in modo definitivo: solo percorsi dentro la cartella di download, nessun symlink seguito, la cartella intera solo se contiene esclusivamente file del torrent, e lo spostamento parte dopo la conferma di libtorrent che i file sono chiusi |
| Nome inserito nella rinomina | Scrivere fuori dalla cartella di download o sovrascrivere file | Il nome è un solo componente (niente `/`, `:`, `..` o caratteri di controllo); la rinomina è rifiutata se la destinazione esiste, symlink compresi; delle vecchie cartelle si eliminano solo quelle rimaste vuote, senza attraversare symlink |
| Malware con accesso alla sessione utente | Modifica i file di resume o inserisce symlink nella watch folder | Scrittura `.resume` con `open(O_NOFOLLOW, 0600)` + `fchmod` + `fsync` su file e directory prima della rinomina atomica; lettura con `O_NOFOLLOW` e tetto 256 MiB; i file corrotti o non caricabili vengono messi in quarantena `.bad` con un avviso; i symlink `.resume` non vengono né enumerati (`symlink_status`) né seguiti. Nella **Watch Folder**, ogni `.torrent` è verificato tramite `Darwin.lstat` (`S_IFREG`, max 10 MiB) e ri-verificato su `(st_dev, st_ino)` prima dello spostamento nel Cestino, così nessun symlink viene mai importato o eliminato |

## Fuori perimetro (accettato)

- **Nessuna notarizzazione**: senza account Developer l'app non ha una firma
  Apple. Gatekeeper mostra un avviso la prima volta; il README spiega "Apri
  comunque" e la Cask evita la quarantena. Non è una protezione contro un
  attaccante che può già scrivere nel DMG.
- **Nessun sandboxing**: l'app legge la cartella Download e la libreria scelta
  dall'utente; non c'è App Sandbox (la distribuzione è fuori Mac App Store).
- **Hardened runtime solo con Developer ID**: le build ad-hoc o self-signed non
  lo abilitano (`--options runtime` richiede un'identità Developer ID) e il
  bundle non ha entitlements.
- **Catena Cask/release**: la Cask rimuove la quarantena, quindi gli utenti Homebrew non
  vedono l'avviso di Gatekeeper. `Scripts/update-homebrew-tap.sh` promuove una release nel
  tap solo dopo aver verificato l'attestazione di provenienza (workflow `ci.yml`, tag
  esatto) e dopo 24 ore dalla pubblicazione: una DMG sostituita nella release viene
  rifiutata, e una release malevola ha un giorno per essere notata e ritirata. Resta
  scoperto chi compromette il repository del tap stesso o il workflow CI: in quel caso
  raggiunge gli utenti Homebrew senza avviso.
- **Test di raggiungibilità della porta**: è l'unica richiesta di rete dell'app
  verso terzi e parte solo su azione dell'utente (Diagnostica rete). Invia l'IP
  pubblico e la porta a `api.ipify.org` e `check-host.net`; è disabilitato con il
  proxy SOCKS5 attivo. "Nessuna telemetria" significa nessun invio automatico.
- **Controlla aggiornamenti**: apre la pagina delle release nel browser predefinito, solo su
  richiesta. L'app non invia nulla; la visita del browser non passa dal proxy né
  dall'interfaccia scelti in Vertex.
- **GeoIP offline**: le tabelle IPv4 e IPv6 sono incluse nel bundle; la lookup
  non contatta nessun servizio, nessun IP di peer lascia la macchina. Un IP non
  presente nelle tabelle mostra la bandiera generica.
- **DHT e tracker sono visibili al primo salto senza proxy**: quando il proxy è
  attivo, i tracker passano dal proxy e il DHT è disattivato per default per evitare query
  DNS di bootstrap in chiaro; chi attiva esplicitamente **Consenti DHT con proxy SOCKS5**
  instrada i pacchetti DHT via `UDP ASSOCIATE` accettando la risoluzione DNS iniziale dei nodi
  di bootstrap sul sistema. Un utente che disattiva il proxy accetta di esporre il proprio IP.

## Regole di verifica

- `Scripts/verify-bundle.sh` controlla ogni Mach-O, non usa `codesign --deep`.
- La release pubblica un `.sha256` accanto al DMG; la Cask usa quel checksum.
- Il job di release verifica l'attestazione di provenienza prima di pubblicare, e
  `Scripts/update-homebrew-tap.sh` la riverifica prima di aggiornare il tap.
- Il test `Bridge: chiamate concorrenti sulla stessa sessione` garantisce che
  due thread non producano uno snapshot corrotto.
- I test `SOCKS5 Proxy live: routing fail-closed con proxy non raggiungibile` e
  `Bridge: vt_fail_close_proxy_ex, vt_session_create_configured_v4 e validazioni confine C`
  garantiscono il comportamento fail-closed e il rifiuto di proxy senza host valido in creazione e a runtime.
