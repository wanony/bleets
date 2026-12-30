#!/bin/bash
set -eu
cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$PATH"
name=BleetsBlood
host=(Host/Adapter.swift Host/Artwork.swift)
case ${1:-run} in
  check) name=BleetsBloodCheck; host+=(-D CHECK Host/Check.swift Host/Fixture.swift) ;;
  build|run) ;;
  *) echo "Usage: ./desktop.sh [build|run|check]" >&2; exit 2 ;;
esac
app="$PWD/build/$name.app"
bin="$app/Contents/MacOS"
mkdir -p "$bin/lib" Desktop/lib
(cd core && blood check && blood test && blood build core --release --emit staticlib --emit-header ../build/core.h -o ../build/core.a)
lib=libBleetsHost.dylib
swiftc -target arm64-apple-macos15 -O -D BLOOD_DESKTOP -emit-library -import-objc-header build/core.h \
  App/{Server,Player}.swift "${host[@]}" build/core.a -Xlinker -install_name -Xlinker "@loader_path/lib/$lib" -o "$bin/lib/$lib"
cp "$bin/lib/$lib" Desktop/lib/
(cd Desktop && blood --frozen check && blood --frozen test --engine vm && blood --frozen build --release -o "$bin/Bleets")
cat >"$app/Contents/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Bleets</string>
<key>CFBundleName</key><string>Bleets</string>
<key>CFBundleIdentifier</key><string>com.wanony.$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
</dict></plist>
PLIST
codesign --force --deep --sign - "$app"
codesign --verify --strict --deep "$app"
case ${1:-run} in
  check) "$bin/Bleets" ;;
  run) open "$app" ;;
esac
