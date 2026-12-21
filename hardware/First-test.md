# First switch on the U5226KW

The Dell handles both live video feeds and switches its downstream USB devices. Each Mac runs Dell Duo locally. Keep both laptop lids open and the trackpads available until both directions work. Eject drives on the hub and check **USB → Ethernet Switch Mode** if you rely on the Dell for your network connection.

## Wire once

1. Connect the Pro directly to the Dell’s **Thunderbolt 4 upstream (140 W)** port for video, data and charging.
2. Connect the Air directly to **DP 1** with a USB-C to DisplayPort cable. Connect a second USB data cable from the Air to **USB-C 2 upstream** on the Dell. Keep the Air on its charger.
3. Move the keyboard, mouse or their USB receivers to Dell downstream ports. Bluetooth devices paired directly to a Mac stay with that Mac. Remove the Sabrent from both video and USB paths.
4. In the Dell joystick menu, enable **Others → DDC/CI**. In **USB**, assign **DP 1** to **USB-C 2**. If you use HDMI or DP 2, substitute that input in both the Dell menu and the app. An adapter can carry video while blocking DDC/CI.
5. Leave **Screen Partition** off. Turn off input auto-selection for the test. Accept any macOS accessory prompt on each Mac.

### If USB-C 2 is occupied

With the back of the display facing you, the three USB-C upstream ports immediately to the right of Thunderbolt (140 W) are USB-C 2, 3 and 4 in order. Use the middle one for **USB-C 3**. Press the joystick, tilt it up for the main menu, then select **USB → DP 1 assign to → USB-C 3**. The app uses the video input name either way.

For a staged migration, keep the Sabrent on the first Mac until both pictures work. Moving the Thunderbolt video cable to the Mac will interrupt video briefly. Move the shared peripherals to the Dell before testing USB.

## Verify in order

1. Start full screen on Thunderbolt. Read the display state on the Pro. Verify the Air can show its own picture and read the display state when selected with the joystick. Return to Thunderbolt.
2. Request **Equal split** or **Picture in Picture**. Check both pictures and read the state from each Mac. Both Macs should see the same main and secondary inputs. Their local connections should differ.
3. Open an empty text document on each Mac. Switch USB once. Wait for the devices to reconnect. Test typing and pointer movement. Switch back from the other Mac and test again. Both pictures should stay in place.
4. Test the shortcuts in both directions. Test full screen on each Mac and return to split from each. Check that the other displays remain usable.

## Recover

Use a laptop trackpad or the Dell joystick if USB or video stops responding. For video, set **PIP/PBP Mode → Off**, then **Input Source → Thunderbolt (140 W)**. For USB in PBP or PIP, use the monitor’s **USB Switch** shortcut. Recheck the downstream connections and upstream assignments. A lost control link after a change leaves the result uncertain. Check the picture before sending another command.

See the [Dell U5226KW user guide](https://device.report/m/87666d35a3111130d3f2cab8d06f4eebd6a078faa7c81461fba2bcb19bd08163.pdf#page=73) for the USB menu and KVM wiring.
