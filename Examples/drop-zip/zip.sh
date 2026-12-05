#!/bin/sh
# Drop to Zip: a script extension built on Harbor's tap and drop hooks (manifest "actions").
#   zip.sh                 draw the widget (JSON)
#   zip.sh --drop FILE...  files dropped on the tile: zip them into ~/Downloads
#   zip.sh --tap           the tile was tapped: show the last zip in Finder
# Dropped paths arrive as separate arguments, never through a shell, so names with spaces,
# quotes or `$(...)` are safe as long as they stay quoted ("$@", "$1").
DIR="${HARBOR_SUPPORT_DIR:-${TMPDIR:-/tmp}/drop-zip}"
mkdir -p "$DIR"
LAST="$DIR/last"

case "$1" in
  --drop)
    shift
    out="$HOME/Downloads/Archive $(date '+%Y-%m-%d at %H.%M.%S').zip"
    if [ $# -eq 1 ]; then
      /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$1" "$out" || exit 1
    else
      tmp=$(mktemp -d) || exit 1
      for f in "$@"; do cp -R "$f" "$tmp/"; done
      /usr/bin/ditto -c -k --sequesterRsrc "$tmp" "$out"; status=$?
      rm -rf "$tmp"
      [ $status -eq 0 ] || exit 1
    fi
    printf '%s\n' "$out" > "$LAST"
    echo "zipped $# item(s) into $out" >&2   # shows in the developer log panel
    exit 0 ;;
  --tap)
    last=$(cat "$LAST" 2>/dev/null)
    [ -n "$last" ] && [ -e "$last" ] && /usr/bin/open -R "$last"
    exit 0 ;;
esac

last=$(cat "$LAST" 2>/dev/null)
if [ -n "$last" ] && [ -e "$last" ]; then
  name=$(basename "$last" | sed 's/\\/\\\\/g; s/"/\\"/g')
  printf '{ "title": "Zipped", "value": "Zip", "subtitle": "%s", "symbol": "doc.zipper", "color": "#30D158" }\n' "$name"
else
  echo '{ "title": "Drop files", "value": "Zip", "subtitle": "Drop files to zip", "symbol": "doc.zipper" }'
fi
