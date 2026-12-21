#!/bin/bash
# Compila build/SessionDock.app y build/session-dock-hook
# No ejecutar el receptor desde ~/Documents: macOS puede bloquearlo 15 s cuando se abre una app desde ahí.
set -euo pipefail
cd "$(dirname "$0")/.."
APP=build/SessionDock.app
mkdir -p "$APP/Contents/MacOS"
FLAGS=(-O -swift-version 5 -target arm64-apple-macosx14.0)
swiftc "${FLAGS[@]}" Sources/Shared/*.swift Sources/Hook/main.swift -o build/session-dock-hook & h=$!
swiftc "${FLAGS[@]}" Sources/Shared/*.swift Sources/App/*.swift -o "$APP/Contents/MacOS/SessionDock" & a=$!
wait $h; wait $a
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.alonsocarrasco3020-design.session-dock</string>
<key>CFBundleName</key><string>Session Dock</string>
<key>CFBundleExecutable</key><string>SessionDock</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
codesign --force --sign - build/session-dock-hook 2>/dev/null
codesign --force --sign - "$APP" 2>/dev/null
echo "Listo: $APP"
