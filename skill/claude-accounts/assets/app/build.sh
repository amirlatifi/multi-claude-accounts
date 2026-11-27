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
swiftc -O -target "$TARGET" -parse-as-library Sources/Core/Core.swift Sources/App/*.swift \
  -o "$APP/Contents/MacOS/ClaudeAccounts"

cp Support/Info.plist "$APP/Contents/Info.plist"

# Its own icon: the Claude logo in graphite. Skipped if Claude isn't installed.
"$APP/Contents/MacOS/ClaudeAccounts" --make-icon "#3A3A44" "$APP/Contents/Resources/AppIcon.icns" \
  || echo "note: built without an icon (Claude not found at /Applications/Claude.app)"

codesign --force -s - "$APP"
echo "built: $APP"

if [ "${1:-}" = "install" ]; then
  DEST="/Applications/Claude Accounts.app"
  # Close a running Claude Accounts first (by its own identifier: this never touches Claude itself).
  osascript -e 'tell application id "local.claudeaccounts.controller" to quit' >/dev/null 2>&1 || true
  sleep 1
  rm -rf "$DEST"
  cp -R "$APP" "$DEST"
  echo "installed: $DEST"
fi
