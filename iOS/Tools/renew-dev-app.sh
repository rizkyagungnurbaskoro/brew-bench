#!/bin/sh
# Renew (or first-install) the Brew Bench Dev app on a USB-connected iPhone.
#   iOS/Tools/renew-dev-app.sh [--check]
# A free Personal Team profile lasts 7 days. Renewing rebuilds the Release app with the SAME
# bundle id (com.kiigung.brewbench.dev) and the same team and installs it OVER the existing app,
# which keeps its data and Keychain items. This script never uninstalls anything and refuses to
# build any other bundle id. Needs: phone unlocked, cable connected, Developer Mode on.
#   DEVICE=<udid-or-name>   choose a phone when more than one is connected
#   DEVELOPMENT_TEAM=<id>   required: your Apple team id (Xcode > Settings > Accounts)
set -eu
BUNDLE=com.kiigung.brewbench.dev
TEAM=${DEVELOPMENT_TEAM:?set DEVELOPMENT_TEAM to your Apple team id}
HERE=$(cd "$(dirname "$0")" && pwd)
IOS=$(dirname "$HERE")
DD=${BB_DEV_BUILD_DIR:-$HOME/Library/Caches/brewbench-dev-build}
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

xcrun devicectl list devices --json-output "$TMP/d.json" >/dev/null 2>&1 || true
DEVLINE=$(python3 - "$TMP/d.json" "${DEVICE:-}" <<'PY'
import json, sys
try: d = json.load(open(sys.argv[1]))["result"]["devices"]
except Exception: sys.exit(0)
want = sys.argv[2]
ok = [x for x in d if x["hardwareProperties"].get("platform") == "iOS" and x["connectionProperties"].get("tunnelState") == "connected"]
if want: ok = [x for x in ok if want in (x["hardwareProperties"].get("udid"), x["deviceProperties"].get("name"), x["identifier"])]
if len(ok) == 1: print(ok[0]["identifier"], ok[0]["hardwareProperties"]["udid"])
PY
)
[ -n "$DEVLINE" ] || { echo "No single connected iPhone found. Plug it in, unlock it, tap Trust, or set DEVICE=<name>." >&2; exit 1; }

DEV=${DEVLINE% *}; UDID=${DEVLINE#* }
installed() { xcrun devicectl device info apps --device "$DEV" 2>/dev/null | grep "$BUNDLE" || true; }
expiry() { # of the app bundle given as $1
  security cms -D -i "$1/embedded.mobileprovision" 2>/dev/null | plutil -extract ExpirationDate raw - 2>/dev/null || echo unknown
}
LAST=$(ls -dt "$DD"/Build/Products/Release-iphoneos/BrewBench.app 2>/dev/null | head -1 || true)
echo "Device: $DEV"
INST=$(installed)
if [ -n "$INST" ]; then echo "Brew Bench Dev is installed: $INST"; else echo "Brew Bench Dev is NOT installed on this phone (this will be a first install)."; fi
[ -n "$LAST" ] && echo "Profile of the last build here expires: $(expiry "$LAST") (UTC)"
[ "${1:-}" = "--check" ] && exit 0

cd "$IOS"
[ -d BrewBench.xcodeproj ] || xcodegen generate
echo "Building Release for $BUNDLE ..."
xcodebuild -project BrewBench.xcodeproj -scheme BrewBench -configuration Release \
  -destination "platform=iOS,id=$UDID" \
  -derivedDataPath "$DD" \
  PRODUCT_BUNDLE_IDENTIFIER="$BUNDLE" BB_DISPLAY_NAME="Brew Bench Dev" DEVELOPMENT_TEAM="$TEAM" CODE_SIGN_STYLE=Automatic \
  -allowProvisioningUpdates build > "$TMP/build.log" 2>&1 || { tail -25 "$TMP/build.log" >&2; echo "build failed" >&2; exit 1; }
APP="$DD/Build/Products/Release-iphoneos/BrewBench.app"
GOT=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Info.plist")
[ "$GOT" = "$BUNDLE" ] || { echo "REFUSING: built bundle id is $GOT, not $BUNDLE" >&2; exit 1; }
codesign -d --entitlements - "$APP" 2>&1 | grep -aq "$TEAM.$BUNDLE" || { echo "REFUSING: application-identifier is not $TEAM.$BUNDLE" >&2; exit 1; }
echo "Installing over the existing app (data is kept) ..."
xcrun devicectl device install app --device "$DEV" "$APP" 2>&1 | grep -E "App installed|bundleID|error" || true
[ -n "$(installed)" ] || { echo "install did not show $BUNDLE on the phone" >&2; exit 1; }
echo "Done. New profile expires: $(expiry "$APP") (UTC). Next renewal due before then."
