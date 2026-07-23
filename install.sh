#!/usr/bin/env bash
# Installs the Claude Code status line:
#   1. copies statusline.sh to ~/.claude/statusline.sh
#   2. backs up ~/.claude/settings.json, then points its statusLine key at the script
#
# Remote:  curl -fsSL https://raw.githubusercontent.com/minhbi245/claude-code-statusline/main/install.sh | bash
# Local:   ./install.sh   (from a clone; uses the local statusline.sh)
set -euo pipefail

RAW_BASE="${STATUSLINE_RAW_BASE:-https://raw.githubusercontent.com/minhbi245/claude-code-statusline/main}"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
TARGET="$CLAUDE_DIR/statusline.sh"
SETTINGS="$CLAUDE_DIR/settings.json"

if ! command -v jq >/dev/null 2>&1; then
  echo "error: jq is required (preinstalled on macOS 15+; otherwise: brew install jq / apt-get install jq)" >&2
  exit 1
fi

mkdir -p "$CLAUDE_DIR"

# When run from a clone, use the local copy; when piped from curl, download.
src_dir=""
if [ -n "${BASH_SOURCE[0]:-}" ] && [ -f "${BASH_SOURCE[0]}" ]; then
  src_dir=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
fi

if [ -n "$src_dir" ] && [ -f "$src_dir/statusline.sh" ]; then
  cp "$src_dir/statusline.sh" "$TARGET"
  echo "Installed statusline.sh from local checkout -> $TARGET"
else
  curl -fsSL "$RAW_BASE/statusline.sh" -o "$TARGET"
  echo "Downloaded statusline.sh -> $TARGET"
fi
chmod +x "$TARGET"

if [ -f "$SETTINGS" ]; then
  backup="$SETTINGS.backup-$(date +%Y%m%d-%H%M%S)"
  cp "$SETTINGS" "$backup"
  echo "Backed up settings -> $backup"
  tmp=$(mktemp)
  jq --arg cmd "$TARGET" '.statusLine = {type: "command", command: $cmd, padding: 0}' "$SETTINGS" >"$tmp"
  mv "$tmp" "$SETTINGS"
else
  jq -n --arg cmd "$TARGET" '{statusLine: {type: "command", command: $cmd, padding: 0}}' >"$SETTINGS"
fi

echo "Done. The status line appears on the next Claude Code message (restart the session if it doesn't)."
echo "Uninstall: restore the settings backup (or delete the statusLine key in $SETTINGS), then rm $TARGET"
