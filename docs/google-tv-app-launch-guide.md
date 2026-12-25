# Opening an app on Google TV from Home Assistant (example: TV 2 Play live)

This guide explains how to make a Home Assistant script open a specific app on a
Google TV device (Chromecast with Google TV or similar) and navigate to a
screen in it, using only the **Android TV Remote** integration. Once set up, it
works on both Wi‑Fi and Ethernet, and the TV needs no ADB or extra apps.

The worked example is the `TV2Live` script. It turns on the TV, opens
**TV 2 Play** and starts the **TV 2** live channel.

---

## Why the obvious approaches fail

The Android TV Remote integration opens apps with `remote.turn_on` and an
`activity` value:

| `activity` value | What the TV does | Problem |
|---|---|---|
| Package name, e.g. `dk.tv2.tv2playtv` | Turned into `market://launch?id=…` | On some Google TV builds (e.g. Chromecast HD, Android TV 14) the Play Store only handles `market://details`, **not** `market://launch`. The log shows `ActivityNotFoundException` and Home Assistant logs *"Received an error from the device"*. |
| Web link, e.g. `https://play.tv2.dk/…` | Opens whichever app claims the link | Since Android 12 a web link only opens in an app if the domain is **verified** for that app. Otherwise it goes to the browser placeholder, and the TV says *"you don't have an app to support this"*. |

**The fix:** find a web link that the app itself declares, then approve that domain
for the app **once** with ADB. After that, `remote.turn_on` with the link opens
the app reliably, and ADB can be turned off again.

> Try the simple package-name method first. On many Google TV devices
> `market://launch` works, and none of this is needed.

---

## What you need

- **Home Assistant** with the **Android TV Remote** integration set up for the TV
  (gives you `remote.<your_tv>`).
- A **PC** with Android **platform-tools** (`adb`)
  <https://developer.android.com/tools/releases/platform-tools>.
- The TV on **Wi‑Fi** during the one-time setup. Wireless debugging switches
  itself off on Ethernet. You can move the TV back to Ethernet afterwards.

---

> **Shortcut:** after Step 1, the helper script
> [`tools/Approve-GoogleTvAppLink.ps1`](../tools/Approve-GoogleTvAppLink.ps1)
> (or [`tools/approve-google-tv-app-link.sh`](../tools/approve-google-tv-app-link.sh)
> on macOS/Linux) does Steps 2 to 4 for you. Run it with `-ListLinks` to see
> another app's links. The manual commands below show what it does.

## Step 1: Turn on debugging on the TV

1. Connect the TV to **Wi‑Fi**, on the same network as the PC. Unplug the
   Ethernet cable if there is one. Wireless debugging only works over Wi‑Fi.
2. **Settings → System → About**: select **Android TV OS build** 7 times until it
   says you are a developer.
3. **Settings → System → Developer options**:
   - turn on **USB debugging**
   - turn on **Wireless debugging** (only possible on Wi‑Fi)

## Step 2: Connect from the PC

1. Open **Wireless debugging → Pair device with pairing code**. The TV shows a
   6‑digit code and an `IP:port`.
2. On the PC:
   ```sh
   adb pair <IP>:<pairing-port> <6-digit-code>
   adb mdns services          # shows the _adb-tls-connect port
   adb connect <IP>:<connect-port>
   adb devices -l             # the TV should be listed as "device"
   ```
   The connect port is also shown on the **Wireless debugging** screen under
   *IP address and port*.
3. Close the pairing dialog on the TV with **Back**.

From here on, `adb shell …` means run on the TV. With several devices
connected, add `-s <IP>:<port>`.

## Step 3: Find the app's package name and the web links it declares

```sh
adb shell pm list packages | grep -i tv2
# → package:dk.tv2.tv2playtv   (the Google TV app; dk.tv2.tv2play is the phone app)

adb shell "dumpsys package dk.tv2.tv2playtv | sed -n '/Activity Resolver Table/,/Receiver Resolver Table/p'"
```

