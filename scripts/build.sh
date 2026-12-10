#!/bin/bash
#
# Build AirMov and assemble a double-clickable .app bundle.
#
#   ./scripts/build.sh            # release build + ad-hoc signature
#   AIRMOV_SIGN_IDENTITY="Apple Development: You (TEAMID)" ./scripts/build.sh
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CONFIGURATION="${1:-release}"
APP="$ROOT/build/AirMov.app"
SCRATCH="$ROOT/.build"

export TMPDIR="${TMPDIR_OVERRIDE:-$SCRATCH/tmp}"
export CLANG_MODULE_CACHE_PATH="${CLANG_MODULE_CACHE_PATH:-$SCRATCH/modulecache}"
export SWIFT_MODULE_CACHE_PATH="${SWIFT_MODULE_CACHE_PATH:-$SCRATCH/modulecache}"
mkdir -p "$TMPDIR" "$CLANG_MODULE_CACHE_PATH"

echo "==> Building ($CONFIGURATION)"
swift build \
    --configuration "$CONFIGURATION" \
    --scratch-path "$SCRATCH" \
    --cache-path "$SCRATCH/spm-cache" \
    --disable-sandbox

BINARY="$SCRATCH/$CONFIGURATION/AirMov"
if [[ ! -x "$BINARY" ]]; then
    echo "Build output not found at $BINARY" >&2
    exit 1
fi

if [[ ! -f "$ROOT/Resources/AppIcon.icns" ]]; then
    echo "==> Generating icon"
    PYTHON="${AIRMOV_PYTHON:-python3}"
    "$PYTHON" "$ROOT/scripts/make-icon.py"
fi

echo "==> Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BINARY" "$APP/Contents/MacOS/AirMov"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
cp "$ROOT/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
printf 'APPL????' > "$APP/Contents/PkgInfo"
chmod +x "$APP/Contents/MacOS/AirMov"

# AirPlay receiver (UxPlay), if it has been built by scripts/install-uxplay.sh.
RECEIVER_BIN="$ROOT/build/uxplay/install/bin/uxplay"
RECEIVER_PLUGINS="$ROOT/build/gst-plugins"
if [[ -x "$RECEIVER_BIN" && -d "$RECEIVER_PLUGINS" ]]; then
    echo "==> Bundling the UxPlay AirPlay receiver"
    mkdir -p "$APP/Contents/Resources/Receiver"
    cp "$RECEIVER_BIN" "$APP/Contents/Resources/Receiver/uxplay"
    chmod +x "$APP/Contents/Resources/Receiver/uxplay"
    rm -rf "$APP/Contents/Resources/Receiver/gst-plugins"
    ditto "$RECEIVER_PLUGINS" "$APP/Contents/Resources/Receiver/gst-plugins"
else
    echo "==> UxPlay receiver not built (AirPlay receiver will show as not installed)"
fi

# Prefer a real signing identity so the Screen Recording permission survives
# rebuilds; fall back to an ad-hoc signature for local use.
IDENTITY="${AIRMOV_SIGN_IDENTITY:-}"
if [[ -z "$IDENTITY" ]]; then
    IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | awk -F '"' '/Apple Development|Developer ID Application/ {print $2; exit}')"
fi

if [[ -n "$IDENTITY" ]]; then
    echo "==> Signing with: $IDENTITY"
    codesign --force --options runtime --sign "$IDENTITY" --timestamp=none "$APP"
else
    echo "==> Signing ad-hoc (permission must be re-granted after each rebuild)"
    codesign --force --sign - "$APP"
fi

echo "==> Verifying"
codesign --verify --verbose=1 "$APP" 2>&1 | sed 's/^/    /'
/usr/bin/plutil -lint "$APP/Contents/Info.plist" >/dev/null

echo
echo "Done: $APP"
echo "Launch with:  open \"$APP\""
