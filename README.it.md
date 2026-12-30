# Vertex

[English](README.md) · **Italiano** · [Sito web](https://cicciocanestro.github.io/vertex/)

**Un client BitTorrent nativo per macOS che non scavalca mai la tua VPN.**
SwiftUI sopra libtorrent 2.1. Niente Electron, niente pubblicità, nessuna telemetria. Licenza MIT.

[![Release](https://img.shields.io/github/v/release/cicciocanestro/vertex?display_name=tag&sort=semver)](https://github.com/cicciocanestro/vertex/releases/latest)
[![Licenza: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Piattaforma](https://img.shields.io/badge/platform-macOS%2015%2B%20arm64-lightgrey)](#requisiti)
[![CI](https://github.com/cicciocanestro/vertex/actions/workflows/ci.yml/badge.svg)](https://github.com/cicciocanestro/vertex/actions/workflows/ci.yml)

![Interfaccia di Vertex](docs/screenshot.jpg)

## Perché Vertex

Se ti basta un client leggero e nativo, Transmission è ottimo. Vertex è per chi fa passare il
traffico torrent in un tunnel WireGuard o in un proxy SOCKS5 e vuole una garanzia, non
un'impostazione:

- **Fail-closed per progetto.** Vincola il motore a un'interfaccia o mettilo dietro SOCKS5: se
  il tunnel o il proxy cadono, il traffico si ferma. Non ripiega mai sulla connessione fisica,
  e DHT, UPnP e NAT-PMP vengono spenti dove potrebbero esporre l'IP.
- **Funziona dietro CGNAT.** Associazione all'interfaccia più un tunnel WireGuard verso un VPS
  con port forwarding: porta aperta anche quando il provider non la concede.
- **Davvero nativo.** SwiftUI e AppKit, icona nella barra dei menu, Portachiavi per i segreti,
  integrazione con Finder e browser, interfaccia in italiano e inglese.
- **Privato per impostazione predefinita.** Le bandiere dei peer vengono da tabelle incluse
  nell'app, quindi nessun indirizzo viene cercato online. L'unico traffico non BitTorrent è il
  test porta, e solo quando lo avvii tu.

## Download

### Homebrew (consigliato)

```bash
brew install --cask cicciocanestro/tap/vertex
brew upgrade --cask cicciocanestro/tap/vertex   # in seguito, per aggiornare
```

*(Su Homebrew 7+, se richiesto al primo utilizzo, esegui `brew trust cicciocanestro/tap`.)*

### DMG diretta

[**Scarica l'ultima DMG**](https://github.com/cicciocanestro/vertex/releases/latest), aprila e
trascina **Vertex** in **Applicazioni**.

### Verificare il download

Vertex non è notarizzato da Apple, quindi la fiducia deve venire da altro: ogni DMG di
release è compilata dalla CI pubblica di questo repository e GitHub firma per lei
un'[attestazione di provenienza](https://docs.github.com/en/actions/security-for-github-actions/using-artifact-attestations).
Con la [GitHub CLI](https://cli.github.com) (autenticata con `gh auth login`) puoi verificare
che il file scaricato sia esattamente quello compilato dal workflow CI a partire da un tag di
questo repository, e che non sia stato alterato o ricompilato altrove:

```bash
gh attestation verify Vertex-*.dmg --repo cicciocanestro/vertex \
  --signer-workflow cicciocanestro/vertex/.github/workflows/ci.yml
```

L'output indica il commit e il tag da cui proviene la DMG. Aggiungi
`--source-ref refs/tags/v<versione>` per vincolare anche la release esatta. Con
l'installazione via Cask, la DMG scaricata si trova in
`$(brew --cache --cask cicciocanestro/tap/vertex)`.

Il checksum pubblicato è un controllo di integrità più rapido, ma sta nella stessa pagina di
release della DMG: dimostra che il download è integro, non da dove proviene:

```bash
shasum -a 256 -c Vertex-*.dmg.sha256
```

### Requisiti

- **macOS 15.0 (Sequoia)** o successivo.
- **Apple Silicon (arm64)**. I Mac Intel non sono supportati e per ora il supporto non è previsto.

### Firma e notarizzazione

Le release sono firmate con un'identità self-signed stabile ma **non sono
notarizzate**, per ora, quindi al primo avvio macOS può bloccare l'app. Fai clic destro su **Vertex**
nel Finder e scegli **Apri**, oppure usa **Impostazioni di Sistema → Privacy e Sicurezza →
Apri comunque**. Il Cask Homebrew rimuove l'attributo di quarantena durante l'installazione e
salta questa richiesta. Per controllare che una release provenga davvero da questo
repository, vedi [Verificare il download](#verificare-il-download).

## Sostieni Vertex

Per togliere quell'avviso serve l'iscrizione all'Apple Developer Program (99 USD all'anno, o
il prezzo locale). Puoi [sponsorizzare Vertex](https://github.com/sponsors/cicciocanestro),
una volta o ogni mese, per contribuire a pagarla: a quel punto le release saranno firmate con
un Developer ID e notarizzate da Apple. Vertex resta gratuito e con licenza MIT in ogni caso.

## Caratteristiche

### Privacy e rete

- **Associazione all'interfaccia**: vincola il motore a un solo indirizzo locale, così il
  traffico esce solo da lì; se l'indirizzo sparisce il motore si ferma invece di ripiegare.
- **Proxy SOCKS5 fail-closed** (es. Tor su `127.0.0.1:9050` o il proxy di una VPN), con
  autenticazione opzionale salvata nel Portachiavi. Attiva `anonymous_mode` rigoroso, spegne
  UPnP/NAT-PMP e la scoperta locale dei peer (LSD) e tiene il DHT spento salvo opt-in per proxy con `UDP ASSOCIATE`. Sui cambi
  validi di rete o proxy chiude le connessioni aperte e ri-annuncia i torrent attivi.
- **Diagnostica rete** (`⌘⇧D`): checklist di stato, porta effettiva, IP locale, stato di proxy
  e mapping, test di raggiungibilità TCP.
- **Pannello DHT** nella barra di stato: contatori live, interruttore, "annuncia ora" e
  re-bootstrap.
- **Bandiere dei peer offline**: bandiera del paese o badge LAN per ogni peer, con flag di
  stato (`D`, `U`, `S`, `I`, `P`, `E`, …) e origine di scoperta. Dati DB-IP Lite (CC BY 4.0),
  inclusi nell'app.
- **Nessuna telemetria**. Solo traffico BitTorrent più, quando avvii il test porta,
  api.ipify.org e check-host.net.

### Torrent

- Motore **libtorrent 2.1**: DHT, PEX, LSD, UPnP/NAT-PMP, tracker HTTP/UDP, magnet link,
  torrent v1 e v2.
- Aggiunta da magnet (anche più insieme, uno per riga), file `.torrent`, trascinamento,
  appunti, Finder o browser.
- **Limiti di seed** a rapporto o a tempo, generali o per torrent; un torrent che riprendi dopo
  resta attivo.
- Riordino della **coda** dei download (clic destro → Coda) e ordinamento dell'elenco per coda.
- **Spostamento dei download completati** in un'altra cartella o disco, a scelta.
- **Cartella monitorata**: i nuovi `.torrent` partono da soli e i sorgenti finiscono nel Cestino.
- Pausa/ripresa, download sequenziale, priorità dei file (Non scaricare/Normale/Alta),
  spostamento dei file, verifica dei file con gli hash, resume data ed errori visibili.
- Scelta dei file da scaricare quando aggiungi un `.torrent`, con dimensione scelta e spazio
  libero.
- Elenchi dei file ordinati per nome, cartella per cartella, oppure per dimensione.
- **Rinomina** della cartella di un torrent, o del suo unico file, anche durante download e seed.
- **Limiti di velocità** globali o per torrent (mantenuti al riavvio), più la modalità
  *Tartaruga* per limiti temporanei con un clic.
- Tetto configurabile di connessioni peer (400 predefinite), coda dei torrent attivi, uTP
  attivabile a caldo; l'app alza da sola il limite di file descriptor per rendere il tetto
  raggiungibile.

### Interfaccia

- Tema chiaro, scuro e di sistema; inspector ridimensionabile con schede Statistiche, File,
  Peer e Tracker.
- Ricerca, filtri, ordinamento, pill di stato per riga e selezione multipla (`⌘`-clic,
  `⇧`-clic, `⌘A`) con azioni in blocco.
- **Icona nella barra dei menu** con velocità live, Pausa/Riprendi tutti e modalità Tartaruga.
- Onboarding al primo avvio, toast con azione, navigazione da tastiera.
- Notifiche di macOS opzionali a download completato.
- Bundle autosufficiente: libtorrent e OpenSSL sono inclusi nell'app.

## Compilazione dai sorgenti

```bash
git clone https://github.com/cicciocanestro/vertex.git
cd vertex
./build.sh
open dist/Vertex.app
```

Per compilare servono Xcode Command Line Tools con Swift 6.0+ (la CI usa Xcode 16.4 /
Swift 6.1; le build locali sono testate con Swift 6.4) e CMake 3.20+. La prima build
compila le dipendenze fissate in `Scripts/deps.env`; le build successive riusano
`.build/vertex-deps`. Non serve alcuna libreria Homebrew a runtime.

```bash
./build.sh          # build release
./build.sh debug    # build debug
./build.sh test     # suite di test automatica
```

## Utilizzo

### Aggiungere un torrent

- **Aggiungi** nell'intestazione, oppure `⌘N` / `⌘O`.
- Incolla un magnet o scegli/trascina un file `.torrent`; il trascinamento funziona anche
  sulla finestra principale.
- I magnet aperti dal browser o dal Finder vengono gestiti da Vertex.
- **Cartella monitorata** opzionale (**Impostazioni → Cartelle**): salva un `.torrent` nella cartella configurata per importarlo automaticamente e spostare il file nel Cestino.
- La destinazione viene validata: un percorso file usa la cartella che lo contiene; una
  cartella non scrivibile produce un errore e il torrent non viene aggiunto.
- Scelto un `.torrent` nella finestra di aggiunta puoi togliere la spunta ai file che non
  vuoi; la finestra mostra la dimensione scelta e lo spazio libero nella destinazione.
- Le opzioni della finestra di aggiunta (file, cartella, avvio in pausa, sequenziale) valgono
  solo per quel torrent.

### Gestione dei torrent

- Pausa/ripresa, rimozione, **Mostra nel Finder**, **Sposta file…** su un'altra cartella o
  disco, **Verifica file**, copia del magnet e download sequenziale.
- **Rimuovi e sposta i file nel Cestino** non cancella mai in modo definitivo: i tuoi file
  nella cartella del torrent restano, i symlink non vengono seguiti e su un volume senza
  Cestino resta tutto.
- Selezionando un torrent si apre il pannello dettagli con statistiche, priorità dei file e
  tracker.
- In caso di errore, il messaggio reale è visibile nella riga; messaggio e percorso sono
  nel pannello dettagli.

### Diagnostica rete

- Si apre dalla porta nella barra di stato, da **Impostazioni → Rete → Diagnostica rete**
  oppure con `⌘⇧D`.
- Una checklist compatta in alto riassume ascolto, mapping, proxy e DHT con uno stato per riga.
- Mostra porta effettiva, IP locale, stato proxy SOCKS5, stato UPnP/NAT-PMP e nodi DHT. Gli errori di mapping
  sono separati per TCP e UDP, con il trasporto che li ha prodotti.
- Quando il proxy SOCKS5 è abilitato, un riquadro dedicato mostra host e porta del proxy,
  evidenziando chiaramente eventuali errori di mancata connessione.
- **Testa porta** verifica la raggiungibilità TCP tramite check-host.net; l'IP pubblico
  viene inviato solo quando avvii il test. Il traffico UDP/uTP non è verificato. Con il proxy
  SOCKS5 attivo il test è disattivato: se il traffico passa dal proxy, un controllo esterno di
  questa porta non ha senso.
- Se la porta risulta chiusa, abilita UPnP/NAT-PMP o inoltra TCP/UDP verso l'IP locale;
  controlla anche di non essere dietro CGNAT.
- Con un'interfaccia associata il pannello mostra quell'indirizzo invece di quello della LAN
  e riporta il trasporto che ha fallito. Se l'indirizzo non è più disponibile lo dice
  esplicitamente: il motore non ripiega sull'interfaccia fisica.
- Se la VPN torna con un altro indirizzo, Vertex lo propone (qui, nelle Impostazioni e con un
  avviso). Il traffico resta bloccato finché non accetti.

### Impostazioni

- **Cartelle**: cartella di download e **Cartella monitorata** per importare in automatico i file `.torrent` (solo file regolari fino a 10 MiB, escludendo symlink e file nascosti, con spostamento nel Cestino dopo l'importazione).
- **Prestazioni**: limiti globali di download/upload, porta di ascolto, coda dei torrent attivi, connessioni massime con i peer e limiti temporanei alternativi (**Modalità velocità ridotta**, attivabile dalla barra dei menu o dal pulsante tartaruga nella barra inferiore).
- **Rete**: DHT, PEX, LSD, UPnP/NAT-PMP, interruttore a caldo **Protocollo uTP** (con priorità `prefer_tcp` per tunnel VPN/WireGuard), associazione all'interfaccia e diagnostica rete.
- **Proxy SOCKS5**: attiva e configura un proxy anonimo (host, porta e credenziali opzionali
  RFC 1929). Le credenziali vengono inviate quando il campo **Utente** è compilato: in quel
  caso il bridge usa il tipo `socks5_pw` di libtorrent; senza utente il proxy resta `socks5`.
  La password sta nel Portachiavi per impostazione predefinita; un'opzione la salva in un file
  locale `0600`, per chi non vuole i prompt del Portachiavi dopo gli aggiornamenti. Attivare o
  cambiare il proxy chiude le connessioni aperte prima della modifica e ri-annuncia subito i
  torrent attivi sui cambi validi.
  Tutto il traffico verso tracker e peer passa dal proxy, mentre UPnP/NAT-PMP sul router locale e la scoperta locale
  dei peer (LSD) vengono disattivati e il DHT resta spento salvo abilitazione esplicita per proxy compatibili con
  `UDP ASSOCIATE`. Un badge dedicato nella barra di stato (`SOCKS5`) ne monitora la raggiungibilità
  in tempo reale: verde menta quando è attivo, rosso corallo `[!]` quando il proxy non risponde.
- **Interfaccia di rete**: vincolando il client a un indirizzo IPv4 locale (per esempio
  quello di un tunnel WireGuard) il motore usa quell'indirizzo sia per il socket in ascolto
  (`listen_interfaces`) sia come sorgente delle connessioni in uscita
  (`outgoing_interfaces`), e libtorrent rifiuta il traffico che arriva sulle altre
  interfacce. Togliendo l'associazione torna il comportamento predefinito su tutte le
  interfacce. Scegliendo un'interfaccia la LSD viene spenta (apre un socket UDP su tutte le
  interfacce); puoi riattivarla dalle Impostazioni. Sono accettati solo indirizzi IPv4 letterali; se l'indirizzo sparisce mentre il
  client è in esecuzione l'ascolto fallisce e la diagnostica spiega perché (con il SOCKS5
  attivo viene messa in pausa anche l'intera sessione; vedi sotto).
- **Comportamento**: avvio in pausa e download sequenziale predefiniti per i nuovi torrent (le
  scelte nella finestra di aggiunta valgono solo per quel torrent), **Ferma seed al rapporto**
  (mette in pausa un torrent quando il rapporto di upload raggiunge il limite; `0` = mai),
  notifiche di completamento, **Impedisci lo stop durante i download** (disattivata
  all'inizio; chiudendo il coperchio il Mac si sospende comunque) e icona nella barra dei menu
  (**Mostra nella barra dei menu**).
- **Aspetto**: tema scuro, chiaro o di sistema; righe dell'elenco Comode o Compatte.
- **Informazioni**: versione e licenze open source.
- DHT e LSD si applicano subito. Cambiare PEX ricrea la sessione libtorrent in background e
  ripristina i torrent attivi dal resume data. Porta e limiti vengono validati e i valori
  non validi vengono segnalati.
- Per un uso domestico normale lascia attivi DHT, PEX, LSD e UPnP. Disattiva DHT/PEX/LSD per
  ridurre la scoperta dei peer e UPnP su router non fidati. BitTorrent non è anonimo.

### Associazione all'interfaccia: comportamento alla disconnessione di WireGuard

**Requisiti:** macOS 15.0 (Sequoia) o successivo · Apple Silicon (`arm64`)

Quando selezioni un indirizzo in **Impostazioni → Rete → Interfaccia di rete** (es.
`10.8.0.2`), Vertex configura `libtorrent` con `listen_interfaces = "<ipv4_associato>:<porta>"`
e `outgoing_interfaces = "<ipv4_associato>"`:

- **Cambia interfaccia in automatico?** **No.** Se l'interfaccia del tunnel sparisce, Vertex
  non riporta `listen_interfaces` o `outgoing_interfaces` su `0.0.0.0` / `[::]` né
  sull'interfaccia fisica della LAN (`en0`).
- **Cosa succede ai trasferimenti attivi?** I trasferimenti **si fermano**. I socket
  associati all'indirizzo rimosso vengono invalidati da macOS, i nuovi tentativi in uscita
  falliscono il bind sull'IP sorgente assente e le connessioni in ingresso sulle altre
  interfacce locali vengono rifiutate da `libtorrent` (`invalid_local_interface`).
- **Diagnostica nella UI:** `listen_failed_alert` viene intercettato dall'engine,
  l'indicatore della porta nella barra di stato diventa rosso e **Diagnostica rete (`⌘⇧D`)**
  mostra *"Non in ascolto"* / *"Ascolto non disponibile"* con l'errore del socket finché
  l'indirizzo del tunnel non torna attivo o l'impostazione non viene cambiata manualmente.
- **La guardia di sessione**, con o senza proxy: quando l'indirizzo associato sparisce, anche
  tra due poll e senza cambi di impostazioni, Vertex mette in pausa l'intera sessione, chiude
  tutte le connessioni con i peer e spegne la DHT (altrimenti i nomi dei nodi di bootstrap e
  dei tracker verrebbero risolti dal resolver di sistema). Quando torna lo stesso indirizzo,
  sessione, torrent e DHT ripartono da soli.
- **Un indirizzo nuovo** (una VPN che si ricollega diversamente) viene solo proposto, mai
  applicato da solo.

> *Nota: quanto sopra descrive il comportamento di binding dei socket di Vertex
> (`listen_interfaces` / `outgoing_interfaces` in libtorrent 2.1.3) e come verificarlo; come
> previsto dalla licenza MIT, il software è fornito "così com'è" ("as is"), senza garanzie.*

#### Test di disconnessione riproducibile (manuale, con WireGuard)

1. Su **macOS 15.0+ (Apple Silicon `arm64`)**, attiva un tunnel WireGuard (es. `utun4` con
   IPv4 `10.8.0.2`).
2. In Vertex apri **Impostazioni (`⌘,`) → Rete → Interfaccia di rete** e seleziona
   `utun4 · 10.8.0.2`.
3. Avvia un trasferimento e verifica i socket IPv4 aperti:
   ```bash
   lsof -nP -c Vertex -i4
   ```
   Ogni socket TCP/UDP di `Vertex` risulta vincolato a `10.8.0.2`.
4. Disconnetti il tunnel WireGuard mentre il download è attivo.
5. **Risultato osservato:**
   - La velocità di trasferimento scende a `0 B/s` senza passare su `en0`;
   - `lsof -nP -c Vertex -i4` non mostra alcuna connessione peer stabilita sull'IP della LAN;
   - **Diagnostica rete (`⌘⇧D`)** segnala *"Ascolto non disponibile"*.

#### Test di disconnessione riproducibile (automatico, senza VPN)

`Tests/VertexTests/TorrentIntegrationTests.swift` (`networkSwitchDuringDownload`) avvia uno
swarm locale deterministico, registra una baseline dopo la connessione, sposta `bind_address` su un indirizzo RFC 5737 TEST-NET-3 non
assegnato (`203.0.113.9`) per simulare la caduta del tunnel, verifica `listening == false`,
`listenError != ""` e zero byte aggiuntivi scaricati (`currentDownloaded == baselineDownloaded`), poi ripristina l'indirizzo valido e verifica
il completamento del download:

```bash
./build.sh test
```

### Scorciatoie

| Azione | Scorciatoia |
| --- | --- |
| Aggiungi file `.torrent` | `⌘O` |
| Aggiungi link magnet | `⌘N` |
| Incolla magnet dagli appunti | `⌘⇧V` |
| Cerca | `⌘F` |
| Pausa / riprendi | `⌘P` |
| Rimuovi torrent | `⌘⌫` |
| Mostra nel Finder | `⌘⇧R` |
| Copia link magnet | `⌘⇧C` |
| Mostra / nascondi dettagli | `⌘I` |
| Diagnostica rete | `⌘⇧D` |
| Filtri | `⌘1` … `⌘5` |
| Naviga la lista (con focus sulla lista) | `↑` / `↓` (`⇧↑` / `⇧↓` estende la selezione) |
| Seleziona tutti i torrent visibili (con focus sulla lista) | `⌘A` |
| Impostazioni | `⌘,` |

Pausa/Riprendi e Rimuovi agiscono su tutti i torrent selezionati; senza selezione mostrano un
avviso.

### Dove salva i dati

- Download predefinito: `~/Downloads/Vertex`
- Stato e resume data: `~/Library/Application Support/Vertex/resume`
- Preferenze: `UserDefaults` (`app.vertex.torrent`)
- Password del proxy SOCKS5: Portachiavi di macOS (voce `app.vertex.torrent`), non in chiaro.
  Se attivi **Impostazioni → Proxy SOCKS5 → Memorizza la password in un file locale**, si trova
  in `~/Library/Application Support/Vertex/proxy-password` con permessi `0600` (non cifrata).
- Tabelle dei paesi dei peer (IPv4 e IPv6): incluse nell'app (`Contents/Resources/GeoIP`),
  mai interrogate online

Non è presente alcuna telemetria. L'app non è sandboxed e accede alle cartelle scelte e
alla cartella di download.

## Dettagli tecnici

### Riproducibilità e provenienza

- URL e SHA-256 di ogni dipendenza sono fissati in `Scripts/deps.env`.
- L'intera chiusura delle dipendenze viene copiata nell'app e verificata da
  `Scripts/verify-bundle.sh`.
- Il toolchain canonico è registrato in `Scripts/toolchain.env` e controllato dalla CI; i
  tag di release usano `Scripts/check-toolchain.sh --strict`.
- La DMG pubblicata è l'artefatto compilato e checksummato dalla CI. App e DMG locali non
  sono attese identiche bit-per-bit: Xcode/SDK, CMake, immagine del runner, percorso del
  checkout e timestamp HFS+/UDIF possono cambiare i byte.
- Usa il `.dmg.sha256` pubblicato per verificare l'artefatto canonico. Non confrontare
  l'hash di una DMG locale con l'asset CI.

### DMG e release

```bash
./Scripts/make-dmg.sh            # ricompila e crea la DMG
./Scripts/make-dmg.sh --no-build # usa dist/Vertex.app esistente
```

La DMG contiene l'app, il link ad **Applicazioni**, il file bilingue `Leggimi.txt` e
l'icona del volume. Produce:

- `Vertex-<versione>-macOS<minimo>-<architettura>.dmg`
- `Vertex-...dmg.sha256`

Lo script verifica firma, dipendenze, `minos` e architettura prima di creare la DMG e dopo
averla montata.

La pubblicazione è gestita dalla CI: i push su `main` producono un artefatto di build, solo
i tag `v*` creano una GitHub Release. Il tag deve corrispondere a `Info.plist`; una riesecuzione
del workflow di release aggiorna gli asset in modo idempotente (`--clobber`). La DMG attuale è
solo arm64; una release universale richiede dipendenze per entrambe le architetture.

#### Developer ID e notarizzazione

Le release ufficiali useranno la firma Developer ID e la notarizzazione Apple quando le
[sponsorizzazioni](#sostieni-vertex) copriranno l'iscrizione. La build li supporta già per chi compila con un Developer ID: `VERTEX_SIGN_IDENTITY` seleziona l'identità
di firma (le build Developer ID ricevono hardened runtime e timestamp) e `Scripts/notarize.sh`
invia la DMG a `notarytool` e applica il ticket.

#### Identità di firma stabile senza account Developer

Una firma che cambia a ogni build fa sì che macOS veda ogni aggiornamento come un'app
diversa e richieda di nuovo l'accesso al Portachiavi (dove sta la password SOCKS5). Per
questo la release usa un certificato self-signed di code signing, che dà al bundle
un'identità stabile tra le build senza account Apple:

```bash
VERTEX_SIGN_P12_PASSWORD='scegli-una-password' ./Scripts/make-signing-cert.sh
# Aggiungi come secret del repository:
#   VERTEX_SIGN_P12           il base64 stampato dallo script
#   VERTEX_SIGN_P12_PASSWORD  la password scelta
#   VERTEX_SIGN_IDENTITY      Vertex Self-Signed
```

Il workflow importa il certificato in un keychain temporaneo e lo rimuove alla fine.
Gatekeeper continua a mostrare l'avviso perché Apple non si fida del certificato: per
eliminarlo servono Developer ID e notarizzazione.

> **Provenienza della release:** le build da tag allegano un'attestazione di
> provenienza GitHub alla DMG, il job di release la verifica prima della
> pubblicazione e il tap Homebrew promuove una release solo dopo 24 ore di
> cooldown. Le release devono essere immutabili dopo la pubblicazione;
> abilitalo in Impostazioni repository → General → Immutable releases
> (la CLI non può attivarlo).

### Architettura

- `Sources/CTorrent` — bridge C++/C verso libtorrent: sessione, aggiunta torrent, snapshot
  JSON, dettagli file/tracker, resume data, priorità, validazione percorsi e comandi.
- `Sources/VertexKit` — libreria principale:
  - `Engine/Preferences.swift` — chiavi, default, validazione preferenze, configurazione sessione e migrazione della password proxy verso il Portachiavi;
  - `Engine/SessionController.swift` — actor che possiede il puntatore libtorrent: creazione, poll, dettagli e comandi non escono mai da lì;
  - `Engine/TorrentEngine.swift`, `TorrentEngine+Polling.swift`, `TorrentEngine+Actions.swift`, `TorrentEngine+Adding.swift`, `TorrentEngine+TorrentOptions.swift`, `TorrentEngine+Selection.swift`, `TorrentEngine+Settings.swift` — stato UI, polling adattivo, comandi globali, velocità ridotta, aggiunta dei torrent, opzioni per torrent, selezione e azioni utente instradate dall'actor;
  - `Engine/WatchFolderMonitor.swift` — monitoraggio directory basato su `DispatchSourceFileSystemObject` con verifiche symlink, debounce e isolamento Cestino;
  - `Engine/PortReachabilityTester.swift` — test TCP esterno;
  - `Views/` — lista (pill di stato, colonne estese, navigazione da tastiera), inspector ridimensionabile (con tooltip peer immuni al polling), `MenuBarController` AppKit, impostazioni a sidebar, sheet di aggiunta, diagnostica, status bar;
  - `Utilities/` — validazione input, drag&drop, localizzazione, rete, Portachiavi, storage della password proxy, lookup GeoIP offline (IPv4 e IPv6);
  - `Diagnostics/Log.swift` — categorie `os.Logger` strutturate, valori dinamici privati per default;
  - `Design/` — palette, componenti condivisi, chrome delle modali;
  - `Models/` — modelli snapshot, filtri, ordinamento, navigazione da tastiera, priorità file;
  - `DebugSupport.swift` — dati demo e cattura schermo, solo DEBUG.
- `Sources/Vertex` — entry point SwiftUI (`@main`, AppDelegate, gestione URL, finestra).
- `Tests/VertexTests` — suite automatica, inclusi test d'integrazione libtorrent su loopback.
- `Tests/Fixtures` — torrent deterministici v1/v2.
- `Scripts/` — build dipendenze fissate, verifica bundle, DMG, controllo localizzazioni,
  controllo toolchain, generazione della tabella GeoIP e test runner.
- `Resources/` — `Info.plist`, localizzazioni, licenze di terze parti e tabelle GeoIP incluse.
- `docs/` — decision record architetturali, modello di minaccia e [design della coda](docs/queue-and-limits.md).
- `.github/workflows/ci.yml` — build/test su push e PR; release sui tag.

### Sviluppo e test

```bash
./Scripts/check-toolchain.sh --warn  # toolchain locale non canonico ammesso
./Scripts/check-format.sh            # baseline swift-format
./Scripts/check-docs.sh              # fatti dichiarati nei documenti vs repository
./build.sh debug
./build.sh test
./Scripts/run-sanitizers.sh thread   # suite sotto ThreadSanitizer
./Scripts/run-sanitizers.sh address  # suite sotto AddressSanitizer
./Scripts/stress-tests.sh 20         # run ripetute, log in .build/stress
./Scripts/run-fuzz.sh 60             # fuzzing di escaping JSON, UTF-8 e percorsi
./Scripts/generate-sbom.sh           # SBOM CycloneDX delle dipendenze fissate
./Scripts/check-deps.sh              # avvisi OSV per le versioni fissate
./Scripts/build-deps.sh --force      # ricompila le dipendenze fissate
```

`./build.sh test` produce `dist/test-results.xml` (JUnit) e `dist/coverage/` (testo e
LCOV), e compila con `-warnings-as-errors` esattamente come la CI: un warning blocca in
locale prima di poter fermare una release (`VERTEX_WARNINGS_AS_ERRORS=0` lo disattiva su
toolchain locale). La CI carica entrambi, tratta ogni warning del compilatore come errore,
impone una soglia di copertura (70% delle regioni, alzata man mano che la suite cresce),
esegue la suite sotto ThreadSanitizer e AddressSanitizer e fa fuzzing di escaping JSON e
validazione UTF-8 dello snapshot su ogni build non di release. Un job di compatibilità su `main`, non
bloccante, esegue la suite sulle immagini runner macOS 26 e macOS 27 e vi avvia la DMG
compilata su macOS 15. La suite (239 test) copre
formattatori, decodifica snapshot JSON, modelli, preferenze, lo storage della password
SOCKS5 (sia Portachiavi sia backend file `0600`, contro un Portachiavi finto), isolamento
nel Cestino della Watch Folder, controller menu bar, limiti di velocità ridotta, limiti di
velocità per torrent e contatori di sessione, tabelle GeoIP offline (IPv4 e IPv6), ciclo
vitale del bridge C++, magnet malformati, engine (aggiunta, dettaglio, priorità,
pausa/ripresa, riavvio PEX, avvio fallito e retry, shutdown), i comandi in blocco sulla
selezione, la sonda di salute del proxy contro un listener loopback reale, navigazione da
tastiera, drag&drop, politica di polling adattivo, raggiungibilità rete con loader HTTP
finto e routing dei comandi. Un benchmark con 300 torrent protegge la cache dello snapshot
(p95 locale ≈ 1,2 ms). Un test di leak su loopback avvia un tracker diretto e uno stub
SOCKS5 e verifica che con il proxy attivo il tracker riceva esattamente zero connessioni,
mentre il proxy viene contattato (e l'inverso senza proxy, così l'asserzione non è vuota). I
test d'integrazione su loopback coprono trasferimenti v1/v2, ricaricamento del resume,
priorità file, rimozione e failure path senza tracker esterni. Le viste SwiftUI e le
varianti modali vengono renderizzate off-screen con `ImageRenderer`; lo smoke test UPnP/NAT-
PMP gira solo con `VERTEX_TEST_UPNP=1` in CI.

Le build DEBUG offrono dati demo, cattura finestra e un toast di prova
(`VERTEX_DEMO=1`, `VERTEX_SNAPSHOT=/percorso/immagine.png`, `VERTEX_DEMO_TOAST=1`).

## FAQ: cosa vedo in un monitor di rete?

- **"Consentire a Vertex di trovare dispositivi sulle reti locali?"** macOS 15+ mostra questo
  avviso quando un'app usa il multicast o raggiunge indirizzi LAN. A Vertex serve solo per la
  scoperta locale dei peer (LSD) e per i socket in ascolto. Con un proxy SOCKS5 la LSD è sempre
  spenta, e si spegne quando scegli un'interfaccia di rete (puoi riattivarla, con un avviso nelle
  Impostazioni). Puoi negarlo: si perdono solo i peer nella tua LAN.
- **Molti listener su `lo0`, `en0`, `utun*` con "Automatica".** Senza un'interfaccia scelta,
  Vertex ascolta su ogni indirizzo locale (un socket TCP e uno UDP ciascuno, compresi loopback e
  link-local inattivi). Scegli il tunnel in Impostazioni → Rete → Interfaccia di rete e viene
  usato solo quell'indirizzo.
- **Molte righe `SynSent`.** Tentativi di connessione in uscita verso peer che non hanno ancora
  risposto. Normale per BitTorrent.
- **Righe `Listen` su `lo0`, `en0`, `utun*`.** Socket in ascolto con 0 byte trasferiti. Il
  traffico dei torrent passa solo dall'interfaccia a cui hai legato il motore (es. l'`utun` di
  WireGuard). Se vedi traffico diverso da zero su `en0` con il tunnel attivo, apri una issue con
  i passi per riprodurlo.

## Aggiornamenti

**Vertex → Controlla aggiornamenti…** apre la pagina delle release nel browser. Vertex non fa
richieste, e il browser è fuori dal proxy e dall'interfaccia scelti nell'app.

## Limitazioni

- macOS 15.0+ solo su Apple Silicon (arm64); Intel per ora è fuori dagli obiettivi (servirebbe
  una build universale con dipendenze per entrambe le architetture).
- Firma self-signed, non notarizzata: su un altro Mac aspettati la conferma di Gatekeeper.
  La notarizzazione attende l'iscrizione Apple Developer (vedi [Sostieni Vertex](#sostieni-vertex)).
- Interfaccia in italiano o inglese in base alla lingua di sistema; nessuna altra lingua.
- Client volutamente minimale: niente RSS, ricerca torrent integrata o scheduler.
- La DMG è specifica per l'architettura del Mac di build (arm64 su Apple Silicon).

## Contribuire

Issue e pull request sono benvenute. [CONTRIBUTING.md](CONTRIBUTING.md) (in inglese) elenca le
regole che una modifica deve rispettare e i controlli da eseguire prima di aprire una PR.

## Changelog

Le modifiche tra le versioni sono documentate in [`CHANGELOG.md`](CHANGELOG.md).

## Licenza

Vertex è distribuito con **licenza MIT**: vedi [`LICENSE`](LICENSE).

Le librerie e i dataset inclusi mantengono le proprie licenze:

- **libtorrent-rasterbar** — BSD 3-Clause
- **OpenSSL** — Apache License 2.0
- **Boost** (solo header in fase di compilazione) — Boost Software License 1.0
- **DB-IP "IP to Country Lite"** — Creative Commons Attribution 4.0 (CC BY 4.0)

I testi completi sono in [`Resources/Licenses/`](Resources/Licenses) e
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md). Sono inclusi anche nel bundle e
raggiungibili da **Vertex → Licenze open source**.
