import AppKit

enum DividerMode: String, CaseIterable {
    case off = "Off", test = "Test only", live = "Switch USB"
}

// Each Mac sees its picture as a whole macOS display. Portions of that
// edge adjoining another local screen must remain normal pointer crossings.
struct DividerEdge: Equatable {
    let side: DividerSide
    let bounds: CGRect
    let neighbors: [CGRect]

    func crossesToLocalDisplay(_ point: CGPoint) -> Bool {
        let x = side == .left ? bounds.maxX : bounds.minX - 1
        return neighbors.contains { $0.contains(CGPoint(x: x, y: point.y)) }
    }

    func hasHidingDock(_ preferences: [String: Any]) -> Bool {
        preferences["autohide"] as? Bool == true &&
            preferences["orientation"] as? String == (side == .left ? "right" : "left")
    }

    func dockEscape(from p: CGPoint, preferences: [String: Any]) -> CGPoint? {
        guard hasHidingDock(preferences),
              bounds.contains(p), !crossesToLocalDisplay(p) else { return nil }
        let tile = (preferences["tilesize"] as? NSNumber)?.doubleValue ?? 64
        let magnified = preferences["magnification"] as? Bool == true
        let large = (preferences["largesize"] as? NSNumber)?.doubleValue ?? 128
        let inset = max(72, max(tile, magnified ? large : 0) + 32)
        let x = side == .left ? bounds.maxX - 1 - inset : bounds.minX + inset
        guard side == .left ? p.x > x : p.x < x else { return nil }
        let target = CGPoint(x: x, y: p.y)
        return bounds.contains(target) ? target : nil
    }
}

// A USB service can be present for seconds before the pointer responds.
// Require both motion from this receiver and a nearby Quartz position change.
// The HID callback can arrive just before or after the cursor update.
struct MouseArrival {
    private var absentSince: Double?
    private var attachedAt: Double?
    private var previous: CGPoint?
    private var inputAt: Double?
    private var movedAt: Double?
    private var responded = false
    var waiting: Bool { attachedAt != nil }

    mutating func absent(at time: Double) {
        guard absentSince == nil else { return }
        self = MouseArrival()
        absentSince = time
    }

    mutating func attached(at time: Double, point: CGPoint) {
        let start = absentSince
        self = MouseArrival()
        // Suppress initial device enumeration and transient duplicates.
        guard let start, time - start >= 0.5 else { return }
        attachedAt = time
        previous = point
    }

    mutating func input(at time: Double, dx: Int, dy: Int) {
        guard let attachedAt, time >= attachedAt, dx != 0 || dy != 0 else { return }
        inputAt = time
    }

    mutating func poll(at time: Double, point: CGPoint, splitConfirmed: Bool) -> Bool {
        guard let attachedAt else { return false }
        guard time - attachedAt < 10 else { self = MouseArrival(); return false }
        if point != previous {
            movedAt = time
            previous = point
        }
        if let inputAt, let movedAt, abs(inputAt - movedAt) <= 0.1 { responded = true }
        guard responded, splitConfirmed else { return false }
        self = MouseArrival()
        return true
    }
}

// The USB removal callback can reach the main queue before the send
// completion. Consume the two signals once, in either order.
struct MouseDeparture {
    private var deadline: Double?

    mutating func sent(at time: Double) {
        deadline = time + 2
    }

    mutating func consume(detached: Bool, at time: Double) -> Bool {
        guard detached, let deadline else { return false }
        self.deadline = nil
        return time < deadline
    }
}

// Main-loop observer. A fresh DDC read may take several hundred milliseconds
// after recognition. Only safety checks can cancel the acknowledged push.
final class DividerMonitor {
    private let mouse = HubMouse()
    private var pointerHold: PointerHold?
    private var gesture = DividerGesture()
    private var route: VideoRoute?
    private var edge: DividerEdge?
    private var resetReason = ""
    private var departure = MouseDeparture()
    private var arrival = MouseArrival()
    private var arrivalTimer: Timer?
    private var chargingAt: CGPoint?
    private var screens: Geometry?
    private var lastPoll = 0.0
    private var mouseStatus = ""
    private var allowed = false
    private var notifications = [(NotificationCenter, NSObjectProtocol)]()
    var pushed: (VideoRoute, Double, DividerEdge, CGPoint) -> Void = { _, _, _, _ in }
    var progress: (DividerEdge, CGPoint, Double) -> Void = { _, _, _ in }
    var invalidated: () -> Void = {}
    var departed: () -> Void = {}
    var wantsArrival: () -> Bool = { false }
    var arrived: (DividerEdge, CGPoint) -> Void = { _, _ in }
    var report: (String) -> Void = { _ in }

