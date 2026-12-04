#!/bin/sh
# Forwards a Claude Code hook's JSON input (stdin) to Harbor's Claude Code
# Status plug-in. Never blocks or fails Claude: exits 0 even if Harbor isn't running.
#
# Install: copy to ~/.claude/harbor-hook.sh, chmod +x, then add the hooks from
# settings.snippet.json to ~/.claude/settings.json. (Harbor › Settings ›
# Extensions › Claude Code Status can save this script and copy the JSON for you.)
SOCK="${HARBOR_SOCKET:-$HOME/Library/Application Support/Harbor/claude.sock}"
[ -S "$SOCK" ] || exit 0
PAYLOAD="$(cat)"
if command -v nc >/dev/null 2>&1; then
  printf '%s\n' "$PAYLOAD" | nc -U -w 1 "$SOCK" >/dev/null 2>&1
else
  printf '%s\n' "$PAYLOAD" | /usr/bin/python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.settimeout(1); s.connect(sys.argv[1]); s.sendall(sys.stdin.buffer.read())' "$SOCK" >/dev/null 2>&1
fi
exit 0
