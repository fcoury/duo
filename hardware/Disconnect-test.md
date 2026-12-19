# Input detection with DisplayPort disabled · 19 December 2026

The DP 1 Mac could read the U5226KW's current input and layout while macOS
used only its built-in display. A fresh DDC connection recovered after the
monitor changed layout. The connection opened before the test stopped working.

## Live test

Both Macs started in equal split with DP 1 on the left and Thunderbolt on
the right. The work Mac (macOS 27.3) drove the input changes. The personal
Mac (macOS 27.0.1) ran a standalone probe without BetterDisplay.

1. Switch to Thunderbolt full screen. Confirm the DP Mac still has both
   displays active and can read the Dell over DP 1.
2. On the DP Mac, verify an awake, unmirrored laptop panel and a single
   matching Dell. Use the private SkyLight display API
   (`SLSConfigureDisplayEnabled` or `CGSConfigureDisplayEnabled`) in a
   temporary [Quartz configuration](https://developer.apple.com/documentation/coregraphics/cgconfigureoption).
   Give the probe a 19-second reconnect timer independent of DDC and SSH.
3. Check active and online display lists before and after each sample.
   Compare a fresh [findDell](../Sources/Link.c) connection with a connection
   held open from before the disconnect. Read only input, layout and panes.
4. From the work Mac, enable split with Thunderbolt on the left, then swap
   the two inputs. Check the work Mac's own monitor readings after each step.

Only the built-in display appeared in both public display lists throughout
all 15 samples. System Information also showed only the laptop panel.
SkyLight's private display list retained the disabled Dell. The table counts
complete, checksum-valid sets of three replies from the DP Mac.

| Monitor state | Input 60 | Layout E9 | Panes E8 | Fresh | Held |
| --- | --- | --- | --- | ---: | ---: |
| Thunderbolt full screen | 0F19 | 0000 | 672F | 4 | 3 |
| Thunderbolt left, DP 1 right | 0F19 | 0024 | 672F | 3 | 0 |
| DP 1 left, Thunderbolt right | 0F0F | 0024 | 6739 | 2 | 0 |

The first complete fresh sample arrived about 3.4 seconds after entering
split and 3.3 seconds after swapping. Some reads failed during transitions.
The low byte of input 60 changed from 19 to 0F while the Dell was still
offline in macOS. Input 60 alone missed the earlier return to split.

## Recovery and scope

The timer re-enabled the Dell. Both Macs returned to the original split,
display modes and positions. All eight saved visible window frames on each
Mac matched within two points. The receiver was on the work Mac before and
after the test. No USB switch command was sent.

[Monitor.route()](../Sources/Monitor.swift) now opens a fresh link for
each poll. Only a confirmed full-screen route to a different input can
trigger disconnection. All split layouts keep the screen connected.

## Direct full-screen return with Dell Duo 0.5

The new app ran on the personal Mac with a temporary opt-in and its live
monitor controls and desktop memory disabled. The existing apps continued
handling desktop memory. A driver on the work Mac used Dell Duo's normal
input action. No BetterDisplay commands or USB switch commands were used.

1. The work Mac selected full-screen Thunderbolt from the original split.
   The personal Mac read `60=0F19 E9=0000`. Two independent System Information
   checks showed only its built-in screen, including one immediately before
   selecting DP.
2. The work Mac sent one `60=000F` command. The monitor confirmed
   `60=190F E9=0000` on Thunderbolt. The app reported reconnection about
   2.0 seconds after the command. This measures app status, not the first
   visible frame.
3. The personal Mac confirmed `60=0F0F E9=0000` and the Dell at
   6144 × 2560 and 120 Hz. No split-mode command was issued between the
   two full-screen states. Some independent DDC reads needed retries.
4. Both Macs returned to their original split and the receiver stayed with
   its original owner at the end. Eight of eight personal windows and seven
   of eight work windows matched immediately after restoration. One window
   needed a separate resize. The final comparison matched all 16 windows.

Manual reconnect was tested in the simulated menu and controller tests.
Sleep/wake and a live disconnect on the Thunderbolt Mac remain untested.
