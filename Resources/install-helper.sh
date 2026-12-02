#!/bin/sh
# Installs macTweak's privileged fan helper as a launchd daemon. Runs as root.
#
#   install-helper.sh <helper-binary> <launchd-plist>
set -eu

LABEL="com.kevinshroff.macTweak.Helper"
SRC_BIN="$1"
SRC_PLIST="$2"
ROOT="${MACTWEAK_DESTROOT:-}"
DST_BIN="$ROOT/Library/PrivilegedHelperTools/$LABEL"
DST_PLIST="$ROOT/Library/LaunchDaemons/$LABEL.plist"

[ -f "$SRC_BIN" ] || { echo "missing helper binary: $SRC_BIN" >&2; exit 1; }
[ -f "$SRC_PLIST" ] || { echo "missing launchd plist: $SRC_PLIST" >&2; exit 1; }

if [ -z "$ROOT" ]; then
    /bin/launchctl bootout "system/$LABEL" 2>/dev/null || true
fi

/bin/mkdir -p "$ROOT/Library/PrivilegedHelperTools" "$ROOT/Library/LaunchDaemons"

/bin/rm -f "$DST_BIN.new"
/bin/cp "$SRC_BIN" "$DST_BIN.new"
/bin/chmod 755 "$DST_BIN.new"
/bin/mv -f "$DST_BIN.new" "$DST_BIN"

/bin/cp "$SRC_PLIST" "$DST_PLIST"
/bin/chmod 644 "$DST_PLIST"

if [ -z "$ROOT" ]; then
    /usr/sbin/chown root:wheel "$DST_BIN" "$DST_PLIST"
    attempt=1
    until /bin/launchctl bootstrap system "$DST_PLIST" 2>/dev/null; do
        if [ "$attempt" -ge 10 ]; then
            echo "launchctl bootstrap failed" >&2
            exit 1
        fi
        attempt=$((attempt + 1))
        /bin/sleep 0.5
    done
fi

echo "installed $LABEL"
