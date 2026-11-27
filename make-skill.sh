#!/bin/bash
# Refreshes the shareable skill from this project's source, so the two never drift.
#   ./make-skill.sh   copies Sources, Support and build.sh into skill/claude-accounts/assets/app
# Package the result with the skill-creator's packager (it writes claude-accounts.skill).
set -euo pipefail
cd "$(dirname "$0")"

DEST="skill/claude-accounts/assets/app"
rm -rf "$DEST"
mkdir -p "$DEST"
cp -R Sources Support build.sh "$DEST/"
find "$DEST" -name ".DS_Store" -delete
chmod +x "$DEST/build.sh"
echo "skill source refreshed: $DEST"
