#!/usr/bin/env sh
# One-time setup: approve an app-link domain for an app on a Google TV device,
# so Home Assistant's Android TV Remote integration can open it with
# remote.turn_on + activity: <link>. macOS/Linux equivalent of
# Approve-GoogleTvAppLink.ps1.
#
# Usage:
#   approve-google-tv-app-link.sh DEVICE [PACKAGE] [DOMAIN] [LINK]
#   approve-google-tv-app-link.sh DEVICE PACKAGE --list
#
#   DEVICE   IP:port from "IP address and port" on the Wireless debugging screen
#   PACKAGE  default dk.tv2.tv2playtv
#   DOMAIN   default tv2play.dk
#   LINK     default http://tv2play.dk/start
#
# Pair first if this computer has not been paired with the TV:
#   adb pair <IP:port from the pairing dialog>     (asks for the 6-digit code)
set -eu

DEVICE=${1:?usage: $0 DEVICE [PACKAGE] [DOMAIN|--list] [LINK]}
PACKAGE=${2:-dk.tv2.tv2playtv}
DOMAIN=${3:-tv2play.dk}
LINK=${4:-http://tv2play.dk/start}
ADB=${ADB:-adb}

tv() { "$ADB" -s "$DEVICE" shell "$1"; }

"$ADB" connect "$DEVICE"
if [ "$("$ADB" -s "$DEVICE" get-state 2>/dev/null)" != "device" ]; then
  echo "The TV is not connected. Check Wireless debugging, Wi-Fi, and any prompt on the TV." >&2
  exit 1
fi

if ! tv "pm list packages $PACKAGE" | grep -qx "package:$PACKAGE"; then
  echo "Package $PACKAGE is not installed." >&2
  exit 1
fi

if [ "$DOMAIN" = "--list" ]; then
  tv "dumpsys package $PACKAGE | sed -n '/Activity Resolver Table/,/Receiver Resolver Table/p'"
  echo "Look for Action VIEW + Scheme http/https + Authority (domain) + Path." >&2
  exit 0
fi

echo "Before:"; tv "pm get-app-links --user 0 $PACKAGE"
tv "pm set-app-links-user-selection --user 0 --package $PACKAGE true $DOMAIN"
AFTER=$(tv "pm get-app-links --user 0 $PACKAGE")
echo "After:"; printf '%s\n' "$AFTER"

# Is the domain listed under "Enabled:" in the selection state?
APPROVED=$(printf '%s\n' "$AFTER" | tr -d '\r' | awk -v d="$DOMAIN" '
  { gsub(/^[ \t]+|[ \t]+$/, "") }
  /:$/ { section = $0; next }
  section == "Enabled:" && $0 == d { found = 1 }
  END { print found ? "yes" : "no" }')

INTENT="-a android.intent.action.VIEW -c android.intent.category.BROWSABLE -d '$LINK'"
RESOLVED=$(tv "cmd package resolve-activity --brief $INTENT" | tr -d '\r')
HANDLERS=$(tv "cmd package query-activities --brief $INTENT" | tr -d '\r')
DONE="Test it in Home Assistant with remote.turn_on (activity: $LINK), then turn off USB and Wireless debugging on the TV."

if printf '%s\n' "$RESOLVED" | grep -q "^[[:space:]]*$PACKAGE/"; then
  echo "OK: $LINK now opens $PACKAGE."
  echo "$DONE"
elif [ "$APPROVED" = yes ] && printf '%s\n' "$HANDLERS" | grep -q "^[[:space:]]*$PACKAGE/"; then
  # A web browser installed on the TV also handles http/https links. The
  # command-line check then shows Android's chooser, but a link sent from
  # Home Assistant opens the approved app directly.
  echo "OK: $DOMAIN is approved for $PACKAGE, and $LINK matches the app."
  echo "A web browser on this TV also handles web links, so this check cannot confirm which app opens; the approved app should."
  echo "$DONE"
else
  [ "$APPROVED" = yes ] || echo "$DOMAIN is not approved for $PACKAGE." >&2
  echo "Check DOMAIN and LINK against the app's filter (--list). Apps that can open the link:" >&2
  printf '%s\n' "$HANDLERS" >&2
  exit 1
fi
