#!/bin/bash
set -e
cd "$(dirname "$0")"
export PATH="$HOME/.blood/bin:$PATH"
name=BleetsSwiftUI
flags=()
if [[ ${1:-} == check ]]; then
  name=BleetsSwiftUICheck
  flags=(-D CHECK Tests/Check.swift)
fi
app="build/$name.app"
mkdir -p "$app/Contents/MacOS"
(cd core && blood check && blood test && blood build core --release --emit staticlib --emit-header ../build/core.h -o ../build/core.a)
cat >"$app/Contents/Info.plist" <<PLIST
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>$name</string>
<key>CFBundleIdentifier</key><string>com.wanony.$name</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
</dict></plist>
PLIST
swiftc -target arm64-apple-macos15 -O -import-objc-header build/core.h App/*.swift "${flags[@]}" build/core.a -o "$app/Contents/MacOS/$name"
codesign --force --sign - "$app"
if [[ $name == BleetsSwiftUICheck ]]; then
  "$app/Contents/MacOS/$name"
else
  open "$app"
fi
