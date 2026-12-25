# HomeAssistant-TV2Live

Start **TV 2** or **TV 2 News** live on a **Google TV** device (Chromecast with
Google TV and similar) from Home Assistant in one action. The script turns on
the TV, opens the **TV 2 Play** app and starts the chosen live channel.

The script uses only Home Assistant's built-in **Android TV Remote**
integration. Day to day there's no ADB and no extra app on the TV, and it works
on both Wi‑Fi and Ethernet.

The same technique works for other apps. See
[docs/google-tv-app-launch-guide.md](docs/google-tv-app-launch-guide.md).

## Why this is needed

On some Google TV devices neither of the usual ways to open an app from Home
Assistant works:

- **Package name** (`activity: dk.tv2.tv2playtv`): the Play Store on the device
  doesn't handle `market://launch`, so nothing happens. Home Assistant logs
  *"Received an error from the device"*.
- **Web link** (`activity: https://play.tv2.dk/...`): Android 12+ only opens web
  links in an app if the domain is verified for it. TV 2 Play's isn't, so the TV
  says *"you don't have an app to support this"*.

The fix is to approve the domain of a link the app declares
(`http://tv2play.dk/start`) for the app **once**, with ADB. After that the link
opens TV 2 Play through the normal remote integration.

## Repository layout

| Path | What it is |
|---|---|
| [`homeassistant/blueprints/script/google_tv_tv2_live.yaml`](homeassistant/blueprints/script/google_tv_tv2_live.yaml) | Script blueprint: choose your remote entity and channel, adjust delays |
| [`homeassistant/scripts/tv2live.yaml`](homeassistant/scripts/tv2live.yaml) | Plain YAML script for TV 2 |
| [`homeassistant/scripts/tv2news.yaml`](homeassistant/scripts/tv2news.yaml) | Plain YAML script for TV 2 News |
| [`tools/Approve-GoogleTvAppLink.ps1`](tools/Approve-GoogleTvAppLink.ps1) | One-time setup helper (Windows / PowerShell) |
| [`tools/approve-google-tv-app-link.sh`](tools/approve-google-tv-app-link.sh) | One-time setup helper (macOS / Linux) |
| [`docs/google-tv-app-launch-guide.md`](docs/google-tv-app-launch-guide.md) | Full guide: background, manual steps, adapting to other apps, troubleshooting |

## Requirements

- Home Assistant with the **Android TV Remote** integration for the Google TV
  (gives `remote.<name>`).
