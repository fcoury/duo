# Divider gesture on the U5226KW · 20 December 2026

## Physical test with automatic USB switching disabled

Both Macs reported equal split, DP 1 on the left and Thunderbolt on the right.
Each Dell picture occupied 3072 × 2560 logical points. Both laptop screens
were below the Dell, so neither blocked the divider.

A temporary standalone probe used the app's mouse observer and gesture
detector. It had no monitor driver. The Logitech receiver exposed a USB
mouse interface (`046d:c53a`) below a USB4206 Smart Hub on each Mac.

- On Thunderbolt, horizontal samples continued with the pointer pinned to
  the left edge. The detector recognized one sustained push at 67% of the
  picture height.
- On DP 1, the receiver appeared after a manual USB switch. macOS logged
  `TCC deny IOHIDDeviceOpen` for the probe, preventing this first test.
- After the manual return, both Macs still reported the original split.
  The receiver and keyboard were back on Thunderbolt.

## Dell Duo 0.7

The signed, staged copies had matching executable hashes. Both reported
Input Monitoring off in the isolated `--test-divider` run. The test
sent no automatic USB command. Full simulated tests passed on both Macs.
The local panel test verified that one automatic request changes the
simulated USB owner, preserves both pictures and the open panel, and
blocks an immediate repeat.

The DP 1 Mac initially still ran Duo 0.6. After backing up the app,
preferences and desktop profiles, we installed 0.7 in
`~/Applications/Dell Duo.app` and started it in **Test only**. The
executable matched the 0.7 build running on Thunderbolt. All seven
shortcuts registered, login remained enabled and the original screen
geometry matched. The installed app still reported Input Monitoring off
in a fresh test process.

On Thunderbolt, Input Monitoring showed Dell Duo enabled and the running
0.7 build had **Switch USB** selected. The macOS privacy log recorded
a signature mismatch (status `-67050`) against the installed 0.6 hash
(`57936b8c…`). The running build had hash `c2232692…`. After backing up
0.6, preferences and desktop profiles, we installed the same 0.7 build
in `~/Applications/Dell Duo.app` and selected **Test only**. The split,
login and all seven shortcuts remained intact. Installation alone did
not refresh the grant.

After the grant was refreshed on Thunderbolt, the reopened 0.7 app
remained in **Test only**. A fresh instance of the installed app running
`--test-divider` identified the shared receiver and the leftward edge,
then counted three pushes. The DP 1 app subsequently recognized the
receiver and the rightward edge after its grant was refreshed.

## Dell Duo 0.7.1

Both Macs received the same signed executable after backups of 0.7,
preferences and desktop profiles. Both registered seven shortcuts and
kept login enabled. Both grants needed renewal. The read-only counter
recognized two leftward pushes on Thunderbolt. The DP 1 counter saw
the receiver and chose the rightward edge, but lost the monitor reading
before reporting a count. The extra counters were stopped to avoid
competing with the regular apps for monitor reads.

The unit and panel tests passed. The installed app on DP 1 had an
onscreen controls window and regular Dock presence while unfocused.
Both Macs subsequently showed **Switch USB** selected. The receiver
moved between the Macs and both desktops remained split. USB attachment
alone cannot show what triggered a handoff. Felipe confirmed that
pushing the mouse alone switched USB in both directions on 0.7.1.

## Dell Duo 0.8

Both Docks auto-hide on the right. The left Mac's Dock sits on the
divider. With USB on the right, the left pointer stayed pinned against
its Dock. A standalone Quartz warp moved it 72 points left. Felipe
confirmed the Dock stayed visible. The new build posts a mouse-moved
event instead when Accessibility allows it. The nudge requires a
successful divider command, receiver removal and the pointer still
on the visible Dock.

Both installed executables matched, retained **Switch USB** and login,
and registered all seven shortcuts. Simulated tests passed on both
Macs. The panel test on Thunderbolt checked that the chevron dismisses
itself without taking focus or intercepting clicks. A separate preview
rendered the chevron and decoded the tick as 80 ms.

