#!/bin/bash
# Run as root: removes the helper. macOS restarts the camera services by itself once the helper is gone.
set -euo pipefail
LABEL=com.pislop.bigbrother.helper
stop_helper() {
  /bin/launchctl bootout "system/$LABEL" 2>/dev/null || true
  for _ in {1..10}; do
    /bin/launchctl print "system/$LABEL" >/dev/null 2>&1 || return 0
    /bin/sleep 0.5
  done
  /bin/launchctl print "system/$LABEL" >/dev/null 2>&1 || return 0
  echo "The camera helper is still loaded. Its files were left in place." >&2
  return 1
}
stop_helper
/bin/rm -f "/Library/LaunchDaemons/$LABEL.plist" "/Library/PrivilegedHelperTools/$LABEL" "/var/run/$LABEL.sock"
/bin/rm -f "/Library/Application Support/com.pislop.bigbrother/blocked"
/bin/rmdir "/Library/Application Support/com.pislop.bigbrother" 2>/dev/null || true
