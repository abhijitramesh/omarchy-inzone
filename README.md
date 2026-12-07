# INZONE for Omarchy

See your headset battery in the Omarchy bar. Click the headphone icon for hardware volume, game/chat mix, sidetone, noise control, startup settings, and per-headset desktop alerts.

![INZONE Audio panel with battery, volume, mix, sidetone, and ambient sound controls](preview.png)

## Supported hardware

| Headset | Connection | Tested |
| --- | --- | --- |
| Sony INZONE H9 II | USB receiver | Live status, sidetone, and auto power-off |
| Sony INZONE Buds | USB receiver | Interface tested with simulated headset data |

The panel displays settings the device reports. Ambient mode exposes ambient level and voice focus. Bluetooth status refers to the headset's Bluetooth radio and connections. The plugin communicates through the INZONE USB receiver.

## Install

Tested with Omarchy 4.6. You need the Arch packages `git`, `cmake`, `ninja`, `gcc`, and `hidapi` to build the backend, plus `headsetcontrol` for its USB permissions rules. Install `libnotify` if you want desktop alerts. Replug the receiver if you just installed the permissions rules.

```sh
omarchy plugin add https://github.com/abhijitramesh/omarchy-inzone
cd ~/.config/omarchy/plugins/abhijit.inzone
./backend/build
omarchy plugin enable abhijit.inzone --section right
```

The build downloads a pinned HeadsetControl source commit, applies the included patch, and compiles the backend into the plugin's own `bin/` directory. It uses your normal user permissions. The plugin runs independently of ZoneOut.

## Use

- **Audio** covers hardware volume, game/chat mix, sidetone, noise control, and microphone and Bluetooth status.
- **Settings** covers startup noise and Bluetooth modes, auto-off, voice prompts, and voice language.
- **Alerts** covers battery, charging, microphone, Bluetooth, and noise mode changes. Alerts are off until you enable them.

The service listens for headset events and refreshes status every ten seconds as a fallback. Run `omarchy-shell abhijit.inzone status` for its current JSON snapshot or `./bin/headsetcontrol --inzone-status` from the plugin directory for a fresh hardware read.

## Update or remove

After updating with `omarchy plugin update abhijit.inzone`, rerun `./backend/build` in the plugin directory and then run `omarchy-shell shell reloadPlugins`.

To remove the widget, source checkout, and local backend build, run `omarchy plugin remove abhijit.inzone`.

## Credits and license

The backend extends [HeadsetControl 4.3.0](https://github.com/Sapd/HeadsetControl/tree/4.3.0) and uses its Sony HID transport. The [ZoneOut protocol notes](https://github.com/marcinjakubowski/zoneout/blob/49ebedb178f10c84c7e42e0e946c0ac971d08376/SPECS.md) helped document the device operations.

Plugin code is available under [GPL-3.0-or-later](LICENSE). Upstream HeadsetControl code retains its original license notices.
