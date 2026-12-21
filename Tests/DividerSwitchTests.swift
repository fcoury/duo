func dividerSwitchTests() throws {
    let pair = Pair(left: .thunderbolt, right: .dp1)
    let d = Fake()
    let split = State(input: 0x1919, layout: 0x24, panes: 0x672f, usb: 0x2140)

    func run(_ route: VideoRoute, live: Bool = true, action: Action = .toggle) throws -> Outcome {
        try perform(action, pair: pair, on: d, live: live,
                    automatic: DividerRequest(route: route, cancellationReason: { nil }),
                    wait: { _ in fatalError("USB should not wait for confirmation") },
                    beforeVideo: { _ in fatalError("Automatic switch touched video") })
    }

    // Physical side follows the current pictures, including a swap on the Dell.
    for pictures in [split, Command.swap.applying(to: split)] {
        for local in [pair.left, pair.right] {
            d.state = pictures
            d.state.input = (pictures.input & 0xff) | (local.rawValue << 8)
            let before = d.state
            let side: DividerSide = local == before.main ? .left : .right
            assert(before.route.dividerSide(pair: pair) == side)
            let result = try run(before.route)
            assert(result.sent == [.usb] && d.commands == [.usb] && d.state == before)
            d.commands = []
        }
    }

    d.state = split
    rejects { try run(split.route, live: false) }
    for action in Action.allCases where action != .toggle {
        rejects { try run(split.route, action: action) }
    }
    assert(split.route.dividerSide(pair: Pair(left: pair.left, right: pair.left)) == nil)
    for layout: UInt16 in [0, 0x21, 0x22, 0x29] {
        d.state.layout = layout
        assert(d.state.route.dividerSide(pair: pair) == nil)
        rejects { try run(d.state.route) }
    }
    d.state = split
    for input: UInt16 in [0x1900, 0x0019, 0x1911, 0x1119] {
        d.state.input = input
        assert(d.state.route.dividerSide(pair: pair) == nil)
        rejects { try run(d.state.route) }
    }

    // Reject a changed picture order, local port, or secondary input.
    d.state = Command.swap.applying(to: split)
    rejects { try run(split.route) }
    d.state = split
    d.state.input = 0x0f19
    rejects { try run(split.route) }
    d.state = split
    d.state.panes = 0x6733
    rejects { try run(split.route) }

    // Invalidate after the snapshot but before the write.
    d.state = split
    var current = true
    do {
        _ = try perform(.toggle, pair: pair, on: d, live: true,
                        automatic: DividerRequest(route: split.route, cancellationReason: { current ? nil : "Mouse removed." }),
                        trace: { assert($0 != Command.usb.description); current = false })
        fatalError("Sent a stale divider request")
    } catch {
        assert(error.localizedDescription.contains("Mouse removed."))
    }
    d.blocked = true
    rejects { try run(split.route) }
    assert(d.commands.isEmpty)
    d.blocked = false
    d.failedSend = true
    rejects { try run(split.route) }
    assert(d.commands == [.usb])
    print("PASS · divider side, split-only USB, stale gestures, changed inputs and no retries")
}
