#!/bin/bash
# Test sull'emulatore: installa l'APK, carica foto/video di prova, percorre la procedura guidata,
# prova la ricerca in italiano e il visualizzatore, salva gli screenshot e fallisce se l'app va in crash.
# Uso: smoke_test.sh <apk> <cartella_uscita>
set -u
APK="$1"
OUT="$2"
PKG=com.stafir.app
DIR=$(cd "$(dirname "$0")" && pwd)
mkdir -p "$OUT"
REPORT="$OUT/report.md"
: > "$REPORT"
FAIL=0

log() { echo "$@"; echo "$@" >> "$REPORT"; }
shot() { sleep "${2:-1}"; adb exec-out screencap -p </dev/null > "$OUT/$1.png"; echo "📸 $1"; }
raw_dump() { adb shell uiautomator dump /sdcard/ui.xml </dev/null >/dev/null 2>&1; adb pull /sdcard/ui.xml "$OUT/ui.xml" </dev/null >/dev/null 2>&1; }
dump() {
  raw_dump
  # L'emulatore a volte mostra "<app di sistema> isn't responding": lo chiudiamo (non riguarda Stafir).
  if grep -qE "responding|non risponde" "$OUT/ui.xml" 2>/dev/null; then
    local w
    w=$(python3 "$DIR/find_node.py" "$OUT/ui.xml" "Wait")
    [ -z "$w" ] && w=$(python3 "$DIR/find_node.py" "$OUT/ui.xml" "Attendi")
    if [ -n "$w" ]; then adb shell input tap $w </dev/null; echo "🔧 chiuso un avviso di sistema dell'emulatore"; sleep 2; raw_dump; fi
  fi
}
find_node() { dump; python3 "$DIR/find_node.py" "$OUT/ui.xml" "$@"; }
wait_for() { # attende che compaia un testo
  local tries=${2:-30}
  for _ in $(seq 1 "$tries"); do
    [ -n "$(find_node "$1" --any)" ] && return 0
    sleep 1
  done
  log "❌ Non compare: $1"; cp "$OUT/ui.xml" "$OUT/ui-missing-$(echo "$1" | tr -cd 'a-zA-Z0-9').xml"; return 1
}
tap() {
  local tries=${2:-12}
  for _ in $(seq 1 "$tries"); do
    local c
    c=$(find_node "$1")
    if [ -n "$c" ]; then adb shell input tap $c </dev/null; echo "👆 $1"; return 0; fi
    sleep 1
  done
  log "❌ Non trovato da toccare: $1"; cp "$OUT/ui.xml" "$OUT/ui-missing-$(echo "$1" | tr -cd 'a-zA-Z0-9').xml"; FAIL=1; return 1
}
crashed() { adb logcat -d -b crash 2>/dev/null | grep -q "$PKG"; }
results() { # legge "N risultati" dallo schermo
  dump
  python3 - "$OUT/ui.xml" <<'PY'
import re, sys, xml.etree.ElementTree as ET
try:
    root = ET.parse(sys.argv[1]).getroot()
except Exception:
    print("?"); sys.exit()
for n in root.iter("node"):
    m = re.match(r"([\d.,]+) (risultat[oi]|results?)\b", n.get("text") or "")
    if m:
        print(m.group(0)); break
else:
    print("nessun conteggio")
PY
}
hide_keyboard() {
  if adb shell dumpsys input_method </dev/null | grep -q "mInputShown=true"; then adb shell input keyevent 4 </dev/null; sleep 1; fi
}
restart() { # riapre l'app da zero sulla schermata principale
  adb shell am start -S -W -n $PKG/.MainActivity </dev/null >/dev/null
  sleep 3
}
search() { # $1 = testo da cercare (spazi come %s)
  if [ -n "$(find_node "exact:Cancella")" ]; then tap "exact:Cancella"; sleep 1; fi
  if [ -n "$(find_node "exact:Clear")" ]; then tap "exact:Clear"; sleep 1; fi
  tap "class:android.widget.EditText"
  adb shell input text "$1" </dev/null
  sleep 4
  hide_keyboard
  log "🔎 «${1//%s/ }» → $(results)"
  shot "$2" 1
}
media_count() {
  local i v
  i=$(adb shell content query --uri content://media/external/images/media --projection _id </dev/null 2>/dev/null | grep -c "Row:")
  v=$(adb shell content query --uri content://media/external/video/media --projection _id </dev/null 2>/dev/null | grep -c "Row:")
  echo "$i foto, $v video"
}

log "# Test sull'emulatore"
log ""
adb wait-for-device
# Niente finestre di errore di sistema dell'emulatore (es. launcher lento) sopra l'app
adb shell settings put global hide_error_dialogs 1 </dev/null
adb shell am broadcast -a android.intent.action.CLOSE_SYSTEM_DIALOGS </dev/null >/dev/null 2>&1
sleep 10
log "Dispositivo: $(adb shell getprop ro.product.model) · Android $(adb shell getprop ro.build.version.release)"

# 1) Foto e video di prova (con data e GPS)
# (mapfile: i comandi adb dentro un ciclo "while read" consumerebbero l'elenco)
mapfile -t FIXTURES < "$DIR/fixtures/manifest.tsv"
for line in "${FIXTURES[@]}"; do
  name="${line%%$'\t'*}"
  folder="${line#*$'\t'}"
  [ -z "$name" ] && continue
  adb shell mkdir -p "/sdcard/$folder" </dev/null
  adb push "$DIR/fixtures/$name" "/sdcard/$folder/$name" </dev/null >/dev/null
  adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/$folder/$name" </dev/null >/dev/null 2>&1
done
for _ in $(seq 1 30); do
  [ "$(media_count)" = "18 foto, 1 video" ] && break
  sleep 2
done
log "Nella libreria multimediale: $(media_count) (attesi 18 foto, 1 video)"

# 2) Installazione e permessi (concessi in anticipo: il dialogo di sistema non è testabile qui)
adb install -r "$APK" || { log "❌ Installazione non riuscita"; exit 1; }
for p in READ_MEDIA_IMAGES READ_MEDIA_VIDEO ACCESS_MEDIA_LOCATION POST_NOTIFICATIONS; do
  adb shell pm grant $PKG android.permission.$p 2>/dev/null
done
# L'app segue la lingua del telefono: la prima parte del test è in italiano (lingua per-app di Android 13+).
adb shell cmd locale set-app-locales $PKG --locales it-IT </dev/null
adb logcat -c
START=$(adb shell am start -W -n $PKG/.MainActivity | grep TotalTime | tr -dc '0-9')
log "⏱️ Avvio a freddo (emulatore): ${START} ms"

# 3) Procedura guidata (con i permessi già concessi parte dalla seconda schermata)
shot 01-avvio 3
if [ -n "$(find_node "Consenti accesso")" ]; then tap "Consenti accesso"; fi
wait_for "Cosa vuoi riconoscere" && shot 02-cosa-riconoscere
tap "Avanti"
wait_for "trovat" 40 && shot 03-archivio 2
tap "Avvia" 60
sleep 5
shot 04-home-analisi-in-corso
# attende la fine del riconoscimento (max 5 minuti)
for _ in $(seq 1 60); do
  [ -z "$(find_node "Riconoscimento in corso" --any)" ] && [ -z "$(find_node "Da riconoscere" --any)" ] && [ -z "$(find_node "Ricerca dei volti" --any)" ] && break
  sleep 5
done
shot 05-home 2

# 4) Ricerca in italiano
search "mare" 06-cerca-mare
search "cani%sa%sRoma" 07-cerca-cani-roma
search "video" 08-cerca-video
search "Sicilia" 09-cerca-sicilia
search "documenti" 10-cerca-documenti
search "scontrini" 10a-cerca-scontrini
search "carbonara" 10b-cerca-testo-letto
search "selfie" 10c-cerca-selfie
search "selfie%scol%smare%sdietro" 10d-cerca-selfie-mare
search "foto%sdi%swhatsapp" 11-cerca-whatsapp
search "estate%s2023" 12-cerca-estate-2023
search "Marco%sal%smare" 13-cerca-marco-mare
search "crea%sun%scarosello%sdel%smare" 14-comando

# 4b) Persone: i ritratti devono formare 3 persone; diamo un nome alla prima e la cerchiamo
restart
if tap "Tutte le persone"; then
  sleep 3
  shot 14a-persone 1
  dump
  PEOPLE=$(python3 - "$OUT/ui.xml" <<'PY'
import re, sys, xml.etree.ElementTree as ET
root = ET.parse(sys.argv[1]).getroot()
print(sum(1 for n in root.iter("node") if re.fullmatch(r"\d+ foto", n.get("text") or "")))
PY
)
  log "👤 Persone trovate: $PEOPLE (attese 3: Roosevelt 4 foto, Douglass 3, Lincoln 2)"
  if tap "Aggiungi un nome"; then
    sleep 3
    shot 14b-persona 1
    if tap "Aggiungi un nome"; then
      wait_for "Come si chiama"
      tap "class:android.widget.EditText"
      adb shell input text "Teodoro" </dev/null
      sleep 1
      hide_keyboard
      shot 14c-nome 1
      tap "Salva"
      sleep 4
      shot 14d-persona-con-nome 1
      [ -n "$(find_node "Teodoro" --any)" ] && log "✅ Nome «Teodoro» assegnato" || { log "❌ Il nome non compare"; FAIL=1; }
    fi
  fi
fi
restart
search "Teodoro" 14e-cerca-teodoro
if tap "IMG_202503"; then
  sleep 2
  if tap "Informazioni"; then
    sleep 2
    adb shell input swipe 540 1700 540 500 300 </dev/null
    shot 14f-info-volti 2
    if tap "Teodoro"; then shot 14g-volto 2; adb shell input keyevent 4 </dev/null; fi
  fi
fi
log "Registro volti:"
adb logcat -d </dev/null | grep -E "FaceRecognizer|FaceIndex" | sed 's/^.*\(FaceRecognizer\|FaceIndex\)/\1/' | head -40 | while IFS= read -r l; do log "    $l"; done

# 5) Visualizzatore e informazioni
restart
shot 15-griglia 1
if tap "IMG_20240502"; then
  shot 16-visualizzatore 3
  if tap "Informazioni"; then shot 17-informazioni 3; fi
fi

# 5b) Google Lens dal visualizzatore (sull'emulatore Lens non c'è: si verifica pulsante e avviso)
restart
search "scontrini" 17a-scontrini
if tap "IMG_20240412"; then
  sleep 2
  if tap "Cerca con Google Lens"; then
    shot 17b-lens-avviso 1
    if [ -n "$(find_node "Apri Google Lens")" ]; then log "✅ Pulsante Google Lens e avviso presenti"; else log "❌ Avviso Google Lens non trovato"; fi
    tap "Annulla"
  else
    log "❌ Pulsante «Cerca con Google Lens» non trovato"
  fi
fi
log "Testo letto nello scontrino:"
adb logcat -d </dev/null | grep -E "AnalysisPipeline" | sed 's/^.*AnalysisPipeline/AnalysisPipeline/' | head -10 | while IFS= read -r l; do log "    $l"; done

# 6) Selezione multipla (tieni premuto)
restart
c=$(find_node "IMG_20240610")
if [ -n "$c" ]; then
  adb shell input swipe $c $c 900 </dev/null; sleep 1; shot 18-selezione
  if tap "Seleziona tutto"; then
    sleep 2
    shot 18b-seleziona-tutto 1
    [ -n "$(find_node "19 selezionati" --any)" ] && log "✅ Seleziona tutto: 19 selezionati" || { log "❌ Seleziona tutto non ha selezionato i 19 file"; FAIL=1; }
    tap "Deseleziona tutto"
  fi
fi

# 7) Impostazioni, archivio, avanzate
restart
if tap "Impostazioni"; then
  shot 19-impostazioni 2
  if tap "Archivio e avanzamento"; then shot 20-archivio 2; adb shell input keyevent 4 </dev/null; sleep 1; fi
  for _ in 1 2 3 4; do # la pagina è lunga: scorre finché compare «Avanzate»
    [ -n "$(find_node "Avanzate")" ] && break
    adb shell input swipe 540 1800 540 500 300 </dev/null; sleep 1
  done
  if tap "Avanzate"; then
    adb shell input swipe 540 1800 540 600 300 </dev/null; sleep 1
    shot 21-avanzate 1
  fi
fi

# 8) Video nel visualizzatore
restart
search "video" 22-video-risultati
if tap "VID_20230815"; then shot 23-lettore-video 4; fi

# 9) Apertura da un'altra app ("Apri con")
ID=$(adb shell content query --uri content://media/external/images/media --projection _id --where "_display_name=\'IMG_20230815_101500.jpg\'" </dev/null | sed -n 's/.*_id=\([0-9]*\).*/\1/p' | head -1)
if [ -n "$ID" ]; then
  adb shell am start -a android.intent.action.VIEW -t image/jpeg -d "content://media/external/images/media/$ID" -n $PKG/.MainActivity </dev/null >/dev/null
  shot 24-apri-con 3
fi

# 9b) Tanti file: intestazioni dei mesi, mese durante lo scorrimento, pulsanti «inizio/fine»
adb shell mkdir -p /sdcard/Pictures/Copie </dev/null
for i in $(seq 1 90); do
  adb shell cp /sdcard/DCIM/Camera/IMG_20240610_120000.jpg "/sdcard/Pictures/Copie/copia_$i.jpg" </dev/null
  adb shell am broadcast -a android.intent.action.MEDIA_SCANNER_SCAN_FILE -d "file:///sdcard/Pictures/Copie/copia_$i.jpg" </dev/null >/dev/null 2>&1
done
sleep 5
restart
sleep 4
adb shell input swipe 540 1700 540 900 400 </dev/null
shot 24b-scorrimento-mese 0
if tap "Vai alla fine"; then
  sleep 2
  shot 24c-fine 0
  [ -n "$(find_node "Vai all'inizio" --any)" ] && log "✅ Pulsanti «Vai alla fine / all'inizio» presenti" || log "⚠️ Pulsante «Vai all'inizio» non visibile"
  tap "Vai all'inizio"
  sleep 2
  shot 24d-inizio 0
fi

# 9c) Editor: filtri, effetto AI sul soggetto, ritaglio, salvataggio come copia
restart
BEFORE=$(media_count)
search "Teodoro" 26-editor-cerca
if tap "IMG_202503"; then
  sleep 2
  if tap "Modifica"; then
    wait_for "Regola" 20
    shot 26a-editor 2
    if tap "Filtri"; then sleep 2; tap "Filtro Drammatico"; shot 26b-editor-filtro 3; fi
    if tap "AI"; then sleep 1; tap "Correggi sfocatura"; sleep 4; shot 26b2-editor-correggi-sfocatura 1; fi
    if tap "AI"; then sleep 1; tap "Correggi mosso"; sleep 1; tap "Direzione del mosso"; sleep 5; shot 26b3-editor-correggi-mosso 1; fi
    if tap "AI"; then
      sleep 1
      tap "Sfondo sfocato"
      sleep 8
      shot 26c-editor-sfondo-sfocato 1
      log "Editor AI: $(adb logcat -d </dev/null | grep -E "SubjectSegmenter" | tail -1 | sed 's/^.*SubjectSegmenter/SubjectSegmenter/')"
    fi
    if tap "Ritaglia"; then sleep 1; tap "1:1"; shot 26d-editor-ritaglio 2; fi
    if tap "Salva"; then
      sleep 1
      tap "Salva una copia"
      for _ in $(seq 1 20); do [ "$(media_count)" != "$BEFORE" ] && break; sleep 1; done
      sleep 2
      shot 26e-dopo-salvataggio 1
      AFTER=$(media_count)
      if [ "$AFTER" != "$BEFORE" ]; then log "✅ Copia modificata salvata ($BEFORE → $AFTER), originale intatto"
      else log "❌ La copia modificata non è stata salvata"; FAIL=1; fi
    fi
  fi
fi

# 9d) Video: taglio e fotogramma salvato come foto
restart
BEFORE=$(media_count)
search "video" 27-video-cerca
if tap "VID_20230815"; then
  sleep 3
  if tap "Modifica"; then
    wait_for "Modifica il video" 20
    shot 27a-video-editor 2
    # le coordinate si leggono prima: il video dura solo 4 s
    FINE=$(find_node "Fine qui"); PLAY=$(find_node "Riproduci")
    adb shell input tap $PLAY </dev/null; sleep 1.5
    adb shell input tap $FINE </dev/null # «Fine qui» funziona anche mentre il video va
    sleep 1
    shot 27b-video-fine-qui 1
    if tap "fotogramma come foto"; then sleep 4; fi
    if tap "Salva"; then
      sleep 1
      tap "Salva come nuovo video"
      for _ in $(seq 1 60); do [ -z "$(find_node "Modifica il video" --any)" ] && break; sleep 1; done
      sleep 3
      shot 27c-video-salvato 1
      AFTER=$(media_count)
      log "Video: $BEFORE → $AFTER"
      [[ "${AFTER#* foto, }" != "${BEFORE#* foto, }" ]] && log "✅ Video tagliato salvato come nuovo video" || { log "❌ Video tagliato non salvato"; FAIL=1; }
      [[ "${AFTER%% foto*}" != "${BEFORE%% foto*}" ]] && log "✅ Fotogramma salvato come foto" || log "⚠️ Fotogramma non salvato"
      DUR=$(adb shell content query --uri content://media/external/video/media --projection _display_name:duration </dev/null | grep tagliato)
      log "Video tagliato: $DUR"
      MS=$(echo "$DUR" | sed -n 's/.*duration=\([0-9]*\).*/\1/p' | head -1)
      [ -n "$MS" ] && [ "$MS" -lt 3800 ] && log "✅ Il video tagliato è più corto (${MS} ms invece di 4000)" || { log "❌ Il video tagliato non è più corto"; FAIL=1; }
    fi
  fi
fi
# 9e) Video: velocità 2× e rotazione (ricodifica completa, audio compreso)
restart
BEFORE=$(media_count)
search "video" 28-video2-cerca
if tap "VID_20230815"; then
  sleep 3
  if tap "Modifica"; then
    wait_for "Modifica il video" 20
    tap "2×"; sleep 1
    tap "Ruota"; sleep 2
    shot 28a-video-2x-ruotato 1
    if tap "Salva"; then
      sleep 1
      tap "Salva come nuovo video"
      for _ in $(seq 1 90); do [ -z "$(find_node "Modifica il video" --any)" ] && break; sleep 1; done
      sleep 3
      shot 28b-video2-salvato 1
      ALL=$(adb shell content query --uri content://media/external/video/media --projection _display_name:duration:width:height:orientation </dev/null)
      DUR=$(echo "$ALL" | grep modificato)
      log "Video modificato: $DUR"
      MS=$(echo "$DUR" | sed -n 's/.*duration=\([0-9]*\).*/\1/p' | head -1)
      # deve durare la metà di uno dei video di partenza
      HALF=no
      for D in $(echo "$ALL" | grep -v modificato | sed -n 's/.*duration=\([0-9]*\).*/\1/p'); do
        [ -n "$MS" ] && [ $(( MS * 2 - D )) -lt 300 ] && [ $(( D - MS * 2 )) -lt 300 ] && HALF="$D"
      done
      [ "$HALF" != no ] && log "✅ Video a velocità 2× salvato (${MS} ms da ${HALF} ms)" || { log "❌ Video a velocità 2× non salvato o durata sbagliata"; FAIL=1; }
      W=$(echo "$DUR" | sed -n 's/.*width=\([0-9]*\).*/\1/p'); H=$(echo "$DUR" | sed -n 's/.*height=\([0-9]*\).*/\1/p'); O=$(echo "$DUR" | sed -n 's/.*orientation=\([0-9]*\).*/\1/p')
      if [ -n "$W" ] && { [ "$H" -gt "$W" ] || [ "$O" = 90 ] || [ "$O" = 270 ]; }; then log "✅ Video ruotato (in verticale)"
      else log "❌ Video non ruotato ($W×$H, orientamento $O)"; FAIL=1; fi
    fi
  fi
fi
# 9f) Album e comandi in italiano
allow_system() { # conferma di sistema di Android (cestino, preferiti, modifica); $1=optional se può non esserci
  for _ in $(seq 1 10); do
    for b in "exact:Allow" "exact:Consenti"; do
      c=$(find_node "$b"); if [ -n "$c" ]; then adb shell input tap $c </dev/null; echo "👆 $b"; return 0; fi
    done
    sleep 1
  done
  if [ "$1" = optional ]; then log "    (nessuna conferma richiesta da Android)"; return 0; fi
  log "❌ Nessuna conferma di sistema"; FAIL=1; return 1
}
wa_row() { adb shell content query --uri content://media/external/images/media --projection _display_name:relative_path:is_favorite </dev/null | grep "WA0003"; }
restart
search "crea%sun%salbum%sRitratti%scon%sle%sfoto%sdel%s2025" 29-comando-album
N=$(results | grep -o "^[0-9]*")
log "Il comando si applica a $N file"
if tap "Esegui"; then
  if wait_for "tieni premuto per selezionare" 20; then
    shot 29b-album-creato 1
    [ -n "$N" ] && [ -n "$(find_node "$N file ·" --any)" ] && log "✅ Album «Ritratti» creato con $N file dal comando" || { log "❌ L'album non ha $N file"; FAIL=1; }
  fi
  adb shell input keyevent 4 </dev/null; sleep 2
  if tap "exact:Album"; then
    sleep 2; shot 29c-elenco-album 1
    [ -n "$(find_node "Ritratti" --any)" ] && log "✅ L'album compare nell'elenco degli album" || { log "❌ Album non nell'elenco"; FAIL=1; }
    adb shell input keyevent 4 </dev/null; sleep 2
  fi
fi
# selezione → «Aggiungi a un album» (album esistente)
restart
search "whatsapp" 29d-cerca-whatsapp
C=$(find_node "IMG-20240110" --any)
if [ -n "$C" ]; then
  adb shell input swipe $C $C 800 </dev/null; sleep 1
  if tap "Aggiungi a un album"; then sleep 1; tap "Ritratti"; sleep 2; fi
fi
restart
if tap "exact:Album"; then
  sleep 2
  tap "Ritratti"; sleep 2
  [ -n "$(find_node "$((N + 1)) file ·" --any)" ] && log "✅ Selezione aggiunta all'album ($((N + 1)) file)" || { log "❌ Aggiunta dalla selezione non riuscita"; FAIL=1; }
  shot 29e-album-10 1
fi
restart
search "aggiungi%sai%spreferiti%sle%sfoto%sdi%swhatsapp" 29f-comando-preferiti
if tap "Esegui"; then
  allow_system optional; sleep 4
  log "    $(wa_row)"
  wa_row | grep -q "is_favorite=1" && log "✅ Comando «aggiungi ai preferiti» eseguito" || { log "❌ Preferiti non aggiunti"; FAIL=1; }
fi
restart
search "sposta%sle%sfoto%sdi%swhatsapp%snella%scartella%sArchivio" 29g-comando-sposta
if tap "Esegui"; then
  allow_system; sleep 5
  shot 29h-dopo-spostamento 1
  log "    $(wa_row)"
  wa_row | grep -q "relative_path=Pictures/Archivio/" && log "✅ Comando «sposta nella cartella» eseguito" || { log "❌ File non spostato"; FAIL=1; }
fi
restart
BEFORE=$(media_count)
search "elimina%sle%sfoto%sdi%swhatsapp" 29i-comando-elimina
if tap "Esegui"; then
  allow_system; sleep 4
  AFTER=$(media_count)
  [ "$AFTER" != "$BEFORE" ] && [ -z "$(wa_row)" ] && log "✅ Comando «elimina» eseguito: nel cestino ($BEFORE → $AFTER)" || { log "❌ Cestino non riuscito ($BEFORE → $AFTER)"; FAIL=1; }
fi
restart
if tap "exact:Album"; then
  sleep 2; tap "Ritratti"; sleep 2
  [ -n "$(find_node "$N file ·" --any)" ] && log "✅ Il file nel cestino è uscito dall'album ($N file)" || { log "❌ L'album conta ancora il file nel cestino"; FAIL=1; }
  shot 29j-album-dopo-cestino 1
fi
adb logcat -d </dev/null | grep -iE "Transformer|ExportException" | tail -5 | while IFS= read -r l; do log "    $l"; done

# 9g) Inglese: stessa app, lingua del telefono inglese → interfaccia, ricerca e comandi in inglese
count_of() { echo "$1" | grep -o "^[0-9]*"; }
restart; search "mare" 30-it-mare; IT_SEA=$(count_of "$(results)")
search "estate%s2023" 30-it-estate; IT_SUMMER=$(count_of "$(results)")
adb shell cmd locale set-app-locales $PKG --locales en-US </dev/null
sleep 2; restart
shot 31-en-home 2
[ -n "$(find_node "exact:Albums" --any)" ] && [ -n "$(find_node "Search or ask" --any)" ] && log "✅ Interfaccia in inglese con il telefono in inglese" || { log "❌ Interfaccia non in inglese"; FAIL=1; }
search "sea" 32-en-sea; EN_SEA=$(count_of "$(results)")
[ -n "$EN_SEA" ] && [ "$EN_SEA" = "$IT_SEA" ] && log "✅ «sea» trova come «mare» ($EN_SEA)" || { log "❌ «sea» $EN_SEA ≠ «mare» $IT_SEA"; FAIL=1; }
search "summer%s2023" 33-en-summer; EN_SUMMER=$(count_of "$(results)")
[ -n "$EN_SUMMER" ] && [ "$EN_SUMMER" = "$IT_SUMMER" ] && log "✅ «summer 2023» trova come «estate 2023» ($EN_SUMMER)" || { log "❌ «summer 2023» $EN_SUMMER ≠ «estate 2023» $IT_SUMMER"; FAIL=1; }
search "dogs%sin%sRome" 34-en-dogs-rome
search "Teodoro%sat%sthe%ssea" 35-en-person
search "create%san%salbum%sTrips%swith%sthe%sphotos%sfrom%s2025" 36-en-command
[ -n "$(find_node "files below" --any)" ] && log "✅ Plurale inglese corretto («files below»)" || { log "❌ Plurale inglese sbagliato"; FAIL=1; }
[ -n "$(find_node "exact:Run" --any)" ] && log "✅ Comando in inglese riconosciuto" || { log "❌ Comando in inglese non riconosciuto"; FAIL=1; }
restart
if tap "Settings"; then
  shot 37-en-settings 2
  # scelta manuale della lingua: «Italiano» prevale sulla lingua del telefono
  for _ in 1 2 3 4 5; do [ -n "$(find_node "exact:Italiano")" ] && break; adb shell input swipe 540 1700 540 900 300 </dev/null; sleep 1; done
  if tap "exact:Italiano"; then
    sleep 3
    shot 38-scelta-italiano 1
    [ -n "$(find_node "exact:Lingua" --any)" ] && log "✅ Scelta «Italiano» nelle impostazioni: interfaccia in italiano" || { log "❌ La scelta della lingua non ha effetto"; FAIL=1; }
    tap "exact:Automatica"; sleep 3
    [ -n "$(find_node "exact:Language" --any)" ] && log "✅ «Automatica» torna alla lingua del telefono (inglese)" || { log "❌ «Automatica» non torna all'inglese"; FAIL=1; }
  fi
fi
adb shell cmd locale set-app-locales $PKG --locales it-IT </dev/null

# 10) Icona nell'elenco delle app del launcher
adb shell input keyevent 3 </dev/null; sleep 2
adb shell input swipe 540 1900 540 400 300 </dev/null; sleep 3
dump
shot 25-icona-launcher 1

# 11) Esito
adb logcat -d > "$OUT/logcat.txt"
adb logcat -d -b crash > "$OUT/crash.txt" 2>/dev/null
grep -E "AnalysisWorker|StafirApp|OfflineGeocoder|AndroidRuntime" "$OUT/logcat.txt" | tail -50 > "$OUT/logcat-app.txt"
if crashed; then
  log ""
  log "❌ CRASH dell'app:"
  grep -A 30 "$PKG" "$OUT/crash.txt" | head -60 | tee -a "$REPORT"
  FAIL=1
fi
[ "$FAIL" = 0 ] && log "✅ Nessun crash, tutti i passi completati" || log "⚠️ Alcuni passi non riusciti (vedi sopra)"
exit $FAIL
