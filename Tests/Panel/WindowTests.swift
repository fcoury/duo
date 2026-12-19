import AppKit

// Substituted for the DDC driver in the test-panel build.
final class Monitor: DisplayLink {
    static let panel = Practice()
    func snapshot() -> State { Self.panel.snapshot() }
    func send(_ command: Command) { Self.panel.send(command) }
}

// Simulate a hidden input with DDC unavailable. Manual recovery is local.
final class DisplayWatcher {
    var report: (String, Bool) -> Void = { _, _ in }
    var disconnected = false

    func setEnabled(_ enabled: Bool, on queue: DispatchQueue) {
        dispatchPrecondition(condition: .onQueue(queue))
        disconnected = enabled
        report(enabled ? "No reply" : "Off", enabled)
    }

    func reconnect() {
        disconnected = false
        report("Reconnected", false)
    }

    func shutdown() {
        disconnected = false
        report("Stopped", false)
    }
}

@main struct WindowTests {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        UserDefaults.standard.setVolatileDomain(["left": 25, "right": 15, "remember": false, "live": false],
                                                forName: UserDefaults.argumentDomain)
        let key = "disconnectWhenHidden"
        let previous = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.set(previous, forKey: key) }
        let desktop = Desktop()
        let controls = desktop.controls
        assert(!controls.live && !controls.remember && !controls.disconnectWhenHidden)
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

        func waitForConnection(_ status: String) {
            let deadline = Date().addingTimeInterval(3)
            while controls.connectionStatus != status && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
            assert(controls.connectionStatus == status)
        }

        settled()
        let window = app.windows.compactMap { $0 as? ControlsWindow }.first!
        assert(window.isVisible)
        waitForConnection("Off")
        let menu = desktop.item.menu!
        desktop.menuNeedsUpdate(menu)
        assert(!menu.item(withTitle: "Reconnect Dell")!.isEnabled)
        controls.disconnectWhenHidden = true
        waitForConnection("No reply")
        assert(controls.disconnected && controls.connectionError && Controls().disconnectWhenHidden)
        desktop.menuNeedsUpdate(menu)
        let reconnect = menu.item(withTitle: "Reconnect Dell")!
        assert(reconnect.isEnabled)
        menu.performActionForItem(at: menu.index(of: reconnect))
        settled()
        waitForConnection("Reconnected")
        assert(!controls.disconnected && !controls.connectionError && controls.disconnectWhenHidden)
        controls.disconnectWhenHidden = false
        waitForConnection("Off")
        assert(!Controls().disconnectWhenHidden)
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
        controls.disconnectWhenHidden = true
        waitForConnection("No reply")
        controls.shutdown {}
        waitForConnection("Stopped")
        assert(!controls.disconnected)
        print("PASS · opt-in on this Mac, menu reconnect during a DDC error and shutdown")
        print("PASS · recording and clearing a physical input shortcut in the editor")
        print("PASS · live actions, preview, errors, setup, deactivation, cancel and reopen during a switch")
        print("PASS · Dock presence on open, minimize, reopen, close and automatic dismissal")
    }
}
