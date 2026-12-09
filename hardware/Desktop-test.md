# Desktop restoration test · 9 December 2026

Dell Duo 0.2 was installed on both Macs with Accessibility enabled. The Thunderbolt Mac initiated both cycles. The DP 1 Mac followed the timing changes on its own. No USB switch was requested.

| Checked on return to full screen | Thunderbolt Mac | DP 1 Mac |
|---|---|---|
| Display modes and positions matching the baseline | 3 of 3 | 2 of 2 |
| Original visible windows matching | 12 of 12 | 12 of 12 |
| Displaced test windows corrected by Dell Duo | 1 of 1 | 1 of 1 |

The first cycle established split profiles, then restored full screen. The second cycle matched the first split baseline on both Macs and verified deliberate window displacement on the return to full screen.

- The Thunderbolt Mac returned to the Dell as its primary display at 6144 × 2560 and 120 Hz. Its other screens returned to (2141, 2560) and (4879, −648).
- The DP 1 Mac kept its built-in display primary and the Dell at (1800, 0). Its full desktop on the Dell used 3072 × 1280 points at 2× scale and 120 Hz.
- In split mode, both Dell halves used 3072 × 2560 at 120 Hz. The Thunderbolt Mac’s initial split arrangement had the portable display as primary.

## How to repeat

1. Build the read-only comparison tool on each Mac. Use a new private directory for each baseline.

   ```fish
   swiftc -O Sources/{Layout,MacScreens,MacWindows,Protocol}.swift Tools/Compare.swift -o build/compare
   set run (mktemp -d)
   build/compare save "$run/full"
   ```

2. Click **Show both Macs**, wait for the split status, and save a baseline with `build/compare save "$run/split"`.
3. Return to the original input full screen, wait for the restore status, and run `build/compare check "$run/full"`. Repeat the cycle, checking the saved split baseline on the second visit.
4. To prove active window movement, use the temporary AppKit window in [TestWindow.swift](../Tools/TestWindow.swift). Run it as a separate app before recording the baseline. It moves and shrinks itself one second after seeing full screen return. Compare its actual frame afterward and check Dell Duo’s count of confirmed moves.

The comparison reads live window metadata independently of Dell Duo’s stored profiles. Window frames must match within two points. Logical and pixel dimensions, primary display and screen origins must match exactly. Refresh rates may differ by less than 0.01 Hz. The result verifies the final screen geometry. It does not distinguish which display settings macOS recovered on its own.
