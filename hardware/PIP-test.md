# Picture in Picture on the U5226KW · 20 December 2026

The DP 1 Mac started full screen with a Magic Keyboard and USB receiver on
the Dell hub. Both Macs had the same two inputs configured, DP 1 on the left
and Thunderbolt on the right. The running 0.5 apps were quit for this test
after backing up their preferences and desktop profiles.

## What the panel did

A temporary driver used Duo’s command planner and monitor transport. It
retried reads after link changes. Each command was sent once. Both Macs
read the following states. The table shows only the selected input byte
of register 60. Its high byte stayed local to the reading Mac.

| Picture | Main input 60 | Layout E9 | Sources E8 | USB map E7 |
|---|---|---|---|---|
| Full DP 1 | 0F | 0000 | 6739 | 2140 |
| Small inset, DP 1 main | 0F | 0021 | 6739 | 2140 |
| Small inset, Thunderbolt main | 19 | 0021 | 672F | 2140 |
| Large inset, Thunderbolt main | 19 | 0022 | 672F | 2140 |
| Large inset, DP 1 main | 0F | 0022 | 6739 | 2140 |
| Full DP 1 | 0F | 0000 | 6739 | 2140 |

- The observer at the monitor confirmed the small inset first and then the
  larger one. The driver selected 21 and 22 directly. Duo enters with 21
  and preserves either size on a repeated PIP request.
- In small PIP with each Mac as main, sending E7 = FF00 moved both USB
  devices from DP 1 to Thunderbolt. Sending it from Thunderbolt moved both
  devices back. Both USB device trees and the video registers were checked
  after each move. This verifies device attachment. It does not measure
  physical typing or mouse movement.
- E5 = F010 exchanged the inputs in both PIP sizes. Both USB devices stayed
  on DP 1. A confirmed swap took about five seconds.
- On each Mac, the large picture ran at 6144 × 2560 and the inset input at
  3072 × 1280, both at 120 Hz. The main picture offered the same native
  timing as full screen. This is why desktop memory needs the E9 reading.
- After returning to full DP 1 and restarting both 0.5 apps, the receiver,
  keyboard, display modes and origins matched the starting state. All six
  visible windows on the Thunderbolt Mac and all seven on the DP 1 Mac
  matched their original frames within two points.

## Later display failure

The comparison finished at 14:39:11 local time. At 14:39:25, the DP 1 Mac
logged an external display powering down. WindowServer stopped responding.
Its watchdog report captured Duo **0.5** waiting in
`MacDisplayConnection.disconnect()` on the control queue. macOS 27.0.1
reported a DCPEXT0 panic in `power_down_M3` during an automatic mode change.
The Mac restarted at 14:40:35.

The reports do not establish the cause. The live sequence was not repeated
with automatic disconnection enabled. The tests in `Tests/DisplayWatcherTests.swift`
exercise PIP reconnection, return to full screen and manual override with
simulated display services.

## Duo 0.6 verification

- The build passed `./build.sh test` and `./build.sh test-panel`. The panel
  test uses simulated hardware. It entered PIP and swapped the pictures via
  the menu, returned to split, and moved simulated USB in PIP.
- With both Macs in equal split, each staged app completed three read-only
  previews. Both planned a single E9 = 0021 write to enter PIP and a single
  E7 = FF00 write for a USB switch. No display or USB changes were sent.
- The installed executables matched. Both registered seven shortcuts and
  kept their login and input settings. All 11 saved display geometries and
  all 15 visible window frames matched the pre-install comparison. The GUI
  copies initially reported window access off after ad-hoc signing.
- The USB round trips above used the live command driver. The installed
  hotkeys were checked for registration without repeating the physical test.
