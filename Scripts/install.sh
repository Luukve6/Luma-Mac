#!/bin/bash
#
# Installs build/MacShift.app into /Applications.
#  1. quits conflicting WinDock / Click2Minimize / older MacShift processes
#  2. moves WinDock / Click2Minimize to ~/MacShift-backup/<timestamp>/
#  3. copies the new build to /Applications and launches it
#
set -euo pipefail
cd "$(dirname "$0")/.."

SRC="build/MacShift.app"
[ -d "$SRC" ] || { echo "Build first: ./build.sh"; exit 1; }

BACKUP="$HOME/MacShift-backup/$(date +%Y%m%d-%H%M%S)"

for name in WinDock Click2Minimize MacShift; do
    if pgrep -x "$name" >/dev/null; then
        echo "Quitting $name…"
        osascript -e "quit app \"$name\"" 2>/dev/null || true
        sleep 1
        pkill -x "$name" 2>/dev/null || true
    fi
done

# Third-party apps are kept as a backup; an older MacShift is simply replaced.
for app in "/Applications/WinDock.app" "/Applications/Click2Minimize.app"; do
    if [ -d "$app" ]; then
        mkdir -p "$BACKUP"
        echo "Backing up $app → $BACKUP/"
        mv "$app" "$BACKUP/"
    fi
done

rm -rf "/Applications/MacShift.app"
ditto "$SRC" "/Applications/MacShift.app"
echo "Installed /Applications/MacShift.app"
open "/Applications/MacShift.app"
