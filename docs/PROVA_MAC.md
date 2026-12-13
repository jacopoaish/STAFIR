# Stafir per Mac (Apple Silicon) – come installarlo e provarlo

*English below.*

Versione nativa per Mac con chip Apple (M1, M2, M3, M4…), macOS 14 Sonoma o successivo.
Scritta in Swift/SwiftUI: l'analisi usa **Apple Vision** e **Core ML** sul **Neural Engine**, il fotoritocco
la **GPU** (Core Image su Metal), il montaggio video il **codificatore hardware** del Mac.
Tutto resta sul Mac: nessun dato va su internet. L'app è in **italiano** o in **inglese** secondo la lingua del Mac
(si può cambiare in *Impostazioni → Lingua*).

## Installazione

1. Scarica **Stafir-Mac-buildN.zip** qui sotto (Assets) e fai doppio clic: compare **Stafir.app**.
2. Trascina **Stafir.app** nella cartella **Applicazioni**.
3. Prima apertura (l'app non è firmata con un account sviluppatore Apple a pagamento):
   - fai clic destro su Stafir → **Apri** → **Apri**;
   - se macOS dice che non può verificarla: **Impostazioni di Sistema → Privacy e sicurezza**, in fondo
     c'è «Stafir è stata bloccata» → **Apri comunque** → inserisci la password;
   - in alternativa, nel Terminale: `xattr -dr com.apple.quarantine /Applications/Stafir.app`
4. Alla prima apertura Stafir chiede l'accesso alla **libreria Foto**: scegli **Consenti accesso completo**
   (con l'accesso limitato vede solo le foto che scegli).

## Cosa provare

- [ ] **Velocità**: *Impostazioni → Velocità → Misura la velocità*. Misura sul tuo Mac (con il Neural Engine vero)
      anteprime al secondo, apertura a schermo intero, analisi e ricerca.
- [ ] **Libreria**: le foto e i video compaiono divisi per mese; la barra in basso a sinistra mostra la lettura
      e poi l'analisi («ne mancano…, N foto al secondo»).
- [ ] **Cartelle**: *Archivio → Aggiungi una cartella…* (⇧⌘O) per foto che non sono in Foto (dischi esterni, download…).
- [ ] **Anteprime**: cursore in alto a destra o ⌘+ / ⌘− per ingrandirle e rimpicciolirle.
- [ ] **Visualizzatore**: doppio clic su una foto; frecce ← → per scorrere, Esc per chiudere, ⌘I per le informazioni
      (data, luogo, persone, cosa c'è nella foto, testo letto). Doppio clic sulla foto per lo zoom. I video si riproducono.
- [ ] **Ricerca in italiano o in inglese** (campo in alto): «cani al mare», «scontrini di marzo», «foto di WhatsApp»,
      «video dell'estate scorsa», «foto a Roma», «carbonara» (cerca anche nel testo dentro le foto);
      «dogs at the beach», «receipts from March», «videos from last summer», «photos in Rome».
- [ ] **Persone**: nella barra laterale; clic destro → *Dai un nome…*. Poi cerca «foto con <nome>» / «photos with <name>».
- [ ] **Luoghi**: le città dove hai scattato (dal GPS, senza internet).
- [ ] **Album**: *Tutti gli album → Nuovo album*, oppure seleziona foto → clic destro → *Aggiungi a un album…*.
- [ ] **Comandi** scritti nella ricerca, con scheda Esegui/Annulla:
      «crea l'album Mare con le foto della spiaggia», «aggiungi ai preferiti le foto di Firenze»,
      «sposta nel cestino gli screenshot del 2022», «create an album called Sea with beach photos».
      Il cestino chiede sempre conferma.
- [ ] **Fotoritocco**: seleziona una foto e premi ⌘E (o clic destro → *Modifica…*, o il pulsante nel visualizzatore).
      - *Regola*: Migliora automaticamente, esposizione, luci, ombre, colore, calore, vignettatura, nitidezza,
        **Correggi sfocatura** e **Correggi mosso** (con la direzione del mosso). Doppio clic su un cursore lo azzera.
      - *Filtri*: 11 filtri con intensità. *Ritaglia*: ruota, specchia, raddrizza, proporzioni, angoli trascinabili.
      - *Soggetto*: sfondo sfocato, colore solo sul soggetto, sfondo bianco o trasparente (riconosciuto sul Mac).
      - Tieni premuto **Confronta** per vedere l'originale; ⌘Z annulla; ⌘S **salva una copia** accanto all'originale
        («IMG_1234 modificata.jpg») con la stessa data e posizione. L'originale non viene mai toccato.
- [ ] **Montaggio video**: seleziona un video e premi ⌘E. Sposta la testina sulla striscia; **I** = inizio, **O** = fine,
      **X** due volte = togli un pezzo; ruota, senza audio, velocità (0,25×–4×), *Unisci un altro video…*,
      *Anteprima del risultato*. ⌘S salva un nuovo video (solo tagli = copia istantanea senza perdita di qualità).
- [ ] **Analisi solo in carica**: sui portatili l'analisi parte quando il Mac è collegato alla corrente
      (*Impostazioni → Analizza anche a batteria* per cambiarlo).

## Dati

Il catalogo è in `~/Library/Application Support/Stafir/`. Per ricominciare da zero basta cancellare quella cartella.

---

# Stafir for Mac (Apple Silicon) – install and try it

Native app for Macs with Apple chips (M1–M4…), macOS 14 Sonoma or later. Analysis runs on the **Neural Engine**
(Apple Vision + Core ML), photo editing on the **GPU** (Core Image/Metal), video editing on the Mac's **hardware encoder**.
Nothing leaves your Mac. The app follows the Mac's language (Italian or English); change it in *Settings → Language*.

## Install

1. Download **Stafir-Mac-buildN.zip** from Assets below and double-click it to get **Stafir.app**.
2. Drag **Stafir.app** into **Applications**.
3. First launch (the app isn't signed with a paid Apple developer account): right-click → **Open** → **Open**.
   If macOS refuses: **System Settings → Privacy & Security** → «Stafir was blocked» → **Open Anyway**.
   Or in Terminal: `xattr -dr com.apple.quarantine /Applications/Stafir.app`
4. Allow **full access** to the Photos library when asked.

## What to try

- [ ] **Speed**: *Settings → Speed → Measure speed* (thumbnails per second, full-screen open, analysis, search on your Mac).
- [ ] **Search** in English or Italian: «dogs at the beach», «receipts from March», «videos from last summer»,
      «photos in Rome», «photos with <name>», «carbonara» (also searches text inside photos).
- [ ] **Commands** in the search field: «create an album called Sea with beach photos», «add the photos of Florence to favorites»,
      «move the screenshots of 2022 to the trash».
- [ ] **People**, **Places**, **Albums** in the sidebar; right-click a person → *Name…*.
- [ ] **Photo editor**: select a photo and press ⌘E — auto enhance, light, color, fix blur, fix motion blur, 11 filters,
      crop/rotate/straighten, subject effects (blurred, white or transparent background). Hold **Compare** for the original,
      ⌘Z undoes, ⌘S **saves a copy** next to the original with the same date and location. The original is never changed.
- [ ] **Video editor**: select a video and press ⌘E — I = start, O = end, X twice = remove a piece; rotate, mute, speed,
      *Join another video…*, *Preview result*; ⌘S saves a new video (cuts only = instant lossless copy).

Data lives in `~/Library/Application Support/Stafir/`; delete that folder to start over.
