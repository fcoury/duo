import AppKit
import Carbon

func testInputShortcuts() throws {
    var bindings = Shortcuts()
    assert(bindings[.input(.thunderbolt)]?.label == "⌃⌥⌘T")
    assert(bindings[.input(.dp1)]?.label == "⌃⌥⌘D")
    assert(bindings[.input(.hdmi1)] == nil)
    assert(bindings[.pip]?.label == "⌃⌥⌘P" && bindings[.swap] == nil)
    assert(bindings.menuActions.contains(.swap) && !bindings.menuActions.contains(.input(.hdmi1)))
    let defaults = UserDefaults(suiteName: "local.dell-duo.test.\(UUID())")!
    defer { defaults.removeObject(forKey: "inputShortcuts") }
    // The same persisted format was used before P was reserved for PIP.
    struct Legacy: Encodable { let inputs: [UInt16: Shortcut] }
    let old = Legacy(inputs: [Port.hdmi2.rawValue: bindings[.pip]!])
    defaults.set(try PropertyListEncoder().encode(old), forKey: "inputShortcuts")
    var migrated = Shortcuts.read(defaults)
    assert(migrated[.pip] == nil && migrated.pipConflict == .hdmi2)
    assert(migrated[.input(.hdmi2)] == bindings[.pip] && migrated.menuActions.contains(.pip))
    try migrated.assign(nil, to: .hdmi2)
    assert(migrated[.pip] == bindings[.pip] && migrated.pipConflict == nil)
    for action in [Action.left, .pip, .input(.dp1)] {
        do {
            try bindings.assign(bindings[action], to: .hdmi1)
            fatalError("Duplicate shortcut was accepted")
        } catch {}
        assert(bindings[.input(.hdmi1)] == nil)
    }
    try bindings.assign(nil, to: .dp1)
    try bindings.assign(.standard(kVK_ANSI_D, "D"), to: .hdmi1)
    try bindings.save(defaults)
    assert(Shortcuts.read(defaults) == bindings)
    for port in Port.allCases { try bindings.assign(nil, to: port) }
    try bindings.save(defaults)
    assert(Shortcuts.read(defaults) == bindings && bindings[.left] != nil)

    var cases = 0
    for left in Port.allCases {
        for right in Port.allCases where left != right {
            let pair = Pair(left: left, right: right)
            for host in [left, right] {
                for active in [left, right] {
                    for target in Port.allCases {
                        for layout in PictureLayout.allCases {
                            let d = Fake()
                            d.state.input = host.rawValue << 8 | active.rawValue
                            d.state.layout = layout.rawValue
                            d.state.panes = (d.state.panes & ~31) | pair.other(active)!.rawValue
                            let before = d.state
                            let action = Action.input(target)
                            let steps = try action.preview(before, pair)
                            try d.run(action, false, pair)
                            assert(d.state == before && d.commands.isEmpty)
                            try d.run(action, true, pair)
                            assert(d.state.main == target && d.state.layout == 0)
                            assert(d.commands == steps && !d.commands.contains(.usb))
                            let again = try d.run(action, true, pair)
                            assert(again.sent.isEmpty)
                            try d.run(.split, true, pair)
                            assert(d.state.main == left && d.state.sub == right && d.state.layout == 0x24)
                            cases += 1
                        }
                    }
                }
            }
        }
    }
    let d = Fake()
    d.state.input = 0x1111 // A third host can select a known input outside its split pair.
    try d.run(.input(.hdmi2))
    assert(d.commands == [.input(.hdmi2)])
    d.state.layout = 0x41
    rejects { try d.run(.input(.dp1)) }
    print("PASS · shortcut conflicts, persistence and \(cases) direct input and split round trips")
}
