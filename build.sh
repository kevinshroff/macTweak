#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_NAME="macTweak"
HELPER_NAME="macTweakHelper"
HELPER_LABEL="com.kevinshroff.macTweak.Helper"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

echo "==> Building $APP_NAME and $HELPER_NAME (release)..."
cd "$ROOT_DIR"
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
APP_BIN="$BIN_DIR/$APP_NAME"
HELPER_BIN="$BIN_DIR/$HELPER_NAME"

if [[ ! -f "$APP_BIN" ]]; then
    echo "Error: compiled binary not found at $APP_BIN" >&2
    exit 1
fi
if [[ ! -f "$HELPER_BIN" ]]; then
    echo "Error: compiled helper binary not found at $HELPER_BIN" >&2
    exit 1
fi

echo "==> Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p \
    "$APP_BUNDLE/Contents/MacOS" \
    "$APP_BUNDLE/Contents/Resources" \
    "$APP_BUNDLE/Contents/Library/LaunchServices"

cp "$APP_BIN" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$HELPER_BIN" "$APP_BUNDLE/Contents/Library/LaunchServices/$HELPER_LABEL"
cp "$ROOT_DIR/Resources/Info.plist" "$APP_BUNDLE/Contents/Info.plist"
cp "$ROOT_DIR/Resources/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp "$ROOT_DIR/Resources/$HELPER_LABEL.plist" "$APP_BUNDLE/Contents/Resources/$HELPER_LABEL.plist"
cp "$ROOT_DIR/Resources/install-helper.sh" "$APP_BUNDLE/Contents/Resources/install-helper.sh"
cp "$ROOT_DIR/Resources/uninstall-helper.sh" "$APP_BUNDLE/Contents/Resources/uninstall-helper.sh"
chmod 755 "$APP_BUNDLE/Contents/Resources/install-helper.sh" "$APP_BUNDLE/Contents/Resources/uninstall-helper.sh"

# Use CODESIGN_IDENTITY env var if provided; otherwise auto-detect an Apple Development
# identity from the local keychain (helps macOS preserve Accessibility permission and
# allows the privileged fan helper to verify the app's team ID), falling back to ad-hoc (-).
if [[ -n "${CODESIGN_IDENTITY:-}" ]]; then
    SIGN_IDENTITY="$CODESIGN_IDENTITY"
else
    DETECTED_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development:/ {print $2; exit}')"
    if [[ -n "$DETECTED_IDENTITY" ]]; then
        SIGN_IDENTITY="$DETECTED_IDENTITY"
    else
        SIGN_IDENTITY="-"
    fi
fi

echo "==> Signing helper and app bundle with: $SIGN_IDENTITY"
codesign --force --sign "$SIGN_IDENTITY" --identifier "$HELPER_LABEL" "$APP_BUNDLE/Contents/Library/LaunchServices/$HELPER_LABEL"
codesign --force --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
codesign --verify --deep --verbose=2 "$APP_BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
    echo "==> Installing to /Applications/$APP_NAME.app..."
    rm -rf "/Applications/$APP_NAME.app"
    cp -R "$APP_BUNDLE" "/Applications/$APP_NAME.app"
    echo "==> Installed: /Applications/$APP_NAME.app"
else
    echo "==> Built: $APP_BUNDLE"
    echo "    Run with: open \"$APP_BUNDLE\""
    echo "    Or install to /Applications: ./build.sh --install"
fi
