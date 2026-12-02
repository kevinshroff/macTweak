#!/bin/sh
# Removes macTweak's privileged fan helper. Runs as root.
# Unloading sends the helper SIGTERM, which hands the fans back to macOS first.
set -u

LABEL="com.kevinshroff.macTweak.Helper"

/bin/launchctl bootout "system/$LABEL" 2>/dev/null || true
/bin/rm -f "/Library/LaunchDaemons/$LABEL.plist" "/Library/PrivilegedHelperTools/$LABEL"

echo "removed $LABEL"
