#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
rm -rf build && mkdir -p build/LockIn.app/Contents/{MacOS,Resources}
cp Resources/LockIn.icns build/LockIn.app/Contents/Resources/
swiftc -O Core/Core.swift Daemon/DNS.swift Daemon/Portal.swift App/BreakEngine.swift Tests/main.swift -o build/tests && build/tests
swiftc -O Core/Core.swift Daemon/*.swift -o build/lockind
swiftc -O Core/Core.swift MCP/main.swift -o build/LockIn.app/Contents/MacOS/lockin-mcp
swiftc -O -parse-as-library Core/Core.swift App/*.swift -o build/LockIn.app/Contents/MacOS/LockIn
cat > build/LockIn.app/Contents/Info.plist <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>app.lockin.mac</string>
<key>CFBundleName</key><string>LockIn</string>
<key>CFBundleExecutable</key><string>LockIn</string>
<key>CFBundleIconFile</key><string>LockIn</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSAppleEventsUsageDescription</key><string>LockIn reloads blocked tabs when a session starts, so videos already open stop playing.</string>
<key>CFBundleURLTypes</key><array><dict><key>CFBundleURLName</key><string>app.lockin.mac</string>
<key>CFBundleURLSchemes</key><array><string>lockin</string></array></dict></array>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force -s - build/lockind
codesign --force -s - build/LockIn.app/Contents/MacOS/lockin-mcp
codesign --force -s - build/LockIn.app
