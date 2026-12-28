#!/bin/sh
# Tests the logic, then builds "SNSwap.app" for Apple silicon Macs and zips it.
# The app people download has no demo mode and goes to ../consumer/.
# "sh build.sh demo" instead builds a developer copy with demo mode to ../dev/ (no zip).
set -e
cd "$(dirname "$0")"
MODE=${1:-consumer}
TMP=$(mktemp -d)
swiftc Core.swift Demo.swift tests/main.swift -o "$TMP/tests"
"$TMP/tests"

if [ "$MODE" = demo ]; then
  APP="../dev/SNSwap-Demo.app"; SOURCES="Core.swift Demo.swift Device.swift Style.swift App.swift"; FLAGS="-DDEMO"; ID=local.snswap.demo
else
  APP="../consumer/SNSwap.app"; SOURCES="Core.swift Device.swift Style.swift App.swift"; FLAGS=""; ID=local.snswap
fi
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "Controller US.png" "Controller EU.png" "Controller JP.png" "$APP/Contents/Resources/"
swiftc -O -parse-as-library $FLAGS -target arm64-apple-macos12.0 $SOURCES \
  -o "$APP/Contents/MacOS/SNSwap"
if [ -f make-icon.swift ]; then  # the app icon is not part of the open source release
  swift make-icon.swift "$TMP/AppIcon.iconset"
  iconutil -c icns "$TMP/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
fi
cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>__ID__</string>
  <key>CFBundleName</key><string>SNSwap</string>
  <key>CFBundleExecutable</key><string>SNSwap</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
sed -i "" "s/__ID__/$ID/" "$APP/Contents/Info.plist"
codesign --force --sign - "$APP"
if [ "$MODE" = demo ]; then rm -rf "$TMP"; echo "Built $APP (developer copy, not for sharing)"; exit 0; fi
mkdir -p ../app-downloads
rm -f "../app-downloads/SNSwap-mac.zip"
ditto -c -k --norsrc --noextattr --keepParent "$APP" "../app-downloads/SNSwap-mac.zip"
zip -jqX "../app-downloads/SNSwap-mac.zip" "READ ME FIRST.txt" LICENSE ARTWORK.txt
rm -rf "$TMP"
echo "Built $APP"
