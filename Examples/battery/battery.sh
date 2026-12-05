#!/bin/sh
# SwiftBar-style output: header line(s), "---", then body lines.
# Each line may end with "| key=value ..." (sfimage, color, progress, value, href,
# bash= + param1… to run a program when the line is tapped).
info=$(pmset -g batt)
pct=$(printf '%s' "$info" | grep -Eo '[0-9]+%' | head -1 | tr -d '%')
if [ -z "$pct" ]; then
  echo "No battery | sfimage=powerplug"
  exit 0
fi
state=$(printf '%s' "$info" | grep -Eo 'charging|discharging|charged|finishing charge' | head -1)
remaining=$(printf '%s' "$info" | grep -Eo '[0-9]+:[0-9]+ remaining' | head -1)
cfg=${HARBOR_CONFIG_JSON:-"{}"}
low=$(printf '%s' "$cfg" | sed -nE 's/.*"lowThreshold":([0-9.]+).*/\1/p')
low=${low:-20}
color="#30D158"; symbol="battery.75"
if [ "$pct" -le "${low%.*}" ]; then color="#FF453A"; symbol="battery.25"; fi
[ "$state" = "charging" ] && symbol="battery.100.bolt"
echo "$pct% | sfimage=$symbol color=$color progress=$(awk -v p="$pct" 'BEGIN{printf "%.2f", p/100}')"
echo "${state:-on battery}"
echo "---"
[ -n "$remaining" ] && echo "Remaining | value=\"${remaining% remaining}\" sfimage=hourglass"
# SwiftBar-style action: tapping the line runs /usr/bin/open with param1 (no shell involved).
# (href only opens http(s)/mailto links, so a System Settings link goes through open.)
echo "Open Battery Settings | sfimage=gear bash=/usr/bin/open param1=x-apple.systempreferences:com.apple.Battery-Settings.extension"
