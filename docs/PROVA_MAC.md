# Stafir per Mac (Apple Silicon) – come installarlo e provarlo

Versione nativa per Mac con chip Apple (M1, M2, M3, M4…), macOS 14 Sonoma o successivo.
Scritta in Swift/SwiftUI: l'analisi usa **Apple Vision** e **Core ML** sul **Neural Engine** del Mac.
Tutto resta sul Mac: nessun dato va su internet.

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

- [ ] **Libreria**: le foto e i video compaiono divisi per mese; la barra in basso a sinistra mostra la lettura
      e poi l'analisi («ne mancano…, N foto al secondo»).
- [ ] **Cartelle**: *Archivio → Aggiungi una cartella…* (⇧⌘O) per foto che non sono in Foto (dischi esterni, download…).
- [ ] **Anteprime**: cursore in alto a destra o ⌘+ / ⌘− per ingrandirle e rimpicciolirle.
- [ ] **Visualizzatore**: doppio clic su una foto; frecce ← → per scorrere, Esc per chiudere, ⌘I per le informazioni
      (data, luogo, persone, cosa c'è nella foto, testo letto). Doppio clic sulla foto per lo zoom. I video si riproducono.
- [ ] **Ricerca in italiano** (campo in alto): «cani al mare», «scontrini di marzo», «foto di WhatsApp»,
      «video dell'estate scorsa», «foto a Roma», «selfie», «carbonara» (cerca anche nel testo dentro le foto).
      Sotto la ricerca compaiono le parti della frase capite e il tempo impiegato.
- [ ] **Persone**: nella barra laterale; clic destro → *Dai un nome…*. Poi cerca «foto con <nome>».
      Se dai lo stesso nome a due gruppi, Stafir li unisce.
- [ ] **Luoghi**: le città dove hai scattato (dal GPS, senza internet).
- [ ] **Album**: *Tutti gli album → Nuovo album*, oppure seleziona foto (clic, ⌘-clic, ⇧-clic) → clic destro →
      *Aggiungi a un album…*.
- [ ] **Comandi** scritti nella ricerca, con scheda Esegui/Annulla:
      «crea l'album Mare con le foto della spiaggia», «aggiungi ai preferiti le foto di Firenze»,
      «condividi le foto di ieri», «sposta in Archivio gli screenshot», «sposta nel cestino gli screenshot del 2022».
      Il cestino chiede sempre conferma: i file vanno nel Cestino del Mac, le foto di Foto in «Eliminati di recente».
- [ ] **Analisi solo in carica**: sui portatili l'analisi parte quando il Mac è collegato alla corrente
      (*Impostazioni → Analizza anche a batteria* per cambiarlo).

## Cosa non c'è ancora sul Mac

Il fotoritocco e il montaggio video dell'app Android (su Mac si possono usare Foto o iMovie).

## Dati

Il catalogo è in `~/Library/Application Support/Stafir/`. Per ricominciare da zero basta cancellare quella cartella.
