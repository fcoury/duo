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
| T | Thunderbolt full screen, independent of pane order |
| D | DisplayPort 1 full screen, independent of pane order |

Shortcuts trigger on release. If macOS reports a registration conflict, use the menu. In full screen, the Dell’s USB assignments determine where the keyboard and mouse go. Bluetooth paired directly to a Mac stays there. Devices such as drives and Ethernet can move with the hub.

### Customize input shortcuts

Open **Controls & setup… → Input shortcuts…**. Click the shortcut beside a port to replace it or **Record…** to assign a new one. Press a key combination with Control, Option or Command, or a function key. **Esc** cancels recording and **×** clears a shortcut. The four split, side and USB shortcuts above stay fixed.

Assignments are saved separately on each Mac. Thunderbolt, DisplayPort 1 and 2, and HDMI 1 and 2 are always listed, even when unplugged. Assign a shortcut only when you know the input has a signal. Switching to an empty port can blank the screen. The menu bar’s **Full screen by input** submenu lists the assigned ports. Selecting an input leaves your preferred split order unchanged.

## Keep windows off a hidden input

Open **Controls & setup…** on the Mac whose desktop you want to change. Check **Disconnect Dell when this Mac is hidden**. It starts off on each Mac. For example, enable it on the DP 1 Mac to keep windows and the pointer on its laptop screen while Thunderbolt is full screen.

- Dell Duo checks the monitor every two seconds. After two matching readings show another input full screen, it removes the Dell from this Mac’s desktop. Returning to this input or split mode reconnects the screen automatically. Allow a few seconds for the picture to settle.
- Keep another physical display awake and turn off mirroring. Dell Duo needs an open laptop screen or a recognized external backup display. It uses private macOS display controls, which can change with macOS updates. No additional app or Accessibility grant is needed for connection changes.
- Choose **Reconnect Dell** in the menu bar or the controls window to undo a disconnection. This works without a monitor reply and leaves the selected input alone. The Dell stays connected until this Mac is visible again. To see its picture immediately, also select its input or **Show both Macs**.
- Clearing the checkbox or quitting Dell Duo restores the display it disconnected. A prolonged loss of monitor replies also triggers recovery. The setting works independently of **Live controls** and desktop memory, including in monitor preview. Practice mode never touches displays.

## Dismissing the controls

The window hides after a successful live screen action or a sent USB switch. You can also press **Esc** or switch to another app. Previews, practice actions and refreshes leave the result visible. Failed actions show the error. An open setup or confirmation sheet stays in place when you switch apps.

The Dock icon appears while the controls are open, including when minimized. Click it to bring the window back. Closing or dismissing the controls removes the running Dock icon. The menu bar icon, enabled shortcuts and desktop memory keep running. Choose **Controls & setup…** to reopen the window. Hiding the controls does not cancel a switch in progress.

## Open at login

Keep the installed app in `~/Applications/Dell Duo.app`. Select **Open at login on this Mac** in the controls window on each Mac where you want Dell Duo to start. Clear it to stop automatic launch on that Mac. The checkbox reads the macOS [login item](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp) and refreshes when you return from System Settings. If approval is pending, choose **Login Items…**.

At login the app starts in the menu bar, with your existing settings for shortcuts and desktop memory. It sends no video or USB switch command. Select **Controls & setup…** from the menu to show the window. A normal manual launch also opens the window.

For remote setup, the installed executable accepts `--login-item on`, `--login-item off` or `--login-item status`. To test a quiet launch without logging out, quit Dell Duo and run `open -g "$HOME/Applications/Dell Duo.app" --args --background`.

## Remember this Mac’s desktop

Leave **Remember this Mac’s desktop** on and keep Dell Duo running on both Macs. The first visit to each mode starts with the desktop macOS presents. Arrange the screens and windows as you prefer, then wait a few seconds or click **Save**. The app learns further changes automatically. **Restore** retries the last saved layout for the current mode. Profiles are local, keyed by full or split and the connected displays. Preview only prevents Dell writes. The desktop checkbox controls macOS restoration separately.

- **Screens.** Saves logical and pixel resolution, refresh rate, primary display and relative positions. Uses [Quartz Display Services](https://developer.apple.com/documentation/coregraphics/quartz-display-services) to apply available modes and origins in one session transaction. Waits for a stable matching configuration before moving windows. Mirroring, rotation changes and unavailable modes can prevent restoration.
- **Windows.** Choose **Allow windows…**, then enable Dell Duo under **Privacy & Security → Accessibility** on each Mac. The [macOS accessibility API](https://developer.apple.com/documentation/applicationservices/1460434-axuielementsetattributevalue) allows moving and resizing windows. Ad-hoc rebuilds may require granting access again. Without it, the app still remembers the screens.
- **Limits.** Restoration targets visible standard windows of the same running app instance, using a private macOS window-number lookup. It skips minimized, hidden and native full-screen windows and other Spaces. It does not reopen windows, reorder Spaces or restore focus. Some apps restrict resizing.
- **Timing.** Before the first live video command, the initiating Mac captures the outgoing layout. The other Mac uses its latest stable sample, normally up to two seconds old. Desktop memory watches the Dell’s available display timings. Only the optional disconnect feature polls DDC in the background. Allow a few seconds for each transition. A USB-only action does not trigger desktop restoration.
- **Recovery.** If a saved mode or window move cannot be confirmed, read the status and use **Restore** to retry or **Save** to accept the new desktop. Uncheck desktop memory to stop automatic capture and restoration. The local file is `~/Library/Application Support/Dell Duo/desktops.plist`. It holds display geometry and window numbers, process identifiers, launch times and frames. It stores no titles or contents.

## Build and test

Use Apple’s Command Line Tools or Xcode. No packages need downloading.

```fish
./build.sh test
./build.sh
open "build/Dell Duo.app"
```

Run `./build.sh test-panel` in a signed-in macOS desktop session to exercise window dismissal. It opens a temporary controls window with a simulated monitor and no DDC driver.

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

The [disconnect test](hardware/Disconnect-test.md) covers input detection with the Dell offline in macOS and a direct Thunderbolt-to-DP 1 full-screen switch on the two Macs.

The real monitor answered all four reads through the Sabrent. The simulated tests cover both host positions and 20 ordered input pairs. Both video links answered reads in the two-Mac test. Two full → split → full cycles verified both desktop profiles. See the [test record](hardware/Desktop-test.md). This test did not send a USB switch. Losing the control link when the other Mac takes over can leave the result unconfirmed. Manual recovery is in the wiring guide.

Protocol references include [m1ddc](https://github.com/waydabber/m1ddc) ([MIT license](hardware/m1ddc-LICENSE)) and documented [Dell layouts](https://github.com/tatimblin/delldisplay/blob/main/docs/pxp.md), [inputs](https://github.com/tatimblin/delldisplay/blob/main/docs/input.md) and [USB controls](https://github.com/tatimblin/delldisplay/blob/main/docs/kvm.md). Those write sequences were studied on a different Dell model. Some panels may require repeated frames. Dell Duo deliberately sends each Set once.