    func start() {
        guard notifications.isEmpty else { return }
        func watch(_ center: NotificationCenter, _ names: [Notification.Name]) {
            for name in names {
                let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.invalidate()
                }
                notifications.append((center, token))
            }
        }
        watch(.default, [NSApplication.didChangeScreenParametersNotification])
        watch(NSWorkspace.shared.notificationCenter, [NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification])
        mouse.changed = { [weak self] status in
            guard let self else { return }
            self.releasePointer()
            self.finishDeparture()
            self.reset("The shared mouse connection changed.")
            self.receiverChanged()
            self.mouseStatus = status
            self.updateStatus()
        }
        mouse.input = { [weak self] in self?.sample(time: $0, dx: $1, dy: $2, blocked: $3) }
        refreshAccess()
    }

    func stop() {
        mouse.stop()
        for (center, token) in notifications { center.removeObserver(token) }
        notifications.removeAll()
        allowed = false
        invalidate()
    }

    deinit { stop() }

    func reset(_ reason: String = "The controls changed.") {
        releasePointer()
        clearGesture(reason)
    }

    private func clearGesture(_ reason: String) {
        if gesture.recognizedAt != nil { resetReason = reason }
        if let point = chargingAt, let edge { progress(edge, point, 0) }
        chargingAt = nil
        gesture.reset()
        departure = MouseDeparture()
    }

    // Start only for a live USB action, before presenting its recognition cue.
    // An unavailable filter must never prevent the normal USB switch.
    func prepareHandoff(freeze: Bool) -> Bool {
        pointerHold = nil
        guard freeze else { return true }
        guard gesture.recognizedAt != nil, edge != nil, mouse.attached else { return false }
        let hold = PointerHold()
        guard hold.begin(sender: mouse.movementSender) else { return false }
        pointerHold = hold
        return true
    }

    func releasePointer() {
        pointerHold?.stop()
    }

    private func invalidate(keepArrival: Bool = false) {
        reset("The Dell layout or desktop session changed.")
        if !keepArrival {
            route = nil
            stopArrival()
        }
        edge = nil
        screens = nil
        invalidated()
        updateStatus()
    }

    private func updateStatus() {
        if !allowed { report("Allow Input Monitoring for this copy of Duo.") }
        else if !mouse.attached { report(mouseStatus) }
        else if let edge {
            report("Push \(edge.side == .left ? "right" : "left") at the divider for ½ second.")
        } else { report("Waiting for equal split on this Mac.") }
    }

    // A grant can arrive while the controls stay open behind System Settings.
    // Recheck the same permission displayed in the controls.
    private func refreshAccess() {
        let granted = HubMouse.allowed
        if granted != allowed {
            reset("Mouse access changed.")
            stopArrival()
            allowed = granted
            if granted { mouse.start() }
            else { mouse.stop() }
        }
        if !granted { updateStatus() }
    }

    private func activeSession() -> Bool {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        return session[kCGSessionOnConsoleKey as String] as? Bool == true &&
            session["CGSSessionScreenIsLocked"] as? Bool != true && CGDisplayIsAsleep(CGMainDisplayID()) == 0
    }

    func observe(_ route: VideoRoute?, pair: Pair) {
        guard !notifications.isEmpty else { return }
        refreshAccess()
        let now = ProcessInfo.processInfo.systemUptime
        let fresh = now - lastPoll <= 5
        guard let route, let side = route.dividerSide(pair: pair), activeSession() else {
            // DDC can miss a poll during USB reconfiguration. Immediately
            // disable pushes, but let a confirmed split resume a pending arrival.
            if self.route != nil { invalidate(keepArrival: route == nil && fresh && activeSession()) }
            return
        }
        let sameSplit = self.route == route && fresh
        lastPoll = now
        if mouse.detached && sameSplit { arrival.absent(at: now) }
        guard !sameSplit || edge == nil else { return }
        invalidate(keepArrival: sameSplit)
        guard let geometry = try? MacScreens.read().geometry, geometry.kind == .split,
              let dell = geometry.screens.first(where: { $0.key.hasPrefix("Dell-") }),
              dell.value.rotation == 0 else { invalidate(); return }
        self.route = route
        screens = geometry
        edge = DividerEdge(side: side, bounds: dell.value.bounds,
                           neighbors: geometry.screens.filter { $0.key != dell.key }.map { $0.value.bounds })
        if mouse.detached { arrival.absent(at: now) }
        updateStatus()
    }

    private func stopArrival() {
        arrivalTimer?.invalidate()
        arrivalTimer = nil
        arrival = MouseArrival()
    }

    private func receiverChanged() {
        let now = ProcessInfo.processInfo.systemUptime
        guard route != nil, now - lastPoll <= 5, wantsArrival(), activeSession() else {
            stopArrival()
            return
        }
        if mouse.detached {
            stopArrival()
            arrival.absent(at: now)
            return
        }
        guard mouse.attached, NSEvent.pressedMouseButtons == 0,
              let point = CGEvent(source: nil)?.location else { stopArrival(); return }
        arrival.attached(at: now, point: point)
        guard arrival.waiting else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            self?.pollArrival()
        }
        arrivalTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func pollArrival() {
        let now = ProcessInfo.processInfo.systemUptime
        guard wantsArrival(), mouse.attached, NSEvent.pressedMouseButtons == 0,
              now - lastPoll <= 5, let point = CGEvent(source: nil)?.location else {
            stopArrival()
            return
        }
        let ready = arrival.poll(at: now, point: point, splitConfirmed: edge != nil)
        if !arrival.waiting { stopArrival() }
        if ready, let edge, activeSession(), HubMouse.allowed { arrived(edge, point) }
    }

    private func sample(time: Double, dx: Int, dy: Int, blocked: Bool) {
        // Vertical movement can announce a return but never grows, cancels
        // or otherwise changes the horizontal push detector.
        if dy != 0 && !arrival.waiting { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard !blocked, NSEvent.pressedMouseButtons == 0 else {
            if arrival.waiting { stopArrival() }
            reset("A mouse button was pressed.")
            return
        }
        // Showing the cue can delay delivery of already queued motion.
        // Discard old deltas without revoking the recognized push.
        guard abs(now - time) <= 0.12, now - lastPoll <= 5 else { return }
        if arrival.waiting { arrival.input(at: time, dx: dx, dy: dy) }
        guard dy == 0, let edge, let route else { return }
        guard let point = CGEvent(source: nil)?.location, edge.bounds.contains(point),
              !edge.crossesToLocalDisplay(point) else {
            reset("The pointer left the shared part of the Dell.")
            return
        }
        if gesture.sample(time: time, dx: dx, point: point, bounds: edge.bounds,
                          side: edge.side, blocked: false) {
            chargingAt = nil
            if activeSession() { pushed(route, time, edge, point) }
        } else if gesture.progress > 0 || chargingAt != nil {
            chargingAt = gesture.progress > 0 ? point : nil
            progress(edge, point, gesture.progress)
        }
    }

    func cancellationReason(_ time: Double) -> String? {
        guard gesture.recognizedAt == time else {
            return gesture.recognizedAt == nil ? resetReason : "A newer push replaced this one."
        }
        guard ProcessInfo.processInfo.systemUptime - time < 2 else { return "The monitor check took too long." }
        guard activeSession() else { return "The desktop session is inactive." }
        guard mouse.attached, HubMouse.allowed else { return "The shared mouse is unavailable." }
        guard let edge, let screens, (try? MacScreens.read().geometry) == screens else {
            return "The screen arrangement changed."
        }
        guard NSEvent.pressedMouseButtons == 0 else { return "A mouse button is down." }
        guard let point = CGEvent(source: nil)?.location, edge.bounds.contains(point),
              !edge.crossesToLocalDisplay(point) else { return "The pointer left the shared part of the Dell." }
        return nil
    }

    // Park the outgoing cursor only after a successful automatic command AND
    // receiver removal. This also clears the Dock before the return trip.
    func switchSent(on route: VideoRoute) {
        guard self.route == route, edge != nil else { reset(); return }
        // Sending and disconnecting are separate events. Keep the filter
        // until removal (or its original deadline), even after the send.
        clearGesture("The USB switch was sent.")
        departure.sent(at: ProcessInfo.processInfo.systemUptime)
        finishDeparture()
    }

    private func finishDeparture() {
        guard departure.consume(detached: mouse.detached, at: ProcessInfo.processInfo.systemUptime),
              activeSession(), HubMouse.allowed else { return }
        departed()
        // Another pointer may have taken over during the hold. Leave it
        // alone, even if the trackpad happened to move it over the Dock.
        if let pointerHold, pointerHold.passed > 0 { return }
        guard let edge, let screens, (try? MacScreens.read().geometry) == screens,
              let prefs = UserDefaults.standard.persistentDomain(forName: "com.apple.dock"),
              let point = CGEvent(source: nil)?.location,
              let target = edge.dockEscape(from: point, preferences: prefs),
              dockVisible(at: point), NSEvent.pressedMouseButtons == 0,
              CGEvent(source: nil)?.location == point else { return }
        // Warping alone doesn't deliver a movement event to the Dock.
        // Use existing Accessibility permission only. Never prompt mid-switch.
        if CGPreflightPostEventAccess(),
           let event = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved,
                               mouseCursorPosition: target, mouseButton: .left) {
            event.setIntegerValueField(.mouseEventDeltaX, value: Int64(target.x - point.x))
            event.post(tap: .cghidEventTap)
        } else {
            CGWarpMouseCursorPosition(target)
        }
    }

    private func dockVisible(at point: CGPoint) -> Bool {
        let windows = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as? [[String: Any]]
        return windows?.contains { window in
            guard window[kCGWindowOwnerName as String] as? String == "Dock",
                  window[kCGWindowLayer as String] as? Int32 == CGWindowLevelForKey(.dockWindow),
                  let data = window[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: data) else { return false }
            return bounds.contains(point)
        } == true
    }
}
