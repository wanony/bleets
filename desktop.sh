#!/bin/bash
set -eu
cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$PATH"
name=Bleets
bundle_id=com.wanony.BleetsBlood
host=(Host/Adapter.swift Host/Artwork.swift Host/MenuBar.swift)
case ${1:-run} in
  check) name=BleetsBloodCheck; bundle_id=com.wanony.BleetsBloodCheck; host+=(-D CHECK Host/Check.swift Host/Fixture.swift) ;;
  dev) name=BleetsBlood; bundle_id=com.wanony.BleetsBloodDev; host+=(-D DEV) ;;
  build|run) ;;
  *) echo "Usage: ./desktop.sh [build|run|dev|check]" >&2; exit 2 ;;
esac
app="$PWD/build/$name.app"
bin="$app/Contents/MacOS"
mkdir -p "$bin/lib" "$app/Contents/Resources" Desktop/lib
iconset="$PWD/build/bleets.iconset"
mkdir -p "$iconset"
for n in 16 32 128 256 512; do
  sips -s format png -z "$n" "$n" docs/bleets-icon.png --out "$iconset/icon_${n}x${n}.png" >/dev/null
  twice=$((n*2))
  sips -s format png -z "$twice" "$twice" docs/bleets-icon.png --out "$iconset/icon_${n}x${n}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/Bleets.icns"
(cd core && blood check && blood test && blood build core --release --emit staticlib --emit-header ../build/core.h -o ../build/core.a)
lib=libBleetsHost.dylib
swiftc -target arm64-apple-macos15 -O -D BLOOD_DESKTOP -emit-library -import-objc-header build/core.h \
  App/{Server,Player}.swift "${host[@]}" build/core.a -Xlinker -install_name -Xlinker "@loader_path/lib/$lib" -o "$bin/lib/$lib"
cp "$bin/lib/$lib" Desktop/lib/
(cd Desktop && blood --frozen check && blood --frozen test --engine vm && blood --frozen build --release -o "$bin/Bleets")
cat >"$app/Contents/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Bleets</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleDisplayName</key><string>$name</string>
<key>CFBundleIdentifier</key><string>$bundle_id</string>
<key>CFBundleIconFile</key><string>Bleets.icns</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
</dict></plist>
PLIST
codesign --force --deep --sign - "$app"
codesign --verify --strict --deep "$app"
case ${1:-run} in
  check) "$bin/Bleets" ;;
  run|dev) open "$app" ;;
esac
