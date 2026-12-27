import AppKit
import SwiftUI

// Substituted for the DDC driver in the test-panel build.
final class Monitor: DisplayLink {
    static let panel = Practice()
    func snapshot() -> State { Self.panel.snapshot() }
    func route() throws -> VideoRoute { snapshot().route }
    func send(_ command: Command) { Self.panel.send(command) }
}

// Simulate a hidden input with DDC unavailable. Manual recovery is local.
final class DisplayWatcher {
    var report: (String, Bool) -> Void = { _, _ in }
    var disconnected = false
    var usage: ((DisplaySample?) -> Void)?

    func observeRoutes(on queue: DispatchQueue, _ observer: ((VideoRoute?) -> Void)?) {
        dispatchPrecondition(condition: .onQueue(queue))
        assert(observer == nil)
    }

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
        UserDefaults.standard.setVolatileDomain(["left": 25, "right": 15, "remember": false, "eventScripts": false, "live": false, "dividerMode": "Off"],
                                                forName: UserDefaults.argumentDomain)
        let key = "disconnectWhenHidden"
        let previous = UserDefaults.standard.object(forKey: key)
        UserDefaults.standard.removeObject(forKey: key)
        defer { UserDefaults.standard.set(previous, forKey: key) }
        let desktop = Desktop()
        let controls = desktop.controls
        assert(!controls.live && !controls.remember && !controls.disconnectWhenHidden)
        assert(controls.dividerMode == .off && controls.testPushes == 0)
        let oldFreeze = UserDefaults.standard.object(forKey: "freezeMouse")
        defer { UserDefaults.standard.set(oldFreeze, forKey: "freezeMouse") }
        controls.freezeMouse = true
        assert(Controls().freezeMouse)
        controls.freezeMouse = false
        assert(!Controls().freezeMouse)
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
        let bounds = CGDisplayBounds(CGMainDisplayID())
        let edge = DividerEdge(side: .right, bounds: bounds, neighbors: [])
        let point = CGPoint(x: bounds.minX, y: bounds.midY)
        var cursor = point
        let feedback = DividerFeedback(cursorPosition: { cursor })
        let primaryHeight = NSScreen.screens[0].frame.maxY
        let keyWindow = app.keyWindow
        feedback.recognize(edge: edge, point: point,
                           settings: FeedbackSettings(visual: .chevron, sound: .off, arrival: false), simulate: false)
        let cue = app.windows.first { $0.isVisible && $0.ignoresMouseEvents && $0.level == .popUpMenu }!
        assert(app.keyWindow === keyWindow && !cue.isKeyWindow && cue.styleMask.contains(.nonactivatingPanel))
        cursor.y += 80
        RunLoop.main.run(until: Date().addingTimeInterval(0.10))
        assert(abs(cue.frame.midY - (primaryHeight - cursor.y)) < 1)
        RunLoop.main.run(until: Date().addingTimeInterval(0.8))
        assert(!cue.isVisible && window.isVisible)
        let portal = FeedbackSettings(visual: .portal, sound: .off, arrival: true)
        func runFrames(_ seconds: Double) {
            RunLoop.main.run(until: Date().addingTimeInterval(seconds))
        }
        func checkAnchor(_ expected: CGPoint, line: UInt = #line) {
            let view = cue.contentView as! PortalView
            let screenPoint = cue.convertPoint(toScreen: view.convert(view.centerPoint, to: nil))
            let actual = CGPoint(x: screenPoint.x, y: primaryHeight - screenPoint.y)
            assert(cue.isVisible && abs(actual.x - expected.x) < 1 && abs(actual.y - expected.y) < 1,
                   "Expected \(expected), got \(actual) at \(line)")
        }
        feedback.charge(edge: edge, point: point, progress: 0.6)
        cursor.y = 30
        runFrames(0.06)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            assert(cue.isVisible && cue.contentView is PortalView)
            checkAnchor(cursor)
        }
        runFrames(0.2)
        assert(!cue.isVisible)
        feedback.recognize(edge: edge, point: point, settings: portal, simulate: false)
        checkAnchor(cursor)
        cursor = CGPoint(x: 12, y: bounds.maxY - 42)
        runFrames(0.06)
        checkAnchor(CGPoint(x: bounds.minX, y: cursor.y))
        assert(cue.isVisible && app.keyWindow === keyWindow && cue.ignoresMouseEvents)
        let effect = cue.contentView as! PortalView
        cursor = point
        feedback.depart()
        cursor = CGPoint(x: bounds.midX, y: bounds.midY - 123)
        runFrames(0.1)
        if !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            guard case .depart = effect.phase else { fatalError("No departure") }
            checkAnchor(point)
        }
        feedback.arrive(edge: edge, point: point, settings: portal)
        checkAnchor(cursor)
        for p in [CGPoint(x: bounds.maxX - 2, y: 1), CGPoint(x: 8, y: bounds.maxY - 2),
                  CGPoint(x: 254.5, y: 200.25)] {
            cursor = p
            runFrames(0.06)
            checkAnchor(p)
        }
        if let other = NSScreen.screens.dropFirst().first {
            cursor = CGPoint(x: other.frame.midX, y: primaryHeight - other.frame.maxY)
            runFrames(0.06)
            checkAnchor(cursor)
        }
        assert(cue.isVisible && !cue.isKeyWindow && app.keyWindow === keyWindow)
        runFrames(0.85)
        assert(!cue.isVisible)
        feedback.recognize(edge: edge, point: point,
                           settings: FeedbackSettings(visual: .off, sound: .off, arrival: false), simulate: true)
        assert(!cue.isVisible)
        feedback.preview(edge: edge, point: point, settings: portal)
        cursor = CGPoint(x: 28, y: 80)
        runFrames(0.62)
        checkAnchor(point)
        feedback.hide()
        runFrames(0.6)
        assert(!cue.isVisible)
        print("PASS · live Y tracking, departure anchor and moving arrival ring across displays")
        print("PASS · portal cancels, releases, departs, arrives and previews without changing focus")
        print("PASS · transient gesture cue leaves focus and clicks alone")
        waitForConnection("Off")
        func checkFit() {
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            let host = window.contentViewController as! NSHostingController<Panel>
            let ideal = host.sizeThatFits(in: NSSize(width: 1024, height: 768))
            let actual = window.contentLayoutRect.size
            assert(abs(actual.width - ideal.width) <= 1 && abs(actual.height - ideal.height) <= 1,
                   "Window content \(actual) does not fit \(ideal)")
            assert(window.frame.width <= 1024 && window.frame.height <= 738)
            func hasScroller(_ view: NSView) -> Bool {
                if let scroll = view as? NSScrollView, scroll.hasVerticalScroller || scroll.hasHorizontalScroller {
                    return true
                }
                return view.subviews.contains(where: hasScroller)
            }
            assert(!hasScroller(host.view))
        }
        checkFit()
        let initialHeight = window.frame.height
        let initialMessage = controls.message
        controls.message = Array(repeating: "Diagnostic line", count: 9).joined(separator: "\n")
        checkFit()
        assert(window.frame.height > initialHeight)
        window.close()
        controls.message = initialMessage
        desktop.present()
        checkFit()
        assert(window.frame.height == initialHeight)
        print("PASS · full controls fit without scrolling on open, status changes and reopen")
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
        controls.run(.pip)
        settled()
        assert(window.isVisible && controls.message.contains("PIP") && Monitor.panel.value.mode == .full)
        checkDock(.regular)

        let event = Notification(name: NSApplication.didResignActiveNotification)
        desktop.applicationDidResignActive(event)
        checkDock(.regular)
        assert(!window.hidesOnDeactivate && window.isVisible)

        controls.editingShortcuts = true
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        assert(window.attachedSheet != nil)
        controls.record(.hdmi2)
        desktop.applicationDidResignActive(event)
        assert(controls.recording == nil && window.attachedSheet != nil)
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
        desktop.menuNeedsUpdate(menu)
        let pip = menu.item(withTitle: "Picture in Picture")!
        menu.performActionForItem(at: menu.index(of: pip))
        settled()
        assert(!window.isVisible && Monitor.panel.value.mode == .pipSmall)
        assert(Monitor.panel.value.main == .thunderbolt && Monitor.panel.value.sub == .dp1)
        desktop.present()
        desktop.menuNeedsUpdate(menu)
        let swap = menu.item(withTitle: "Swap PIP pictures")!
        menu.performActionForItem(at: menu.index(of: swap))
        settled()
        assert(!window.isVisible && Monitor.panel.value.main == .dp1 && Monitor.panel.value.sub == .thunderbolt)
        assert(Monitor.panel.value.mode == .pipSmall && Monitor.panel.owner == .thunderbolt)
        desktop.present()
        controls.run(.split)
        settled()
        assert(!window.isVisible && Monitor.panel.value.layout == 0x24)
        checkDock(.accessory)
        // A background push uses the same command queue as the shortcut.
        // It must neither dismiss the panel nor bypass the USB cooldown.
        desktop.present()
        let before = Monitor.panel.value
        let owner = Monitor.panel.owner
        let push = DividerRequest(route: before.route, cancellationReason: { nil })
        controls.run(.toggle, automatic: push)
        settled()
        assert(!controls.failed && window.isVisible && Monitor.panel.owner != owner)
        controls.run(.toggle, automatic: push)
        settled()
        assert(Monitor.panel.owner != owner && Monitor.panel.value == before)
        Thread.sleep(forTimeInterval: 2.1)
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
        checkDock(.regular)
        assert(window.isVisible)
        window.close()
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
        controls.run(.pip)
        settled()
        desktop.present()
        controls.run(.toggle)
        settled()
        assert(!controls.failed && !window.isVisible && Monitor.panel.owner == .dp1 && Monitor.panel.value.mode == .pipSmall)
        checkDock(.accessory)
        assert(desktop.item.menu != nil)
        controls.disconnectWhenHidden = true
        waitForConnection("No reply")
        controls.shutdown {}
        waitForConnection("Stopped")
        assert(!controls.disconnected)
        print("PASS · opt-in on this Mac, menu reconnect during a DDC error and shutdown")
        print("PASS · PIP preview, menu entry, picture swap, USB and return to split")
        print("PASS · automatic USB command preserves the panel and pictures and obeys the cooldown")
        print("PASS · recording and clearing a physical input shortcut in the editor")
        print("PASS · live actions, preview, errors, setup, deactivation, cancel and reopen during a switch")
        print("PASS · Dock presence on open, deactivation, minimize, reopen, close and automatic dismissal")
    }
}
