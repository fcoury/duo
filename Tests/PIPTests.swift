import Foundation

func testPIP() throws {
    let pair = Pair(left: .dp1, right: .thunderbolt)
    let d = Fake()
    d.state = State(input: 0x190f, layout: 0, panes: 0x6739, usb: 0x2140)
    rejects { try d.run(.swap, true, pair) }
    rejects { try d.run(.toggle, true, pair) }
    let preview = try d.run(.pip, false, pair)
    assert(preview.sent.isEmpty && d.commands.isEmpty && preview.note.contains("PIP"))

    // A recalled source can reverse the order or bring back a stale inset.
    // The desired primary must still be the DP input we started with.
    d.recalledMain = .thunderbolt
    d.recall = 0x2ab3
    d.droppedReads = 2
    try d.run(.pip, true, pair)
    assert(d.commands == [.layout(.pipSmall), .secondary(0x2aaf), .swap])
    assert(d.state.main == .dp1 && d.state.sub == .thunderbolt && d.state.usb == 0x2140)
    assert(d.state.panes == 0x2ab9 && d.state.arrival == .thunderbolt)
    d.recalledMain = nil
    d.recall = nil

    for size in [PictureLayout.pipSmall, .pipLarge] {
        d.state.layout = size.rawValue
        let original = d.state
        let again = try d.run(.pip, true, pair)
        assert(again.sent.isEmpty && d.state == original)
        assert(d.state.summary.contains("DisplayPort 1 main") && d.state.summary.contains("Thunderbolt inset"))
        for _ in 0..<2 {
            let before = d.state
            let usb = try perform(.toggle, pair: pair, on: d, live: true, wait: { _ in fatalError() },
                                  beforeVideo: { _ in fatalError("USB caused desktop capture") })
            assert(usb.sent == [.usb] && before == d.state)
            let steps = try Action.swap.preview(before, pair)
            assert(steps == [.swap] && d.state == before)
            let swap = try d.run(.swap, true, pair)
            assert(swap.sent == steps && d.state.mode == size && d.state.main == before.sub && d.state.sub == before.main)
        }
        assert(d.state == original)
        let expanded = try d.run(.right, true, pair)
        assert(expanded.sent == [.swap, .layout(.full)] && d.state.main == .thunderbolt)
        d.state = original
    }

    d.commands = []
    d.droppedReads = 7
    try d.run(.swap, true, pair)
    assert(d.commands == [.swap] && d.state.main == .thunderbolt && d.state.sub == .dp1)
    d.commands = []
    d.state.panes = 0x6713
    rejects { try d.run(.toggle, true, pair) }
    rejects { try d.run(.swap, true, pair) }
    d.state.input = 0x1911
    rejects { try d.run(.pip, true, pair) }
    d.state.layout = 0x29
    for action in [Action.pip, .swap, .toggle, .split, .right] { rejects { try d.run(action, true, pair) } }
    assert(d.commands.isEmpty)

    d.state = State(input: 0x1919, layout: 0x24, panes: 0x672f, usb: 0x2140)
    d.recalledMain = .hdmi1
    rejects { try d.run(.pip, true, pair) }
    assert(d.commands == [.layout(.pipSmall)])
    d.state = State(input: 0x1919, layout: 0x21, panes: 0x672f, usb: 0x2140)
    d.commands = []
    d.failedSend = true
    rejects { try d.run(.toggle, true, pair) }
    assert(d.commands == [.usb])
    d.commands = []
    d.failedSend = false
    d.ignored = true
    rejects { try d.run(.swap, true, pair) }
    assert(d.commands == [.swap])
    print("PASS · PIP sizes, original main, recalled inputs, guarded swap, USB-only commands and no retries")
}