- For the one-time setup only:
  - a PC with Android
    [platform-tools](https://developer.android.com/tools/releases/platform-tools)
    (`adb`)
  - the Google TV on **Wi‑Fi**, because Wireless debugging switches itself off
    on Ethernet
- **TV 2 Play** installed on the Google TV (package `dk.tv2.tv2playtv`) and
  signed in.

## One-time setup (approve the link)

1. **Connect the Google TV to Wi‑Fi**, on the same network as the PC. If it
   uses an Ethernet adapter, unplug the cable for now. Wireless debugging only
   works over Wi‑Fi and switches itself off on Ethernet.
2. On the TV, go to **Settings → System → About** and select
   **Android TV OS build** 7 times to enable Developer options.
3. In **Settings → System → Developer options**, turn on **USB debugging** and
   **Wireless debugging**.
4. Open **Wireless debugging**. Note the *IP address and port*, then open
   **Pair device with pairing code**.
5. On the PC, run (with the two `IP:port` values from the TV):

   ```powershell
   .\tools\Approve-GoogleTvAppLink.ps1 -PairAddress <IP:pairing-port> -Device <IP:port>
   ```

   adb asks for the 6‑digit code shown on the TV. The script ends with
   `OK: http://tv2play.dk/start now opens dk.tv2.tv2playtv.`

   macOS/Linux: run `adb pair <IP:pairing-port>`, then
   `./tools/approve-google-tv-app-link.sh <IP:port>`.
6. Turn **USB debugging** and **Wireless debugging** off again. The approval
   stays, and the TV can go back to Ethernet. Plug the cable back in if you
   unplugged it.

The approval survives restarts. It is lost if TV 2 Play is uninstalled or its data is
cleared. Then repeat the setup.

## Install the script

**Option A: blueprint (recommended).**

[![Open your Home Assistant instance and show the blueprint import dialog with this blueprint pre-filled.](https://my.home-assistant.io/badges/blueprint_import.svg)](https://my.home-assistant.io/redirect/blueprint_import/?blueprint_url=https%3A%2F%2Fgithub.com%2Fsmolesen%2FHomeAssistant-TV2Live%2Fblob%2Fmain%2Fhomeassistant%2Fblueprints%2Fscript%2Fgoogle_tv_tv2_live.yaml)

Or go to **Settings → Automations & scenes → Blueprints → Import blueprint**
and paste:

```
https://github.com/smolesen/HomeAssistant-TV2Live/blob/main/homeassistant/blueprints/script/google_tv_tv2_live.yaml
```

Then open **Google TV - open a TV 2 Play live channel → Create script**, choose
your Google TV remote entity and set **Channel position**: `0` for TV 2, `1` for
TV 2 News. Create one script per channel you want. Needs Home Assistant 2024.8
or newer.

**Option B: plain script.** Go to **Settings → Automations & scenes → Scripts →
Add script → Edit in YAML**, paste
[`homeassistant/scripts/tv2live.yaml`](homeassistant/scripts/tv2live.yaml) (TV 2)
or [`homeassistant/scripts/tv2news.yaml`](homeassistant/scripts/tv2news.yaml)
(TV 2 News), and replace `remote.your_google_tv` with your remote entity.

## Voice control with Google Assistant

Google Assistant shows Home Assistant scripts as scenes, so once a script is
exposed you can say *"Hey Google, activate TV2Live"*. The script's name is
what you say.

- **Home Assistant Cloud (Nabu Casa):** go to **Settings → Voice assistants →
  Expose**, and expose the script to Google Assistant.
- **Manual `google_assistant:` integration (YAML):** scripts are exposed by
  default, unless your config sets `expose_by_default: false` or leaves `script`
  out of `exposed_domains`. If it does, add the script under `entity_config`:

  ```yaml
  google_assistant:
    # ...your existing settings...
    entity_config:
      script.tv2live:
        expose: true
        name: TV2Live
        aliases:
          - TV 2 live
  ```

  Then check the configuration and run the **Google Assistant: Reload** action.

Either way, finish by saying *"Hey Google, sync my devices"*, or by running the
`google_assistant.request_sync` action. The script should then appear in the
Google Home app. If Google mishears the name, add an alias that is easier to
say.

## How it works

1. `remote.turn_on`, then wait 10 s. This turns on the Google TV, and the TV
   too through HDMI-CEC.
2. `remote.turn_on` with `activity: http://tv2play.dk/start`, then wait 12 s.
   This opens TV 2 Play.
3. **OK**. If TV 2 Play was closed, it shows the profile picker and OK picks the
   default profile. If it was already running, it opens on the front page and
   OK moves focus into the banner.
4. **Left**. This puts focus back on *Forside* in the menu. It does nothing after
   a profile pick.
5. **Down + OK** opens *Live TV*, with focus on the first channel, TV 2.
6. **Right** × channel position (none for TV 2, once for TV 2 News), then **OK**
   starts the channel.

Tested on a Chromecast with Google TV HD (Android TV 14), with TV 2 Play in
three starting states: closed, open on the front page, and left from live
playback.

## Troubleshooting

| Symptom | Fix |
|---|---|
| *"You don't have an app to support this"* | The approval is missing or was reset. Repeat the one-time setup. |
| Nothing happens, *"Received an error from the device"* in the log | The script is passing a package name instead of the link. |
| TV 2 Play opens but ends on the wrong screen | A slow cold start. Raise *Wait for the app to load* in the blueprint, or the 12 s delay in the script. TV 2 Play may also have changed its menu layout. |

More is in the [guide](docs/google-tv-app-launch-guide.md#troubleshooting).

## Adapting to another app

1. Run `.\tools\Approve-GoogleTvAppLink.ps1 -Device <IP:port> -Package <pkg> -ListLinks`
   and find an `http`/`https` VIEW filter (domain and path).
2. Approve it:
   `.\tools\Approve-GoogleTvAppLink.ps1 -Device <IP:port> -Package <pkg> -Domain <domain> -Link <link>`.
3. Copy the script and replace the link and the button sequence with what that
   app needs.

## License

[MIT](LICENSE). Not affiliated with TV 2 or Google.
