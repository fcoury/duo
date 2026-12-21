import Foundation

private final class TestDisplay: DisplayConnection {
    let id = DellDisplayID(model: 0x439f, serial: 42)
    var active = true
    var backup = true
    var ready = true
    var changes = [Bool]()
    func hasBackup() -> Bool { backup }
    func isActive(_ target: DellDisplayID) -> Bool { target == id && active }
    func disconnect() throws -> DellDisplayID {
        guard backup else { throw Problem("No backup") }
        assert(active)
        changes.append(false)
        active = false
        return id
    }
    func reconnect(_ target: DellDisplayID) throws -> Bool {
        assert(target == id)
        guard ready else { return false }
        changes.append(true)
        active = true
        return true
    }
}

func testDisplayWatcher() {
    let queue = DispatchQueue(label: "test.watcher")
    // Drive the same ticks deterministically, without letting a real timer fire.
    queue.sync {
        let tb = VideoRoute(input: 0x0f19, layout: 0)
        let dp = VideoRoute(input: 0x0f0f, layout: 0)
        let split = VideoRoute(input: 0x0f19, layout: 0x24)
        let small = VideoRoute(input: 0x0f19, layout: 0x21)
        let large = VideoRoute(input: 0x0f0f, layout: 0x22)
        var picture: VideoRoute? = tb
        let display = TestDisplay()
        var reads = 0
        let watcher = DisplayWatcher(display: display) {
            reads += 1
            guard let picture else { throw Problem("DDC unavailable") }
            return picture
        }
        func poll(_ route: VideoRoute?, _ count: Int = 1) {
            picture = route
            for _ in 0..<count { watcher.tick() }
        }
        watcher.setEnabled(false, on: queue)
        poll(tb, 3)
        assert(reads == 0 && display.changes.isEmpty)
        var samples = [VideoRoute?]()
        watcher.observeRoutes(on: queue) { samples.append($0) }
        poll(tb, 2)
        poll(small)
        poll(nil)
        watcher.tick(asleep: true)
        assert(reads == 4 && samples == [tb, tb, small, nil] && display.changes.isEmpty)
        watcher.setEnabled(true, on: queue)
        poll(large)
        assert(reads == 5 && samples.count == 5 && samples.last == large)
        watcher.observeRoutes(on: queue, nil)
        poll(tb)
        poll(nil)
        poll(tb)
        poll(VideoRoute(input: 0x0f11, layout: 0))
        poll(VideoRoute(input: 0x0019, layout: 0), 2)
        poll(VideoRoute(input: 0x0fff, layout: 0), 2)
        poll(VideoRoute(input: 0x0f19, layout: 0x41), 2)
        poll(split, 2)
        assert(display.changes.isEmpty)

        poll(tb, 3)
        poll(nil, 2)
        assert(display.changes == [false] && watcher.disconnected)
        poll(dp)
        assert(display.changes == [false, true] && !watcher.disconnected)
        poll(tb, 2)
        poll(split)
        assert(display.changes == [false, true, false, true])
        for pip in [small, large] {
            poll(tb, 2)
            assert(!display.active)
            poll(pip)
            assert(display.active && !watcher.disconnected)
            poll(tb, 2)
            watcher.reconnect()
            poll(tb, 3)
            assert(display.active)
            poll(pip)
            poll(tb, 2)
            assert(!display.active) // A visible PIP ends the manual override.
            poll(pip)
            assert(display.active)
        }
        poll(tb, 2)
        picture = nil
        let before = reads
        display.ready = false
        watcher.reconnect()
        assert(watcher.disconnected)
        display.ready = true
        watcher.tick()
        assert(reads == before && !watcher.disconnected)
        poll(tb, 3)
        poll(nil)
        poll(tb, 2)
        assert(display.active)
        poll(dp)
        poll(tb, 2)
        assert(!display.active)
        display.backup = false
        watcher.tick(asleep: true)
        assert(display.active)
        poll(tb, 3)
        assert(display.active)
        display.backup = true
        poll(tb, 2)
        assert(!display.active)
        poll(nil, 4)
        poll(tb, 3)
        assert(display.active)
        poll(dp)
        poll(tb, 2)
        display.ready = false
        watcher.setEnabled(false, on: queue)
        assert(watcher.disconnected)
        display.ready = true
        watcher.tick()
        assert(display.active && !watcher.disconnected)
        watcher.setEnabled(true, on: queue)
        poll(VideoRoute(input: 0x190f, layout: 0), 2)
        assert(!display.active)
        watcher.shutdown()
        assert(display.active && !watcher.disconnected)
        let stoppedAt = reads
        poll(tb, 2)
        assert(stoppedAt == reads)
    }
    print("PASS · opt-in, direct return, split, unknown inputs, read loss, manual override, last screen and shutdown")
    print("PASS · one route read for both features, PIP reconnect and manual override reset")
}
