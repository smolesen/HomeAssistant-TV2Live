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
echo "After:";  tv "pm get-app-links --user 0 $PACKAGE"

if tv "cmd package resolve-activity -a android.intent.action.VIEW -c android.intent.category.BROWSABLE -d '$LINK'" \
   | grep -q "packageName=$PACKAGE"; then
  echo "OK: $LINK now opens $PACKAGE. Turn off USB and Wireless debugging on the TV."
else
  echo "$LINK does not resolve to $PACKAGE - check DOMAIN and LINK against the app's filter (--list)." >&2
  exit 1
fi
