#!/bin/bash
# Removes the helper (asks for your password) and the app. History is kept unless you pass --history.
set -euo pipefail
cd "$(dirname "$0")"
source ./installed-app.sh
check_app
sudo /bin/bash ./uninstall-helper.sh
stop_app
rm -rf "$DEST"
if [[ "${1:-}" == "--history" ]]; then rm -rf "$HOME/Library/Application Support/BigBrother"; fi
echo "Removed. If you turned on Start at Login, also check System Settings > General > Login Items."
