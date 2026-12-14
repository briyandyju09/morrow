#!/bin/bash
# Boot an iPhone SE (3rd gen): the same 4.7" 375×667 screen as an iPhone 7. Shoot each screen in demo mode, to
# compare with the design PNGs in design/.
set -euo pipefail
APP="$1"; OUT="$2"
mkdir -p "$OUT"
DEV=$(xcrun simctl list devices available -j | python3 -c '
import json,sys
d=json.load(sys.stdin)["devices"]
c=[x["udid"] for r,l in d.items() if "iOS" in r for x in l if x["name"].startswith("iPhone SE (3rd")]
print(c[-1])')
xcrun simctl boot "$DEV" || true
xcrun simctl bootstatus "$DEV" -b
xcrun simctl status_bar "$DEV" override --time "9:41" --batteryState charged --batteryLevel 100 || true
xcrun simctl install "$DEV" "$APP"
shoot() { # name, args...
  local name="$1"; shift
  xcrun simctl terminate "$DEV" app.morrow.ios 2>/dev/null || true
  xcrun simctl launch "$DEV" app.morrow.ios "$@" >/dev/null
  sleep 4
  xcrun simctl io "$DEV" screenshot --type=png "$OUT/$name.png" >/dev/null
}
shoot 1-today -demo -tab today
shoot 2-shows -demo -tab shows
shoot 3-now-playing -demo -tab today -player
shoot 4-library -demo -tab library
shoot 5-you -demo -tab you
shoot 6-making -demo -tab today -making
shoot 7-now-playing-landscape -demo -player -landscape
sips -r 270 "$OUT/7-now-playing-landscape.png" >/dev/null   # drawn sideways in a portrait simulator
ls -la "$OUT"
