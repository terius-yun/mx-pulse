<p align="center"><img src="assets/icon.png" width="128" alt="MX Pulse icon"></p>

# MX Pulse

**English** · [한국어](README.ko.md)

A macOS menu bar app that vibrates a Logitech MX Master 4 when a notification arrives. Each app can have its own vibration pattern, so with the sound off you can still tell by feel which app wants you.

![The pattern editor: the mouse's waveforms on top, the pattern being built below](assets/editor.png)

This is a personal project and is not affiliated with Logitech. MX Master is a trademark of Logitech.

## What it does

- The mouse vibrates when a notification arrives. Notifications hidden by a Focus can vibrate too.
- Each app can have its own pattern, or no vibration at all. Apps are added to the list by themselves once they send a notification.
- You build patterns from the 16 waveforms built into the mouse: click one to feel it, then chain as many as you like.
- One app vibrates at most once in a set time (10 seconds by default), however many notifications it sends.
- The interface is in English and Korean. Switch in Settings > General.

![Per-app settings: each app with its own pattern, the default pattern, or no vibration](assets/apps.png)

## Requirements

- macOS 15 or later
- MX Master 4 (tested only when paired directly over Bluetooth)
- An administrator account (notifications are detected with `log stream`)

## Install

**[Download MXPulse.dmg](https://github.com/terius-yun/mx-pulse/releases/latest/download/MXPulse.dmg)** (Apple silicon and Intel)

1. Open the DMG and drag MX Pulse into Applications.
2. Open MX Pulse. macOS will refuse the first time, because the app is not signed with an Apple developer certificate.
3. Go to System Settings > Privacy & Security, scroll down to "MX Pulse was blocked", and click **Open Anyway**. This is needed only once.

If you would rather not run an unsigned download, build it yourself. Xcode must be installed.

```sh
git clone https://github.com/terius-yun/mx-pulse.git
cd mx-pulse
scripts/build-app.sh        # build/MXPulse.app
scripts/build-dmg.sh        # build/MXPulse.dmg (optional)
open build/MXPulse.app
```

On first launch the app asks for **Input Monitoring** permission. Turn MX Pulse on in System Settings > Privacy & Security > Input Monitoring; the app connects to the mouse within a few seconds, without being reopened.

## Why Input Monitoring is needed

Vibration commands are sent by opening the mouse's HID device (HID++ 2.0, feature `0x19B0`). macOS asks for this permission from every app that opens a mouse or keyboard device. The app opens only the MX Master 4, and discards any input that is not the reply to a vibration command as soon as it is read. It never opens a keyboard. The code is in `Sources/MXPulseCore/HIDHapticDevice.swift`.

## Known limits

- **Detection depends on the wording of a system log line.** The app reads one line that Notification Center writes to the log. That is not a public interface, so a macOS update can break it. It was checked on macOS 27.2. "Check notification detection" in the menu tells you whether it works now. The check uses a Script Editor notification, so it fails if Script Editor's notifications are turned off.
- The title and text of a notification are not available. Rules are per app only.
- The mouse plays only its built-in waveforms. Their strength and length cannot be changed.
- A waveform sent while another is still playing is ignored by the mouse. That is why each waveform is followed by a wait as long as the waveform itself, filled in for you.
- A command now and then takes about half a second to reach the mouse. No waveform is lost, but the rhythm slips by that much.
- A Logi Bolt receiver, other firmware and other haptic mice have not been tested.
- What happens to a notification that shows no banner because its app is frontmost has not been checked.
- Windows is not supported yet.

## Development

A Swift package, with no Xcode project.

```sh
scripts/test.sh                                   # tests
swift run MXPulseProbe state                      # show the mouse's state
swift run MXPulseProbe wave 14                    # play one waveform
swift run MXPulseProbe pattern 0:280,0:0          # play waveform:wait(ms) pairs in order
swift run MXPulseProbe watch                      # print notifications as they are detected
swift run MXPulseProbe measure                    # time each waveform
scripts/make-screenshots.sh                       # redraw the pictures in assets/
```

| Folder | Contents |
|---|---|
| `Sources/MXPulseModel` | Waveform list, patterns, settings file. Not tied to an operating system. |
| `Sources/MXPulseCore` | Talking to the mouse (HID++), detecting notifications, playing patterns, keeping them from piling up |
| `Sources/MXPulse` | The menu bar app and its settings window (SwiftUI) |
| `Sources/MXPulseProbe` | A command-line tool for checking things |

Settings are kept in `~/Library/Application Support/MXPulse/settings.json`.

The standard HID haptic reports (`0x3C`/`0x3D`) are deliberately not used: on macOS, writing `0x3D` over Bluetooth drops the mouse's connection.

## License

MIT. See `LICENSE`.
