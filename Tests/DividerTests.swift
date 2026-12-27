import CoreGraphics
import Foundation

func dividerTests() {
    // Only a positively identified movement from the current receiver
    // may be filtered. Timeouts are checked even before timer delivery.
    let receiver: UInt64 = 0x10003aab8
    let trackpad: UInt64 = 0x10000102b
    assert(PointerHoldWindow(sender: nil, now: 0) == nil)
    assert(PointerHoldWindow(sender: 0, now: 0) == nil)
    let freeze = PointerHoldWindow(sender: receiver, now: 20)!
    for time in [20.0, 20.5, 21.999] {
        assert(freeze.suppress(.mouseMoved, sender: receiver, now: time))
        assert(!freeze.suppress(.mouseMoved, sender: trackpad, now: time))
        assert(!freeze.suppress(.mouseMoved, sender: nil, now: time))
        assert(!freeze.suppress(.mouseMoved, sender: 0, now: time))
        for type in [CGEventType.leftMouseDown, .leftMouseUp, .rightMouseDown,
                     .otherMouseDown, .leftMouseDragged, .scrollWheel, .keyDown] {
            assert(!freeze.suppress(type, sender: receiver, now: time))
        }
    }
    assert(!freeze.suppress(.mouseMoved, sender: receiver, now: 22))
    assert(!freeze.suppress(.mouseMoved, sender: receiver, now: 30))
    let reconnected = PointerHoldWindow(sender: receiver + 1, now: 31)!
    assert(!reconnected.suppress(.mouseMoved, sender: receiver, now: 31))
    assert(reconnected.suppress(.mouseMoved, sender: receiver + 1, now: 31))
    print("PASS · receiver-only movement freeze, trackpad isolation, missing IDs, reconnect and timeout")
    let suite = "local.duo.feedback.tests.\(UUID().uuidString)"
    let prefs = UserDefaults(suiteName: suite)!
    defer { prefs.removePersistentDomain(forName: suite) }
    assert(FeedbackSettings(prefs) == FeedbackSettings(visual: .chevron, sound: .tick, arrival: false))
    prefs.set(false, forKey: "playTick")
    prefs.set(false, forKey: "showChevron")
    assert(!FeedbackSettings(prefs).enabled)
    for visual in FeedbackSettings.Visual.allCases {
        for sound in FeedbackSettings.Sound.allCases {
            let choice = FeedbackSettings(visual: visual, sound: sound, arrival: true)
            choice.save(prefs)
            assert(FeedbackSettings(prefs) == choice)
            assert(choice.hasPortal == (visual == .portal || sound == .portal))
        }
    }
    let bounds = CGRect(x: -1536, y: -200, width: 1536, height: 1280)
    for side in [DividerSide.left, .right] {
        let outward = side == .left ? 1 : -1
        let edge = side == .left ? bounds.maxX - 1 : bounds.minX
        let neighbor = CGRect(x: side == .left ? bounds.maxX : bounds.minX - 600,
                              y: bounds.midY, width: 600, height: 640)
        let divider = DividerEdge(side: side, bounds: bounds, neighbors: [neighbor])
        assert(!divider.crossesToLocalDisplay(CGPoint(x: edge, y: bounds.minY)))
        assert(divider.crossesToLocalDisplay(CGPoint(x: edge, y: bounds.midY)))
        var prefs: [String: Any] = ["autohide": true, "orientation": side == .left ? "right" : "left", "tilesize": 35]
        let corner = CGPoint(x: edge, y: bounds.minY)
        let inside = CGPoint(x: edge - CGFloat(outward) * 72, y: corner.y)
        assert(divider.dockEscape(from: corner, preferences: prefs) == inside)
        assert(divider.dockEscape(from: CGPoint(x: edge - CGFloat(outward) * 8, y: corner.y),
                                  preferences: prefs) == inside)
        assert(divider.dockEscape(from: inside, preferences: prefs) == nil)
        assert(divider.dockEscape(from: CGPoint(x: edge, y: bounds.midY), preferences: prefs) == nil)
        prefs["magnification"] = true
        prefs["largesize"] = 120
        assert(divider.dockEscape(from: corner, preferences: prefs)?.x == edge - CGFloat(outward) * 152)
        prefs["autohide"] = false
        assert(divider.dockEscape(from: corner, preferences: prefs) == nil)
        prefs["autohide"] = true
        prefs["orientation"] = side == .left ? "left" : "right"
        assert(divider.dockEscape(from: corner, preferences: prefs) == nil)
        prefs["orientation"] = "bottom"
        assert(divider.dockEscape(from: corner, preferences: prefs) == nil)

        for y in [bounds.minY, bounds.midY, bounds.maxY - 1] {
            let frame = feedbackFrame(edge: divider, point: CGPoint(x: edge, y: y), mainHeight: 1000)
            assert(frame.midX == (side == .left ? bounds.maxX - 128 : bounds.minX + 128))
            assert(bounds.minY <= 1000 - frame.maxY && 1000 - frame.minY <= bounds.maxY)
            if y == bounds.midY { assert(1000 - frame.midY == y) }
            for arrival in [true, false] {
                let p = CGPoint(x: edge, y: y)
                let placement = PortalPlacement(bounds: bounds, side: side, point: p, mainHeight: 1000, arrival: arrival)
                assert(placement.frame.minX >= bounds.minX && placement.frame.maxX <= bounds.maxX)
                assert(placement.frame.minY >= 1000 - bounds.maxY && placement.frame.maxY <= 1000 - bounds.minY)
                assert(placement.frame.minY + placement.center.y == 1000 - p.y)
                assert(placement.frame.minX + placement.center.x == (arrival ? edge : (side == .left ? bounds.maxX : bounds.minX)))
            }
        }
        var gesture = DividerGesture()
        var ms = 0
        func check(_ expected: Bool = false, inset: CGFloat = 0, y: CGFloat = 400,
                   motion: Int = 1, elapsed: Int = 100, blocked: Bool = false) {
            ms += elapsed
            let point = CGPoint(x: edge - CGFloat(outward) * inset, y: y)
            let fired = gesture.sample(time: Double(ms) / 1000, dx: outward * motion,
                                       point: point, bounds: bounds, side: side, blocked: blocked)
            assert(fired == expected, "Unexpected divider result at \(ms) ms on \(side)")
        }

        // A cursor already parked here on arrival cannot toggle back.
        for _ in 0..<8 { check() }
        check(inset: 24)
        check(y: bounds.minY)
        for step in 1...4 {
            check(y: bounds.midY)
            assert(abs(gesture.progress - Double(step) / 5) < 0.001)
        }
        check(y: bounds.maxY - 1, elapsed: 99)
        check(true, y: bounds.maxY - 1, elapsed: 1)
        let acknowledged = gesture.recognizedAt
        assert(gesture.progress == 0)
        assert(acknowledged == Double(ms) / 1000)
        check(motion: -1)
        check(inset: 23, motion: -1)
        assert(gesture.recognizedAt == acknowledged)
        for _ in 0..<8 { check() }

        // A flick followed by rest or vertical movement never counts as a push.
        check(inset: 24, motion: -1)
        check(motion: 1000)
        for _ in 0..<6 { check(motion: 0) }
        for _ in 0..<5 { check() }
        check(elapsed: 121)
        for _ in 0..<4 { check() }
        check(motion: -1)
        for _ in 0..<5 { check() }
        check(inset: 3)
        for _ in 0..<5 { check() }
        check(true)

        // Dragging, leaving the Dell and explicit invalidation all disarm.
        check(inset: 100)
        for _ in 0..<5 { check() }
        check(blocked: true)
        assert(gesture.recognizedAt == nil)
        for _ in 0..<8 { check() }
        check(inset: 100)
        check(y: bounds.maxY)
        for _ in 0..<8 { check() }
        check(inset: 100)
        gesture.reset()
        check(inset: 100, motion: 0)
        for _ in 0..<8 { check() }

        // The opposite edge is never the divider. Small gaps are fine.
        for _ in 0..<8 { check(inset: bounds.width - 1, motion: -1) }
        check()
        for _ in 0..<4 { check(elapsed: 120) }
        check(true, elapsed: 30)
    }
    print("PASS · sustained divider pushes, cancellations and rearming on both sides")
    print("PASS · Dock clearance and chevron placement on both sides")
    print("PASS · portal placement, progress, legacy preferences and independent visual/audio settings")
}
