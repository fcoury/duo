import AppKit

// Substituted for the DDC driver in the test-panel build.
final class Monitor: DisplayLink {
    static let panel = Practice()
    func snapshot() -> State { Self.panel.snapshot() }
    func send(_ command: Command) { Self.panel.send(command) }
}

@main struct WindowTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        UserDefaults.standard.setVolatileDomain(["left": 25, "right": 15, "remember": false, "live": false],
                                                forName: UserDefaults.argumentDomain)
        let desktop = Desktop()
        let controls = desktop.controls
        assert(!controls.live && !controls.remember)
        app.finishLaunching()
        desktop.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))

        func settled() {
            let deadline = Date().addingTimeInterval(8)
            while controls.busy && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            assert(!controls.busy)
        }

        func checkDock(_ expected: NSApplication.ActivationPolicy, line: UInt = #line) {
            // Dismissal updates the policy on the next main-loop turn.
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            assert(app.activationPolicy() == expected, "Dock policy \(app.activationPolicy().rawValue) at line \(line)")
        }

        settled()
        let window = app.windows.compactMap { $0 as? ControlsWindow }.first!
        assert(window.isVisible)
        controls.run(.split)
        settled()
        assert(!controls.failed && window.isVisible && Monitor.panel.value.layout == 0)
        checkDock(.regular)

        controls.editingShortcuts = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        assert(window.attachedSheet != nil)
        controls.record(.hdmi2)
        let chord = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .option, .command],
                                     timestamp: 0, windowNumber: window.attachedSheet!.windowNumber, context: nil,
                                     characters: "h", charactersIgnoringModifiers: "h", isARepeat: false, keyCode: 4)!
        app.sendEvent(chord)
        assert(controls.recording == nil && controls.shortcuts[.input(.hdmi2)]?.label == "⌃⌥⌘H")
        controls.assign(nil, to: .hdmi2)
        UserDefaults.standard.removeObject(forKey: "inputShortcuts")
        controls.editingShortcuts = false
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))

        let event = Notification(name: NSApplication.didResignActiveNotification)
        window.miniaturize(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        assert(window.isMiniaturized, "AppKit did not minimize the test window")
        desktop.applicationDidResignActive(event)
        checkDock(.regular)
        assert(window.isMiniaturized)
        _ = desktop.applicationShouldHandleReopen(app, hasVisibleWindows: false)
        settled()
        RunLoop.main.run(until: Date().addingTimeInterval(1))
        assert(!window.isMiniaturized && window.isVisible)
        window.performClose(nil)
        checkDock(.accessory)
        desktop.present()
        window.close()
        desktop.present() // A queued dismissal must not undo an immediate reopen.
        checkDock(.regular)

        // No global shortcut registration in this test process.
        controls.onModeChanged = nil
        controls.live = true
        defer { UserDefaults.standard.removeObject(forKey: "live") }
        controls.run(.split)
        settled()
        assert(!window.isVisible && Monitor.panel.value.layout == 0x24)
        checkDock(.accessory)
        desktop.present()
        controls.run(.left)
        desktop.showPanel() // Reopened while the action was running.
        settled()
        assert(window.isVisible && Monitor.panel.value.layout == 0)

        controls.help = true
        desktop.applicationDidResignActive(event)
        assert(window.isVisible)
        assert(app.activationPolicy() == .regular)
        controls.help = false
        desktop.applicationDidResignActive(event)
        assert(!window.isVisible)
        checkDock(.accessory)
        controls.run(.toggle) // Invalid in full screen. Errors must show the panel.
        settled()
        assert(controls.failed && window.isVisible)
        checkDock(.regular)
        let escape = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                                      charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)!
        window.sendEvent(escape)
        assert(!window.isVisible)
        checkDock(.accessory)

        Thread.sleep(forTimeInterval: 2.1) // USB cooldown
        controls.run(.split)
        settled()
        desktop.present()
        controls.run(.toggle)
        settled()
        assert(!controls.failed && !window.isVisible && Monitor.panel.owner == .dp1)
        checkDock(.accessory)
        assert(desktop.item.menu != nil)
        print("PASS · recording and clearing a physical input shortcut in the editor")
        print("PASS · live actions, preview, errors, setup, deactivation, cancel and reopen during a switch")
        print("PASS · Dock presence on open, minimize, reopen, close and automatic dismissal")
    }
}