The left Mac displayed the chevron and played the tick, but three
automatic requests were canceled before sending. In each diagnostic
entry the fresh snapshot showed the correct equal split. The old trace
printed the planned USB command before the final check. A manual
switch went through. The log did not identify the failed check.

## Dell Duo 0.8.1

The detector retains a recognized gesture while the user eases back
inside the picture. Late motion samples cannot erase it. Button
presses, receiver loss, display changes and expired requests can still
cancel it. Diagnostics record the reason and omit unsent commands on
cancellation. Tests cover reversing before and after recognition and
releasing inside the Dock. Simulated tests passed on both Macs, and
the panel test passed on Thunderbolt. The installed signed copies
matched on both Macs.

## Signed update from 0.9 to 0.9.1

Both Macs ran the same Apple Development build from
`~/Applications/Dell Duo.app`. After replacing the old ad-hoc build,
both initially reported missing access. Felipe granted access to 0.9
on each Mac. We used Launch Services to run `--permissions` in fresh
processes immediately before and after replacing the app, then repeated
the check after startup. No permission requests were made during the
update test.

| Mac | Build | Input Monitoring | Accessibility | Mouse event posting |
| --- | --- | --- | --- | --- |
| DP 1 (left) | 14 → 15 | Granted → Granted | Granted → Granted | Granted → Granted |
| Thunderbolt (right) | 14 → 15 | Granted → Granted | Granted → Granted | Granted → Granted |

Build 15 added the version and build number to the footer. The code
hash changed from `2236c50c…` to `56b58173…`. On both Macs each
build satisfied the other's designated requirement. The checks measure
effective access and leave macOS privacy settings untouched.

The window tests checked opening, a longer message and reopening
without scrollbars. The real controls on Thunderbolt fit in a
917 × 606 window with both permission rows and the footer visible.
Both Macs retained login, seven shortcuts, the split layout and
**Switch USB**. No USB command was needed for the permission test.

## Shared mouse freeze · 0.11.0 (build 18)

On the right Mac, the Quartz movement sender matched the event service
under the Logitech receiver’s mouse interface on two connections with
different service IDs. A standalone 650 ms trial suppressed 360 events.
The pointer stayed still during the measured hold and moved again after
release. A separate check exercised immediate teardown and the two-second
deadline with an unmatched sender.

Both signed apps kept their grants and ran with **Freeze shared mouse
during handoff** enabled. Three round trips produced these aggregate
counts from the temporary `--report-freeze` launch option.

| Round trip | Right to left, held | Left to right, held | Other movements passed on left |
| --- | ---: | ---: | ---: |
| 1 | 319 | 619 | 0 |
| 2 | 447 | 236 | 0 |
| 3 | 244 | 464 | 31 |

Felipe confirmed normal movement on the left trackpad during the hold.
The counter distinguishes the receiver from all other sources. It does
not attribute individual passed events to a specific trackpad. The
right Mac was in clamshell mode, so its trackpad was not tested.
Both video inputs remained in equal split. USB ended on the right.

## Repeat the hardware test

1. Allow Input Monitoring for the signed app on each Mac. Restart with
   **Test only** selected. Repeat a push near the top, middle and bottom
   on each side. Use the manual USB switch between sides.
2. Verify one count per sustained push and none for rest, reversal,
   vertical movement, dragging or the laptop trackpad.
3. Only when ready to move the whole hub, eject any drives and select
   **Switch USB** with **Live controls** on. Test each direction. Check
   actual mouse movement, typing, reconnect delay and unchanged pictures.
   Keep the laptop trackpads and Dell's manual USB switch available.
4. Grant Accessibility on the Mac with the Dock at the divider. Push at
   Dock height, stop at the cue, and wait for USB to disconnect. Check
   that the pointer moves inward at the same height and the Dock hides.
   Check the return trip and try each cue independently.
