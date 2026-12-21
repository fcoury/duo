# Dell Duo · Divider timing and portal concept

## What the mouse did

Two round trips on the U5226KW in Equal split, using Dell Duo 0.9.1
(build 15) on both Macs and the shared Logitech receiver. Each row starts
when the existing chevron first appeared on the sending Mac. Times are
seconds from that cue. The 500 ms push is separate.

| Trip | Direction | Receiver left | USB appeared | Mouse service appeared | Pointer moved |
| --- | --- | ---: | ---: | ---: | ---: |
| 1 | Right → left | 0.36 | 2.23 | 2.26 | 2.36 |
| 1 | Left → right | 0.77 | 2.76 | 2.78 | 6.69 |
| 2 | Right → left | 0.50 | 2.39 | 2.42 | 3.22 |
| 2 | Left → right | 0.47 | 2.59 | 2.63 | 2.64 |

**Median cue to motion was 2.93 s.** Three switches took 2.36–3.22 s.
The slow return included about 3.9 s between mouse service registration
and the first cursor change. Felipe confirmed continuous movement on that
return. The measurements do not isolate where that delay occurred.
Four trials are enough to reject a fixed arrival timer. They do not
establish how often a slow handoff happens.

The two read-only observers sampled the chevron window, USB receiver
046d:c53a, mouse service and system pointer. The test called for continued
small vertical strokes through each switch. Each first pointer change
was followed by three more within 90 ms. The observers used a persistent
SSH echo test to estimate the clock offset from the shortest round trip
in each nearby batch. The left clock was roughly 13 ms behind the right.
Sampling gaps at the cue were 11–26 ms and at first movement 5–57 ms.
Treat these as approximate observed intervals. They include scheduling,
exclude sound output latency and do not measure screen scanout or the
instant each mouse report reached the hardware.

## What the user sees and hears

Use the second round trip as the real-time reference. The desktop backgrounds,
pointer paths, dimming and playback rail in the concept video illustrate
the handoff. The product draws only the small edge and arrival effects.

1. **Charge.** At the point of contact, grow two arcs and draw a few sparks
   toward the divider in proportion to the sustained push. Start faintly
   after 100 ms to avoid flashes on ordinary bumps. Cancel silently on a
   reversal, pause, button press or exit before 500 ms.
2. **Release.** At recognition, snap the arcs open around a directional
   chevron. Play one short glass tick. This is the signal to stop pushing.
   Hold a thin glow during the final monitor checks. If the request is
   canceled, dissolve it quietly and keep the existing diagnostic.
3. **Depart.** When the sending Mac has both a successful send and a
   receiver removal, collapse the light into the last point of contact.
   Play a single 360 ms descending rush of air and fade the edge trail
   over about 1.6 s. Keep the rest of the wait silent. If the receiver
   stays attached, expire the effect without declaring success or retrying.
4. **Arrive.** On the receiving Mac, arm after the shared mouse attaches.
   Wait for its first real X or Y movement and a change in cursor position.
   Expand a ring at that Mac’s actual cursor and play a soft rising D–A
   pair, 87 ms apart. The user can immediately find the active pointer.
   Disarm after one arrival, device removal, a layout change or 10 s.

## Implementation sequence

1. Expose progress from `DividerGesture` and pass it through `DividerMonitor`
   to `DividerFeedback`. Use a small, reusable, click-through panel with
   Core Animation layers. Preload the three sounds. Anchor the effect to
   the original gesture before the existing Dock adjustment. Keep monitor
   reads, writes, cancellation and cooldown independent of rendering.
2. Connect the outgoing collapse to the same two events used for Dock
   clearance, in either order. Handle this independently of Dock visibility.
   Prototype this first in **Test only** using simulated departures.
3. Extend `HubMouse` to observe relative Y for arrival only. Preserve the
   X-only push logic. Require an actual transition from absent to present
   while in a stable split. Ignore startup enumeration, wake, held buttons
   and trackpads. Sample the pointer while waiting for the first movement.
4. Keep the two Macs independent. A new USB attachment cannot tell the
   destination whether the source used a gesture, a shortcut or a replug.
   Offer the arrival cue separately as **Highlight returning mouse**.
   Explain that it can accompany any qualifying reconnection. Leave it
   off by default. No peer network or transfer of cursor coordinates is needed.
5. Keep the current chevron and tick as the default. Offer **Portal** as
   an optional style, respecting each Mac’s separate visual and audio
   switches. Respect system volume, mute and Reduce Motion. Use a brief
   static highlight for reduced motion. Never hide or seize the real pointer.

## Acceptance checks

- Replay all four timings and a failed send. Confirm one recognition cue,
  no premature arrival and no repeated sound during the 6.69 s case.
- Test both directions at several heights, including the Dock, different
  scale factors, a second screen and an incoming pointer far from the edge.
- Verify canceled pushes, manual switches, USB replug, wake, held buttons,
  vertical first motion, audio-only, visuals-only and both effects off.
- Confirm the overlay never takes focus or intercepts a click. Compare
  live timing with the current cue and check the one-command rule.
