import Foundation

func testEventHooks() throws {
    func sample(_ input: UInt16, _ layout: UInt16 = 0, _ secondary: Port? = nil) -> DisplaySample? {
        DisplaySample.read(VideoRoute(input: input, layout: layout), secondary: secondary, present: true)
    }
    let local = sample(0x1919)!
    let remote = sample(0x190f)!
    let absent = DisplaySample.read(nil, secondary: nil, present: false)!
    assert(local.event == .active && remote.event == .inactive && absent.event == .inactive)
    assert(DisplaySample.read(nil, secondary: nil, present: true) == nil)
    assert(DisplaySample.read(local.route, secondary: nil, present: nil) == nil)
    assert(sample(0x0019) == nil && sample(0x1919, 0xff) == nil)
    for layout in [UInt16(0x24), 0x21, 0x22] {
        assert(sample(0x1919, layout)?.event == .active)
        assert(sample(0x190f, layout, .thunderbolt)?.event == .active)
        assert(sample(0x190f, layout, .hdmi1)?.event == .inactive)
        assert(sample(0x190f, layout) == nil)
    }
    var events = DisplayTransitions()
    let inputs: [DisplaySample?] = [local, nil, local, local, local, remote, local, nil,
                                   sample(0x1919, 0x24), local, remote, remote, absent,
                                   local, nil, local, local, absent, absent]
    let fired = inputs.compactMap { events.observe($0)?.event }
    assert(fired == [.active, .inactive, .active, .inactive])
    print("PASS · display visibility, secondary input, unplug, unknown readings and stable transitions")

    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let hooks = EventHooks(root: root, timeout: 0.5)
    let folder = hooks.folder(.active)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    func script(_ name: String, _ body: String, mode: Int = 0o700) throws {
        let file = folder.appendingPathComponent(name)
        try ("#!/bin/sh\n" + body).write(to: file, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: file.path)
    }
    try script("30 finish", "echo done >> log")
    try script("20 slow", "sleep 5; echo late >> log")
    try script("10 start", "echo \"$DUO_EVENT/$DUO_INPUT/$DUO_LAYOUT\" >> log; exit 7")
    try script(".hidden", "exit 1")
    try script("notes", "exit 1", mode: 0o600)
    let empty = hooks.run(remote)
    assert(empty.contains("No scripts"), empty)
    let result = hooks.run(local)
    assert(result == "dell-active · 10 start exited 7, 20 slow timed out", result)
    let output = try String(contentsOf: folder.appendingPathComponent("log"), encoding: .utf8)
    assert(output == "dell-active/Thunderbolt/Full screen\ndone\n")
    print("PASS · ordered executable scripts, environment, failure isolation and timeout")
}
