#!/bin/zsh
# Builds dist/Pulsebar.app. Pass --install to also copy it to /Applications and open it.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release --product Pulsebar
app=dist/Pulsebar.app
rm -rf "$app"; mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Pulsebar" "$app/Contents/MacOS/"
[[ -f dist/AppIcon.icns && dist/AppIcon.icns -nt scripts/icon.swift ]] || { swift scripts/icon.swift dist/AppIcon.iconset; iconutil -c icns dist/AppIcon.iconset -o dist/AppIcon.icns; }
cp dist/AppIcon.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.pulsebar</string>
<key>CFBundleName</key><string>Pulsebar</string>
<key>CFBundleExecutable</key><string>Pulsebar</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app"
echo "Built $PWD/$app"
if [[ "${1:-}" == --install ]]; then
  osascript -e 'if application id "local.pulsebar" is running then tell application id "local.pulsebar" to quit' 2>/dev/null || true
  # Opening it while the old copy is still quitting fails.
  for _ in {1..50}; do pgrep -qf '^/Applications/Pulsebar.app/' || break; sleep 0.1; done
  rm -rf /Applications/Pulsebar.app
  ditto "$app" /Applications/Pulsebar.app
  open /Applications/Pulsebar.app
  echo "Installed and opened /Applications/Pulsebar.app"
fi
