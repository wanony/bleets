#!/bin/bash
set -eu
cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$PATH"
app="$PWD/build/BleetsPreview.app"
bin="$app/Contents/MacOS"
mkdir -p "$bin/lib" Desktop/lib
(cd core && blood check && blood test && blood build core --release --emit staticlib --emit-header ../build/core.h -o ../build/core.a)
swiftc -target arm64-apple-macos15 -O -D CHECK -emit-library -import-objc-header build/core.h App/{Server,Player}.swift Host/*.swift build/core.a -Xlinker -install_name -Xlinker @loader_path/lib/libPreview.dylib -o Desktop/lib/libPreview.dylib
cp Desktop/lib/libPreview.dylib "$bin/lib/"
(cd Desktop && blood --frozen check && blood --frozen test --engine vm && blood --frozen build --release -o "$bin/BleetsPreview")
cat >"$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>BleetsPreview</string>
<key>CFBundleIdentifier</key><string>com.wanony.BleetsPreview</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
</dict></plist>
PLIST
codesign --force --deep --sign - "$app"
if [[ ${1:-} == check ]]; then
  "$bin/BleetsPreview" --check
else
  open -n "$app"
fi