Look for a filter with `Action: "android.intent.action.VIEW"`, a `Scheme` of
`http` or `https`, and an `Authority` (domain) and `Path`. For TV 2 Play:

```
http:
  dk.tv2.tv2playtv/.pdl.main.PdlMainActivity
    Action: "android.intent.action.VIEW"
    Category: "android.intent.category.BROWSABLE"
    Scheme: "http"
    Authority: "tv2play.dk"
    Path: "PatternMatcher{GLOB: /start}"
```

That gives the link `http://tv2play.dk/start`, which opens the app's front page.
Use the exact scheme, domain and path. Here that's `http`, not `https`, and
`tv2play.dk`, not `play.tv2.dk`.

> If the app declares **no** http/https VIEW filter, this method can't work for
> that app. See [Troubleshooting](#troubleshooting).

## Step 4: Approve the domain for the app

```sh
adb shell pm get-app-links --user 0 dk.tv2.tv2playtv
#   Selection state:
#     Disabled:
#       tv2play.dk

adb shell pm set-app-links-user-selection --user 0 --package dk.tv2.tv2playtv true tv2play.dk

adb shell pm get-app-links --user 0 dk.tv2.tv2playtv
#   Selection state:
#     Enabled:
#       tv2play.dk
```

Check that the link now resolves to the app and not to the browser placeholder:

```sh
adb shell cmd package resolve-activity -a android.intent.action.VIEW \
  -c android.intent.category.BROWSABLE -d 'http://tv2play.dk/start'
# → name=dk.tv2.tv2playtv.pdl.main.PdlMainActivity, packageName=dk.tv2.tv2playtv
```

If a web browser is installed on the TV (the Google TV Streamer can have one),
this shows `com.android.internal.app.ResolverActivity` (Android's app chooser)
instead. That is fine when the domain is under `Enabled:` above and the app is
listed by:

```sh
adb shell cmd package query-activities --brief -a android.intent.action.VIEW \
  -c android.intent.category.BROWSABLE -d 'http://tv2play.dk/start'
```

A link sent from Home Assistant then still opens the approved app directly.
Confirm it in Step 5.

The approval is stored on the TV and survives restarts. It is lost if the app is
uninstalled or its data is cleared. Then repeat Steps 1, 2 and 4.

## Step 5: Test from Home Assistant

In **Tools → Actions** (named *Developer Tools* before 2026.8):

```yaml
action: remote.turn_on
target:
  entity_id: remote.<your_tv>
data:
  activity: http://tv2play.dk/start
```

The app should open. Use the TV in Step 6 to learn the screens.

## Step 6: Work out the button presses and build the script

Navigate the app with the TV remote and write down the presses. Make the sequence
work from every starting state the app can be in. For TV 2 Play:

| App state when the link is sent | First screen | Focus |
|---|---|---|
| App fully closed (e.g. after a restart) | Profile picker *"Hvem ser med?"* | Default profile |
| App already running in the background | Front page | *Forside* in the left menu |

A single fixed sequence handles both:

1. **OK**: picks the profile, *or* on the front page moves focus into the banner.
2. **Left**: puts focus back on *Forside* in the menu. It does nothing after a
   profile pick, because the menu is already focused.
3. **Down + OK**: *Live TV*.
4. **OK**: the first channel, TV 2.

Button names for `remote.send_command` include `DPAD_UP`, `DPAD_DOWN`,
`DPAD_LEFT`, `DPAD_RIGHT`, `DPAD_CENTER` (OK), `BACK` and `HOME`.

The resulting script is below. It is also in the repository as
[`homeassistant/scripts/tv2live.yaml`](../homeassistant/scripts/tv2live.yaml),
and as a reusable blueprint with adjustable delays,
[`homeassistant/blueprints/script/google_tv_tv2_live.yaml`](../homeassistant/blueprints/script/google_tv_tv2_live.yaml).

```yaml
alias: TV2Live
description: >-
  Turns on the Google TV and opens TV 2 live. Uses only Android TV Remote
  (works on Wi-Fi and Ethernet). Needs tv2play.dk approved for TV 2 Play on
  the TV.
mode: single
sequence:
  - alias: Turn on Google TV (and the TV via HDMI-CEC)
    action: remote.turn_on
    target:
      entity_id: remote.<your_tv>
  - delay:
      seconds: 10
  - alias: Open TV 2 Play (front page)
    action: remote.turn_on
    target:
      entity_id: remote.<your_tv>
    data:
      activity: http://tv2play.dk/start
  - alias: Wait for the profile picker or front page to load
    delay:
      seconds: 12
  - alias: "OK: picks the profile if shown (otherwise moves focus into the front page)"
    action: remote.send_command
    target:
      entity_id: remote.<your_tv>
    data:
      command: DPAD_CENTER
  - delay:
      seconds: 6
  - alias: "Left: focus back on the menu (Forside)"
    action: remote.send_command
    target:
      entity_id: remote.<your_tv>
    data:
      command: DPAD_LEFT
  - delay:
      seconds: 1
  - alias: Choose Live TV in the menu (down + OK)
    action: remote.send_command
    target:
      entity_id: remote.<your_tv>
    data:
      command:
        - DPAD_DOWN
        - DPAD_CENTER
      delay_secs: 1
  - delay:
      seconds: 5
  - alias: Start TV 2 (OK)
    action: remote.send_command
    target:
      entity_id: remote.<your_tv>
    data:
      command: DPAD_CENTER
```

Test it from each starting state in the table above. If a slow cold start lets OK
arrive before the profile picker is showing, lengthen the 12‑second wait.

## Step 7: Clean up

On the PC:

```sh
adb disconnect
adb kill-server
```

On the TV, **Settings → System → Developer options**:

- turn off **Wireless debugging** and **USB debugging**
- optionally run **Revoke USB debugging authorizations**, which forgets the PC's key

The TV can now go back to Ethernet. The script doesn't use ADB.

---

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| *"You don't have an app to support this"* | The domain approval is missing or was reset (app reinstalled or data cleared). Repeat Step 4. Also check that you used the exact scheme, domain and path from Step 3. |
| Nothing happens; HA logs *"Received an error from the device"* | You passed a package name and the TV doesn't support `market://launch`. Use the approved web link. |
| The app opens but presses land in the wrong place | Timing or a starting state you didn't account for. Lengthen the delays, or add a press that "normalises" focus whatever the state, like **Left** in the example. |
| The app declares no http/https link | This method can't open it. The alternative is the ADB integration with `am start -n <package>/<activity>`, which also lets a script read the current screen with `dumpsys activity activities`. That needs port 5555 open, which closes on every restart, and Wireless debugging, which only works on Wi‑Fi. The **Auto ADB** app (github.com/nozza87/Auto_ADB) can reopen the port at boot. On a non-English TV, pair it through its web page, because its accessibility pairing looks for the English dialog title. |
| `current_activity` on the remote entity never changes | Normal on some devices: it stays on `com.google.android.tv.remote.service`. Don't use it to detect which app is open. |

## Reference: TV 2 Play (Google TV app)

| Item | Value |
|---|---|
| Package | `dk.tv2.tv2playtv` |
| Launcher activity | `dk.tv2.tv2playtv/.splash.SplashActivity` |
| Declared link | `http://tv2play.dk/start` → `.pdl.main.PdlMainActivity` (front page) |
| Domain to approve | `tv2play.dk` |
| Screens | `.profile.ProfileActivity` (profile picker), `.pdl.main.PdlMainActivity` (front page), `.live.play.LivePlaybackActivity` (live player) |
| Front page menu, top to bottom | Min side, Søg, **Forside** (default focus), Live TV, Kategorier |
| Live TV channel row, left to right | **TV 2** (default focus), TV 2 News, ... (Right once + OK = TV 2 News) |
