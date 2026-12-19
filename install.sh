#!/bin/bash
# Usage: sudo ./install.sh   (run ./build.sh first)
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "needs administrator rights"; exit 1; }
OWNER="${1:-${SUDO_USER:-}}"; id "$OWNER" >/dev/null && [ "$OWNER" != root ] || { echo "run with sudo from your own account"; exit 1; }
SRC="$(cd "$(dirname "$0")" && pwd)/build"
[ -x "$SRC/lockind" ] || { echo "run ./build.sh first"; exit 1; }
S="/Library/Application Support/LockIn"
D=/Library/PrivilegedHelperTools/app.lockin.daemon
P=/Library/LaunchDaemons/app.lockin.daemon.plist
if [ -f "$S/state.json" ] && [ "$(plutil -extract applied raw "$S/state.json")" = true ]; then
  echo "A session is running. Install again when it ends."; exit 1
fi
mkdir -p /Library/PrivilegedHelperTools "$S/inbox"
chown root:wheel "$S"; chmod 755 "$S"
chown "$OWNER" "$S/inbox"; chmod 700 "$S/inbox"
launchctl bootout system/app.lockin.daemon 2>/dev/null && sleep 1 || true
install -o root -g wheel -m 755 "$SRC/lockind" "$D"
install -o root -g wheel -m 644 "$SRC/../Data/extra.txt" "$S/extra.txt"
cat > "$P" <<X
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>app.lockin.daemon</string>
<key>ProgramArguments</key><array><string>$D</string></array>
<key>RunAtLoad</key><true/><key>KeepAlive</key><true/>
<key>StandardErrorPath</key><string>/var/log/lockin.log</string>
</dict></plist>
X
chown root:wheel "$P"; chmod 644 "$P"
rm -rf /Applications/LockIn.app
cp -R "$SRC/LockIn.app" /Applications/
launchctl bootstrap system "$P"
echo installed
