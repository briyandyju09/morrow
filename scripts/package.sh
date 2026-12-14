#!/bin/bash
# Fake-sign the unsigned Morrow.app with its entitlements (Keychain access for your keys) and zip it as
# Morrow.tipa for TrollStore.
set -euo pipefail
APP="$1"
ENT=$(mktemp -d)
cat > "$ENT/app.plist" <<'PL'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>application-identifier</key><string>app.morrow.ios</string>
  <key>keychain-access-groups</key><array><string>app.morrow.ios</string></array>
</dict></plist>
PL
ldid -S"$ENT/app.plist" "$APP/Morrow"
rm -rf Payload Morrow.tipa
mkdir Payload
cp -R "$APP" Payload/
zip -qry Morrow.tipa Payload
rm -rf Payload
ls -la Morrow.tipa
