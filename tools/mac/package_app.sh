#!/bin/bash
# Crea Stafir.app dal binario compilato e dalle risorse.
# Uso: package_app.sh <binario> <cartella risorse> <cartella uscita> <numero build>
set -euo pipefail
BIN="$1"; RES="$2"; OUT="$3"; BUILD="$4"
APP="$OUT/Stafir.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Stafir"
cp "$RES/cities.tsv" "$APP/Contents/Resources/"
cp -R "$RES/FaceNet.mlmodelc" "$APP/Contents/Resources/"

# Icona
ICONSET="$OUT/AppIcon.iconset"
rm -rf "$ICONSET"; mkdir -p "$ICONSET"
SRC="$(dirname "$0")/../../mac/Resources/AppIcon-1024.png"
for s in 16 32 128 256 512; do
  sips -z $s $s "$SRC" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  sips -z $((s * 2)) $((s * 2)) "$SRC" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>it</string>
  <key>CFBundleExecutable</key><string>Stafir</string>
  <key>CFBundleIdentifier</key><string>com.stafir.mac</string>
  <key>CFBundleName</key><string>Stafir</string>
  <key>CFBundleDisplayName</key><string>Stafir</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.$BUILD</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSPhotoLibraryUsageDescription</key><string>Stafir legge la libreria Foto per riconoscere, ordinare e cercare foto e video. Tutto resta sul Mac.</string>
  <key>NSPhotoLibraryAddUsageDescription</key><string>Stafir crea album nella libreria Foto solo quando lo chiedi tu con un comando.</string>
</dict>
</plist>
PLIST

# Firma locale (senza account sviluppatore Apple)
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"
echo "Creato $APP"
