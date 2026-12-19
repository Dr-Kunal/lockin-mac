#!/bin/bash
# Usage: sudo ./uninstall.sh   (only when no session is running)
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "run with sudo"; exit 1; }
S="/Library/Application Support/LockIn"
if [ -f "$S/state.json" ] && [ "$(plutil -extract applied raw "$S/state.json")" = true ]; then
  echo "A session is running. Try again when it ends."; exit 1
fi
launchctl bootout system/app.lockin.daemon 2>/dev/null || true
rm -f /Library/LaunchDaemons/app.lockin.daemon.plist /Library/PrivilegedHelperTools/app.lockin.daemon /var/log/lockin.log
rm -rf "$S" /Applications/LockIn.app
echo uninstalled
