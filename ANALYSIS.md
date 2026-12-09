Your monitor is the Dell UltraSharp U5226KW. It can show both Macs side by side, but its built-in KVM only moves the keyboard and mouse when you switch it, with a button or a hotkey. To have the cursor just slide from one Mac to the other, you need software on both Macs. Here's the setup.

**Cables**
- **MacBook Pro:** connect it with the included Thunderbolt 4 cable to the Thunderbolt port. That one cable carries video, USB and charging (up to 140 W).
- **MacBook Air:** it needs two cables. For video, use a USB-C to HDMI or DisplayPort cable into HDMI 1 or DP 1. For KVM data, use a USB-C to USB-C cable into one of the rear USB-C upstream ports (the box comes with USB-C to USB-A, which won't work). The monitor won't charge the Air, so keep its MagSafe plugged in.
- **Keyboard and mouse:** plug them into the monitor's USB-A ports. A Logitech Unifying or Bolt receiver works. Bluetooth won't follow the switch, because the pairing lives in each Mac.

**Monitor menu (the joystick on the back)**
1. In PIP/PBP, set PIP/PBP Mode to Configuration 1. That's an even split at 3072x2560 and 120 Hz per half.
2. Assign the Thunderbolt input to one half and HDMI/DP to the other. Use Video Swap if they end up on the wrong sides.
3. In the USB settings, pair the Air's video input with the USB-C port you used, for example "HDMI 1 to USB-C 2". Thunderbolt pairs on its own.
4. Shortcut Key 1 is USB Switch by default, so that's how you move the keyboard and mouse.

**Moving the cursor between Macs without switching**
- **Dell Display and Peripheral Manager (DDPM), the easiest route:** install it on both Macs and turn on its network KVM in PBP mode. The cursor crosses the dividing line, and clipboard and file drag work too. It can lag a bit over Wi-Fi.
- **Universal Control:** Apple's built-in way to share a keyboard and mouse. It needs the same Apple ID on both Macs, Bluetooth and Handoff turned on, and the Macs within about 10 m of each other. In Displays > Arrange, put the two halves edge to edge. Dell says it conflicts with DDPM's network KVM, so pick one.
- **Deskflow:** a free app that works the same way.
- **Where the keyboard goes:** with any of these three, plug the keyboard and mouse straight into your main Mac instead of the monitor.

**Things to know**
- Use the normal PbP. macOS doesn't support "Screen Partition".
- Update the monitor firmware with Dell's macOS package. On Tahoe, update to 26.2 first, or the firmware tool says it isn't for this monitor.
- Some people report a black screen after the Mac wakes from sleep. Unplugging the monitor's power fixes it.

I'd start with the cables and the Configuration 1 split, then try DDPM. If it feels laggy, switch to Universal Control. Sources: [Dell manual](https://objects.icecat.biz/objects/mmo_139681975_1768901561_1477_2767291.pdf), [DDPM for macOS](https://www.dell.com/support/kbdoc/en-us/000201067/dell-display-and-peripheral-manager-for-macos), [Tweakers review](https://tweakers.net/reviews/14580/dell-ultrasharp-u5226kw-megamonitor-biedt-ongekende-werkruimte.html), [Universal Control](https://support.apple.com/en-us/102459).
