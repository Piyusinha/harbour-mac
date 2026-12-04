#!/bin/sh
# Prints JSON for Harbor's script widget templates.
# Env: HARBOR_SIZE (S/M/L), HARBOR_TONE, HARBOR_CONFIG_JSON.
boot=$(sysctl -n kern.boottime | sed -E 's/.*sec = ([0-9]+).*/\1/')
now=$(date +%s)
secs=$((now - boot))
days=$((secs / 86400)); hours=$(((secs % 86400) / 3600)); mins=$(((secs % 3600) / 60))
if [ "$days" -gt 0 ]; then up="${days}d ${hours}h"; else up="${hours}h ${mins}m"; fi
set -- $(sysctl -n vm.loadavg | tr -d '{}')
cores=$(sysctl -n hw.ncpu)
# Load relative to cores, as 0...1 for the ring.
progress=$(awk -v l="$1" -v c="$cores" 'BEGIN { p = l / c; if (p > 1) p = 1; printf "%.2f", p }')
# A status pill above Activity Monitor's dock icon while the Mac is busy (load above
# the core count); an entry with no text clears it again.
busy=$(awk -v p="$progress" 'BEGIN { print (p >= 1) ? 1 : 0 }')
if [ "$busy" = 1 ]; then
  status='{ "app": "com.apple.ActivityMonitor", "text": "Load '"$1"'", "tone": "warning", "symbol": "flame" }'
else
  status='{ "app": "com.apple.ActivityMonitor", "text": "" }'
fi
cat <<JSON
{
  "title": "Uptime",
  "value": "$up",
  "subtitle": "since $(date -r "$boot" '+%b %d, %H:%M')",
  "symbol": "clock.arrow.circlepath",
  "color": "#30D158",
  "progress": $progress,
  "status": $status,
  "items": [
    { "title": "Load (1 min)", "value": "$1", "progress": $progress, "symbol": "cpu" },
    { "title": "Load (5 min)", "value": "$2", "symbol": "chart.line.uptrend.xyaxis" },
    { "title": "Cores", "value": "$cores", "symbol": "square.grid.3x3" }
  ]
}
JSON
