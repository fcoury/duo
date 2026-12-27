# Dell Duo

Dell Duo is a menu bar controller for a Dell U5226KW and two Apple silicon Macs running macOS 13 or later. It uses the Dell’s two video inputs and built-in USB hub. The optional divider gesture observes the shared mouse locally. There is no network connection, screen streaming, background installation or dependency on Dell software.

## Start here

1. Open **Dell Duo.app** on each Mac. Use **Dell-Duo.zip** to move the app to the second Mac. Use the [same signed build](#build-and-test) on both Macs. This private build is unnotarized and macOS may block a transferred copy.
2. Follow the [wiring and recovery guide](hardware/First-test.md). Default positions are Thunderbolt on the left and DisplayPort 1 on the right. Choose the same two inputs in the same order on both Macs.
3. Try **Equal split** or **Picture in Picture** in preview. Duo reads the Dell and shows the planned steps without sending any changes. **Copy diagnostics** includes the raw values and planned commands. Refresh after changes from the other Mac or the joystick.
4. Enable **Live controls** on each Mac only when ready. This choice persists until you turn it off or change the input pair. Closing the window leaves the menu and shortcuts active. Quit from the split-screen icon in the menu bar.

| Hold Control + Option + Command and press | Action |
|---|---|
| 1 | Equal split with the configured left and right pictures |
| 2 | Left Mac full screen |
| 3 | Right Mac full screen |
| P | Keep the current main picture and show the other Mac in an inset |
| K | Move the Dell USB hub between the two Macs in PIP or equal split |
| T | Thunderbolt full screen, independent of pane order |
| D | DisplayPort 1 full screen, independent of pane order |

Shortcuts trigger on release. If macOS reports a registration conflict, use the menu. In full screen, the Dell’s USB assignments determine where the keyboard and mouse go. Bluetooth paired directly to a Mac stays there. Devices such as drives and Ethernet can move with the hub.

### Permissions on each Mac

Open **Controls & setup…**. The window fits the monitor controls and Mac settings side by side. Under **Permissions on this Mac**, choose **Request…** for each feature you want. Enable Dell Duo in the System Settings pane that opens. Accept **Quit & Reopen** if prompted. Both rows stay visible even when the features are off. **Granted** means this copy of Duo has access. Click it to review the setting.

- **Input Monitoring** lets Duo recognize pushes from the shared mouse.
- **Accessibility** lets Duo restore windows, briefly hold the shared mouse during handoffs and notify the Dock when the pointer moves inward.

The **?** button shows the path of the running copy. If macOS shows an older build enabled but Duo still shows **Request…** after reopening, remove only Dell Duo’s row from that permission pane. Add `~/Applications/Dell Duo.app`, enable it and reopen that copy.

### Push across the divider to switch USB

1. **Start with Test only.** Grant **Input Monitoring** and select **Test only** under **Push at divider** on each Mac. The setting defaults to **Off**.
2. **Try both directions.** In Equal split, move from inside the picture to the divider at any height. Keep moving right from the left picture or left from the right picture for half a second. **Pushes detected** should increase once. Move away and repeat. Test only previews the cues without switching USB or moving the pointer. Use the manual USB switch to test the other Mac.
3. **Enable switching.** Eject drives attached to the monitor first. Enable **Live controls** and select **Switch USB** on both Macs. A push moves the whole hub and leaves both pictures unchanged. USB reconnection takes extra time. The receiving Mac keeps its previous pointer position. **Control–Option–Command–K** remains available. Turning off Live controls returns the gesture to Test only.

The gesture currently supports the Logitech USB receiver `046d:c53a` under the Dell’s USB4206 hub. Only motion from that receiver can trigger the switch. Duo does not store pointer paths or read keystrokes. Choose **Off** to stop listening.

**Freeze shared mouse during handoff** is an optional checkbox under **Switch USB** on each Mac. The pointer stays free while you push. At recognition Duo briefly filters movement from the shared mouse until the receiver disconnects, the switch is canceled or two seconds elapse. The trackpad, other mice, clicks and scrolling still work. The receiving Mac stays free to move immediately. Manual switches, Preview and Test only never freeze the mouse.

The filter uses the event service ID of the mouse currently attached through the hub. Two private macOS functions identify the source of each mouse movement. If that information is missing or Accessibility is unavailable, the switch can proceed without a freeze.

**Stop pushing at the cue.** In **Controls & setup… → Push at divider**, choose **Visual** (Off, Chevron or Portal) and **Sound** (Off, Tick or Portal) independently on each Mac. Use **Preview** to play the effects locally without switching USB. New installations start with Chevron and Tick. Duo preserves previously disabled cues.

**Portal** follows your pointer up and down the divider as you push. Stop pushing when the chevron flashes or you hear the glass tick. Easing back inside the picture keeps the request active. When USB leaves, the portal folds shut at the final handoff height with a whoosh. If the switch fails, the effect clears. **Copy diagnostics** includes the reason for cancellation. Reduce Motion replaces the animation with a brief static highlight.

**Highlight returning mouse** adds a ring for Portal visuals and a rising chime for Portal sound. It waits for the shared mouse to move the cursor within ten seconds of reconnecting, including vertical strokes. This can also happen after a manual switch or a replug. The Macs don't exchange pointer locations. The ring follows the receiving Mac’s pointer until it fades, even across local displays. Preview and Test only simulate the return after the [measured median delay](hardware/Divider-timing.md).

**Keep the Dock out of the way.** If a divider push leaves the pointer on a visible, auto-hiding side Dock, Duo moves the outgoing pointer inward after the shared mouse disconnects. It stays at the same height and starts there on the return trip. To let Duo notify the Dock of the move, enable **Privacy & Security → Accessibility** on that Mac. Without it, the Dock may stay visible until the next mouse movement. This permission also enables window restoration if desktop memory is on. Manual switches leave the pointer alone.

Parking the pointer, moving vertically or dragging will not switch. After a push or reconnection, move at least 24 points into the picture before trying again. If another local display adjoins part of the divider, that part stays open for crossing onto it. Duo checks the current inputs and gesture before sending one USB command. It never retries an uncertain switch. Full screen and PIP disable the gesture.

### Use Picture in Picture

1. **Show the inset.** Press **Control–Option–Command–P**. The full-screen Mac stays large. From equal split, the left picture stays large. Duo puts the other configured input in a small inset.
2. **Move the keyboard and mouse.** Press **Control–Option–Command–K**. Wait for USB devices to reconnect. Press the same shortcut on the receiving Mac to switch back. Both Macs need live controls for this round trip.
3. **Exchange the pictures.** Choose **Swap PIP pictures** from the menu bar or **Swap pictures** in the PIP controls. The USB hub stays on the same Mac.
4. **Leave PIP.** Use **Control–Option–Command–1** for equal split, **2** or **3** for the configured left or right Mac, or a full-screen input shortcut.

With both configured inputs already in PIP, pressing **Control–Option–Command–P** keeps their order and size. Duo recognizes small and large insets. It has no size or position control, and the diagram shows an example corner. Desktop memory pauses in PIP on each Mac and resumes when full screen or equal split settles.

### Customize input shortcuts

Open **Controls & setup… → Input shortcuts…**. Click the shortcut beside a port to replace it or **Record…** to assign a new one. Press a key combination with Control, Option or Command, or a function key. **Esc** cancels recording and **×** clears a shortcut. The layout and USB shortcuts stay fixed. If you previously assigned **Control–Option–Command–P** to an input, Duo keeps that assignment. Change or clear it to enable the PIP shortcut. The menu action remains available.

Assignments are saved separately on each Mac. Thunderbolt, DisplayPort 1 and 2, and HDMI 1 and 2 are always listed, even when unplugged. Assign a shortcut only when you know the input has a signal. Switching to an empty port can blank the screen. The menu bar’s **Full screen by input** submenu lists the assigned ports. Selecting an input leaves your preferred split order unchanged.

## Keep windows off a hidden input

Open **Controls & setup…** on the Mac whose desktop you want to change. Check **Disconnect Dell when this Mac is hidden**. It starts off on each Mac. For example, enable it on the DP 1 Mac to keep windows and the pointer on its laptop screen while Thunderbolt is full screen.

- Dell Duo checks the monitor every two seconds. After two matching readings show another input full screen, it removes the Dell from this Mac’s desktop. Returning to this input, equal split or PIP reconnects the screen automatically. Allow a few seconds for the picture to settle.
- Keep another physical display awake and turn off mirroring. Dell Duo needs an open laptop screen or a recognized external backup display. It uses private macOS display controls, which can change with macOS updates. No additional app or Accessibility grant is needed for connection changes.
- Choose **Reconnect Dell** in the menu bar or the controls window to undo a disconnection. This works without a monitor reply and leaves the selected input alone. The Dell stays connected until this Mac is visible again. To see its picture immediately, also select its input, **Equal split** or **Picture in Picture**.
- Clearing the checkbox or quitting Dell Duo restores the display it disconnected. A prolonged loss of monitor replies also triggers recovery. The setting works independently of **Live controls** and desktop memory, including in monitor preview. Practice mode never touches displays.

## Event scripts

Open **Controls & setup… → This Mac → Event scripts…** and choose **Open Scripts Folder…**. Put trusted executable files with a shebang in either directory under `~/.config/duo/hooks/`. Enable **Run scripts when display usage changes** on each Mac separately. This works in preview and with automatic disconnection and desktop memory off. Practice mode never runs scripts.

- `dell-active/` runs when this Mac has an active Dell screen and supplies the main image or the second picture in split or PIP.
- `dell-inactive/` runs when the Dell leaves the desktop or another input takes over and this Mac is no longer visible.

Duo runs the initial event after startup or enabling scripts, then only on changes. It waits for two matching polls about two seconds apart. Sleep and unknown readings interrupt confirmation. A USB switch alone does nothing. **Run** executes the chosen event immediately, even if it differs from the current state. Use the other Run button to undo a font test.

Duo executes nonhidden executable files in filename order from the event directory, as your user, without loading a shell profile. Each gets ten seconds. Failures appear in the sheet and diagnostics and do not prevent later scripts from running. Use absolute paths. `DUO_EVENT` is the directory name, `DUO_INPUT` is this Mac’s input name and `DUO_LAYOUT` is the current picture label. Unavailable details are empty.

### Rex font example

Enable **Rex → Settings → General → Remote Control** to let Rex clients perform actions in the app. The [example script](Tools/hooks/rex-font.sh) uses the Mac’s local hostname as its Rex client label. Verify this with `rex --autostart=false client list`. Install the same script in both folders before enabling events.

```sh
for event in dell-active dell-inactive; do
    dir="$HOME/.config/duo/hooks/$event"
    mkdir -p "$dir"
    install -m 700 Tools/hooks/rex-font.sh "$dir/rex-font.sh"
done
```

The script sets 21.5 pt when active and 16.5 pt when inactive. When Rex is closed it writes the starting font size without launching Rex.

## Dismissing the controls

Clicking away or switching apps leaves the controls and Dock icon visible. The window closes when you press **Esc**, click the close button or complete a manual live action. Divider pushes, previews, practice actions and refreshes leave it open. Failed manual actions show the error. Switching apps stops shortcut recording.

The Dock icon appears while the controls are open, including when minimized. Click it to bring the window back. Closing or dismissing the controls removes the running Dock icon. The menu bar icon, enabled shortcuts and desktop memory keep running. Choose **Controls & setup…** to reopen the window. Hiding the controls does not cancel a switch in progress.

## Open at login

Keep the installed app in `~/Applications/Dell Duo.app`. Select **Open at login on this Mac** in the controls window on each Mac where you want Dell Duo to start. Clear it to stop automatic launch on that Mac. The checkbox reads the macOS [login item](https://developer.apple.com/documentation/servicemanagement/smappservice/mainapp) and refreshes when you return from System Settings. If approval is pending, choose **Login Items…**.

At login the app starts in the menu bar, with your existing settings for shortcuts and desktop memory. It sends no video or USB switch command. Select **Controls & setup…** from the menu to show the window. A normal manual launch also opens the window.

For remote setup, the installed executable accepts `--login-item on`, `--login-item off` or `--login-item status`. To test a quiet launch without logging out, quit Dell Duo and run `open -g "$HOME/Applications/Dell Duo.app" --args --background`.

## Remember this Mac’s desktop

Leave **Remember this Mac’s desktop** on and keep Dell Duo running on both Macs. The first visit to each mode starts with the desktop macOS presents. Arrange the screens and windows as you prefer, then wait a few seconds or click **Save**. The app learns further changes automatically. **Restore** retries the last saved layout for the current mode. Profiles are local, keyed by full or split and the connected displays. Preview only prevents Dell writes. The desktop checkbox controls macOS restoration separately.

- **Screens.** Saves logical and pixel resolution, refresh rate, primary display and relative positions. Uses [Quartz Display Services](https://developer.apple.com/documentation/coregraphics/quartz-display-services) to apply available modes and origins in one session transaction. Waits for a stable matching configuration before moving windows. Mirroring, rotation changes and unavailable modes can prevent restoration.
- **Windows.** Request **Accessibility** on each Mac. The [macOS accessibility API](https://developer.apple.com/documentation/applicationservices/1460434-axuielementsetattributevalue) allows moving and resizing windows. Without it, the app still remembers the screens.
- **Limits.** Restoration targets visible standard windows of the same running app instance, using a private macOS window-number lookup. It skips minimized, hidden and native full-screen windows and other Spaces. It does not reopen windows, reorder Spaces or restore focus. Some apps restrict resizing.
- **Timing.** Before the first live video command, the initiating Mac captures the outgoing full or split layout. The other Mac uses its latest stable sample, normally up to two seconds old. Desktop memory, automatic disconnection and the divider gesture share a monitor read every two seconds while any of them is enabled and the display is awake. Turn all three off to stop background polling. A USB-only action skips desktop capture and restoration.
- **PIP.** The main picture offers the same display timings as full screen. Duo checks the monitor layout before using a desktop profile. It pauses automatic capture and restoration in PIP, disables **Save** and **Restore**, and skips samples when the Dell does not respond.
- **Recovery.** If a saved mode or window move cannot be confirmed, read the status and use **Restore** to retry or **Save** to accept the new desktop. Uncheck desktop memory to stop automatic capture and restoration. The local file is `~/Library/Application Support/Dell Duo/desktops.plist`. It holds display geometry and window numbers, process identifiers, launch times and frames. It stores no titles or contents.

## Build and test

Use Apple’s Command Line Tools or Xcode. Neither test needs a signing key. Run the panel test in a signed-in macOS desktop session. It opens a temporary controls window with a simulated monitor and no DDC driver.

```sh
unset NO_COLOR
./build.sh test
./build.sh test-panel
```

### Sign updates on one Mac

Run `security find-identity -v -p codesigning` on the signing Mac. For a first build prefer Developer ID Application, or use Apple Development for private use. Check the team and expiry in Keychain Access. For updates keep using the original identity, even if another becomes available. Replace the placeholder with its full 40-digit SHA-1 fingerprint.

```sh
unset NO_COLOR
env DUO_SIGN_IDENTITY=YOUR_CERTIFICATE_FINGERPRINT ./build.sh
codesign --verify --strict --verbose=2 "build/Dell Duo.app"
codesign -d -r- -vv "build/Dell Duo.app"
```

The build requires a matching valid identity and never falls back to ad-hoc signing. Use the outputs only after a successful build. Review `build/Dell Duo.app` and transfer `build/Dell-Duo.zip` to the second Mac. The private key stays in Keychain on the signing Mac. When ready, quit Duo on each Mac, replace `~/Applications/Dell Duo.app` and reopen that copy.

The old ad-hoc grants were tied to a specific code hash. Expect to grant Input Monitoring and Accessibility once again on each Mac after the transition. Keep the bundle ID `local.dell-duo.controller` and Apple's [default designated requirement](https://developer.apple.com/documentation/technotes/tn3127-inside-code-signing-requirements) stable. To test retention, check both features after a subsequent signed update on each Mac without regranting access. Signature checks alone cannot confirm this.

Before expiry, select a valid replacement fingerprint and compare the old and new requirements with `codesign -d -r-`. The current Apple Development requirement checks the certificate common name and Apple chain. The same team alone is insufficient. A different name or a switch to Developer ID can require fresh grants.

To check effective access before and after replacing the installed app, run this on each Mac. Launch Services starts a fresh instance under the app's identity. This check reports the build, path, mouse listening, Accessibility and mouse event posting. It never requests permission, opens a mouse device or sends a monitor command.

```fish
set report (mktemp)
env -u NO_COLOR open -n -W -g --stdout "$report" "$HOME/Applications/Dell Duo.app" --args --permissions
cat "$report"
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

For an isolated ten-minute gesture test, run the following with the mouse on the Dell. This instance has no monitor actions, shortcuts, desktop restoration or saved setting changes. It reports connection status and push counts. Turn the gesture off in any other running instance before testing.

```fish
open -n -g --stdout "$PWD/build/divider.log" "build/Dell Duo.app" --args --test-divider
tail -f build/divider.log
```

## How it works

- Uses private macOS IOAVService calls. OS updates and adapters can affect compatibility. External display identification requires a valid EDID checksum, Dell manufacturer and exact U5226KW model. Ambiguous matches block commands.
- Reads the current layout, main input, packed secondary inputs and USB mapping over DDC/CI. The [captured replies](hardware/u5226kw-full.txt) include this unit’s advertised values. The input register’s low byte selects the picture. Its high byte is interpreted as the local port.
- Uses E9 values 00 for full screen, 21 for small PIP, 22 for large PIP and 24 for equal split (hex). E5 = F010 swaps pictures. Duo changes only the low five bits of E8 to set the secondary input. It remembers the requested main picture across layout changes, reconnects, checks the display identity and confirms each video step before continuing.
- Sends E7 = FF00 once to switch USB. The saved mapping does not identify the current USB owner. If the picture or devices do not change, inspect the monitor and copy diagnostics before trying again. The app does not reprogram the USB mapping.
- The diagram shows the last register read. It cannot prove a live signal or tell whether a particular device reconnected. Actions always start with fresh reads. Avoid issuing commands from both Macs at once.

## Evidence and limitations

The [divider test](hardware/Divider-test.md) records the physical mouse probe, permission checks and successful two-way USB switching on 0.7.1.

The [PIP test](hardware/PIP-test.md) covers both sizes, both main inputs, USB switching and the subsequent display-controller panic on one Mac. If you encounter display instability, leave automatic disconnection off.

The [disconnect test](hardware/Disconnect-test.md) covers input detection with the Dell offline in macOS and a direct Thunderbolt-to-DP 1 full-screen switch on the two Macs.

The real monitor answered all four reads through the Sabrent. The simulated tests cover both host positions and 20 ordered input pairs. Both video links answered reads in the two-Mac test. Two full → split → full cycles verified both desktop profiles. See the [test record](hardware/Desktop-test.md). This test did not send a USB switch. Losing the control link when the other Mac takes over can leave the result unconfirmed. Manual recovery is in the wiring guide.

Protocol references include [m1ddc](https://github.com/waydabber/m1ddc) ([MIT license](hardware/m1ddc-LICENSE)) and documented [Dell layouts](https://github.com/tatimblin/delldisplay/blob/main/docs/pxp.md), [inputs](https://github.com/tatimblin/delldisplay/blob/main/docs/input.md) and [USB controls](https://github.com/tatimblin/delldisplay/blob/main/docs/kvm.md). Those write sequences were studied on a different Dell model. Some panels may require repeated frames. Dell Duo deliberately sends each Set once.
