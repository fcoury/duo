# Dell Duo

Dell Duo is a menu bar controller for a Dell U5226KW and two Apple silicon Macs running macOS 13 or later. It uses the Dell’s two video inputs and built-in USB hub. There is no network connection, screen streaming, input capture, background installation or dependency on Dell software.

## Start here

1. Open **Dell Duo.app** on each Mac. Use **Dell-Duo.zip** to move the app to the second Mac. The local build is ad-hoc signed and has no Apple notarization. If your Mac blocks transferred apps, build from source on that Mac.
2. Follow the [wiring and recovery guide](hardware/First-test.md). Default positions are Thunderbolt on the left and DisplayPort 1 on the right. Choose the same two inputs in the same order on both Macs.
3. Try **Show both Macs** in preview. It reads the Dell and describes the expected steps without changing anything. **Copy diagnostics** includes the raw values and planned commands. Refresh after changes from the other Mac or the joystick.
4. Enable **Live controls** on each Mac only when ready. This choice persists until you turn it off or change the input pair. Closing the window leaves the menu and shortcuts active. Quit from the split-screen icon in the menu bar.

| Hold Control + Option + Command and press | Action |
|---|---|
| 1 | Equal split with the configured left and right pictures |
| 2 | Left Mac full screen |
| 3 | Right Mac full screen |
| K | Switch the Dell USB hub between Macs while both pictures are up |

Shortcuts trigger on release. If macOS reports a registration conflict, use the menu. In full screen, the Dell’s USB assignments determine where the keyboard and mouse go. Bluetooth paired directly to a Mac stays there. Devices such as drives and Ethernet can move with the hub.

## Remember this Mac’s desktop

Leave **Remember this Mac’s desktop** on and keep Dell Duo running on both Macs. The first visit to each mode starts with the desktop macOS presents. Arrange the screens and windows as you prefer, then wait a few seconds or click **Save**. The app learns further changes automatically. **Restore** retries the last saved layout for the current mode. Profiles are local, keyed by full or split and the connected displays. Preview only prevents Dell writes. The desktop checkbox controls macOS restoration separately.

- **Screens.** Saves logical and pixel resolution, refresh rate, primary display and relative positions. Uses [Quartz Display Services](https://developer.apple.com/documentation/coregraphics/quartz-display-services) to apply available modes and origins in one session transaction. Waits for a stable matching configuration before moving windows. Mirroring, rotation changes and unavailable modes can prevent restoration.
- **Windows.** Choose **Allow windows…**, then enable Dell Duo under **Privacy & Security → Accessibility** on each Mac. The [macOS accessibility API](https://developer.apple.com/documentation/applicationservices/1460434-axuielementsetattributevalue) allows moving and resizing windows. Ad-hoc rebuilds may require granting access again. Without it, the app still remembers the screens.
- **Limits.** Restoration targets visible standard windows of the same running app instance, using a private macOS window-number lookup. It skips minimized, hidden and native full-screen windows and other Spaces. It does not reopen windows, reorder Spaces or restore focus. Some apps restrict resizing.
- **Timing.** Before the first live video command, the initiating Mac captures the outgoing layout. The other Mac uses its latest stable sample, normally up to two seconds old. Both watch the Dell’s available display timings without polling DDC. Allow a few seconds for each transition. A USB-only action does not trigger desktop restoration.
- **Recovery.** If a saved mode or window move cannot be confirmed, read the status and use **Restore** to retry or **Save** to accept the new desktop. Uncheck desktop memory to stop automatic capture and restoration. The local file is `~/Library/Application Support/Dell Duo/desktops.plist`. It holds display geometry and window numbers, process identifiers, launch times and frames. It stores no titles or contents.

## Build and test

Use Apple’s Command Line Tools or Xcode. No packages need downloading.

```fish
./build.sh test
./build.sh
open "build/Dell Duo.app"
```

For a guided dry run, quit Dell Duo, then run the following. This session uses simulated displays, USB and global shortcuts. It cannot send monitor commands or change saved settings. Quit and reopen normally to use the actual monitor.

```fish
open "build/Dell Duo.app" --args --practice
```

These commands read the monitor or local desktop without applying changes.

```fish
"build/Dell Duo.app/Contents/MacOS/DellDuo" --status
"build/Dell Duo.app/Contents/MacOS/DellDuo" --preview
"build/Dell Duo.app/Contents/MacOS/DellDuo" --desktop
```

## How it works

- Uses private macOS IOAVService calls. OS updates and adapters can affect compatibility. External display identification requires a valid EDID checksum, Dell manufacturer and exact U5226KW model. Ambiguous matches block commands.
- Reads the current layout, main input, packed secondary inputs and USB mapping over DDC/CI. The [captured replies](hardware/u5226kw-full.txt) include this unit’s advertised values. The input register’s low byte selects the picture. Its high byte is interpreted as the local port.
- Uses E9 = 24 hex for equal split, E9 = 00 for full screen and E5 = F010 to swap panes. Changes only the low five bits of E8 to set the secondary input. Reconnects, checks the display identity and confirms each video step before continuing.
- Sends E7 = FF00 once to switch USB. The saved mapping does not identify the current USB owner. If the picture or devices do not change, inspect the monitor and copy diagnostics before trying again. The app does not reprogram the USB mapping.
- The diagram shows the last register read. It cannot prove a live signal or tell whether a particular device reconnected. Actions always start with fresh reads. Avoid issuing commands from both Macs at once.

## Evidence and limitations

The real monitor answered all four reads through the Sabrent. The simulated tests cover both host positions and 20 ordered input pairs. Both video links answered reads in the two-Mac test. Two full → split → full cycles verified both desktop profiles. See the [test record](hardware/Desktop-test.md). This test did not send a USB switch. Losing the control link when the other Mac takes over can leave the result unconfirmed. Manual recovery is in the wiring guide.

Protocol references include [m1ddc](https://github.com/waydabber/m1ddc) ([MIT license](hardware/m1ddc-LICENSE)) and documented [Dell layouts](https://github.com/tatimblin/delldisplay/blob/main/docs/pxp.md), [inputs](https://github.com/tatimblin/delldisplay/blob/main/docs/input.md) and [USB controls](https://github.com/tatimblin/delldisplay/blob/main/docs/kvm.md). Those write sequences were studied on a different Dell model. Some panels may require repeated frames. Dell Duo deliberately sends each Set once.
