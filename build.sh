#!/bin/bash
# Builds release, assembles build/dotm.app, signs it, runs the self-check.
# `./build.sh install` also copies it to /Applications (macOS only honors the hide allow-list for apps there).
# Signing identity: the keychain's "Apple Development" certificate (override with IDENTITY=...), a stable
# identity so Accessibility / Screen Recording grants survive rebuilds.
set -euo pipefail
cd "$(dirname "$0")"
IDENTITY="${IDENTITY:-Apple Development}"
APP=build/dotm.app

swift build -c release
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/dotm "$APP/Contents/MacOS/dotm"
# Icon Composer file (edit it in Xcode's Icon Composer) -> Assets.car + AppIcon.icns fallback (actool needs absolute paths).
xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$PWD/$APP/Contents/Resources" --platform macosx \
  --minimum-deployment-target 27.0 --app-icon AppIcon --output-partial-info-plist "$PWD/build/icon.plist" >/dev/null
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>dev.ugogo.dotm</string>
  <key>CFBundleName</key><string>dotm</string>
  <key>CFBundleExecutable</key><string>dotm</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
  <key>LSUIElement</key><true/>
  <key>NSScreenCaptureUsageDescription</key><string>dotm captures menu bar icons to show them in its arranger.</string>
</dict></plist>
PLIST
codesign --force --sign "$IDENTITY" "$APP"
"$APP/Contents/MacOS/dotm" --selfcheck

if [ "${1:-}" = install ]; then
  rm -rf /Applications/dotm.app
  ditto "$APP" /Applications/dotm.app
  echo "installed /Applications/dotm.app"
fi
echo "built $APP"
