#!/bin/bash
# Builds "Claude Accounts.app" into ./build. Needs only the Xcode Command Line Tools.
#   ./build.sh            build
#   ./build.sh install    build, then copy the app into /Applications
set -euo pipefail
cd "$(dirname "$0")"

OUT="build"
APP="$OUT/Claude Accounts.app"
TARGET="$(uname -m)-apple-macos13.0"   # arm64 on Apple silicon, x86_64 on Intel

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "error: the Xcode Command Line Tools are missing. Run: xcode-select --install" >&2
  exit 1
fi

rm -rf "$OUT"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

# The launcher that goes inside every account app.
swiftc -O -target "$TARGET" Sources/Core/Core.swift Sources/Launcher/main.swift \
  -o "$APP/Contents/Resources/launcher"

# The controller app.
swiftc -O -target "$TARGET" -parse-as-library Sources/Core/*.swift Sources/App/*.swift \
  -o "$APP/Contents/MacOS/ClaudeAccounts"

cp Support/Info.plist "$APP/Contents/Info.plist"

# Its own icon: the Claude logo in graphite. Skipped if Claude isn't installed.
"$APP/Contents/MacOS/ClaudeAccounts" --make-icon "#3A3A44" "$APP/Contents/Resources/AppIcon.icns" \
  || echo "note: built without an icon (Claude not found at /Applications/Claude.app)"

# The background helper that can act as default browser and send each account's links to its own browser.
LINKS="$APP/Contents/Helpers/Claude Accounts Links.app"
mkdir -p "$LINKS/Contents/MacOS" "$LINKS/Contents/Resources"
swiftc -O -target "$TARGET" Sources/Core/*.swift Sources/Links/main.swift \
  -o "$LINKS/Contents/MacOS/ClaudeAccountsLinks"
cp Support/Links-Info.plist "$LINKS/Contents/Info.plist"
cp "$APP/Contents/Resources/AppIcon.icns" "$LINKS/Contents/Resources/AppIcon.icns" 2>/dev/null || true

codesign --force -s - "$LINKS"
codesign --force -s - "$APP"
echo "built: $APP"

if [ "${1:-}" = "install" ]; then
  DEST="/Applications/Claude Accounts.app"
  # Close a running Claude Accounts first (by its own identifier: this never touches Claude itself).
  osascript -e 'tell application id "local.claudeaccounts.controller" to quit' >/dev/null 2>&1 || true
  sleep 1
  rm -rf "$DEST"
  # A running link helper is the old version: stop it so the next link starts the new one.
  osascript -e 'tell application id "local.claudeaccounts.links" to quit' >/dev/null 2>&1 || true
  cp -R "$APP" "$DEST"
  /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
    -f "$DEST/Contents/Helpers/Claude Accounts Links.app" >/dev/null 2>&1 || true
  echo "installed: $DEST"
fi
