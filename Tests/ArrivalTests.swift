import CoreGraphics

func arrivalTests() {
    let idle = CGPoint(x: 100, y: -200)
    let moved = CGPoint(x: 100, y: -203)
    var arrival = MouseArrival()
    var departure = MouseDeparture()
    // No cue on startup, a short enumeration glitch or an unrequested removal.
    arrival.attached(at: 0, point: idle)
    assert(!arrival.waiting)
    arrival.absent(at: 0.1)
    arrival.attached(at: 0.2, point: idle)
    assert(!arrival.waiting)
    assert(!departure.consume(detached: true, at: 0))

    // Replay the four observed transfers. Alternate whether HID motion or
    // Quartz position arrives first, including the slow response at 6.69s.
    for (lost, attached, motion) in [(0.36, 2.23, 2.36), (0.77, 2.76, 6.69),
                                    (0.50, 2.39, 3.22), (0.47, 2.59, 2.64)] {
        let removedFirst = motion > 3
        if removedFirst { assert(!departure.consume(detached: true, at: lost)) }
        departure.sent(at: lost)
        assert(departure.consume(detached: removedFirst, at: lost) == removedFirst)
        assert(departure.consume(detached: true, at: lost + 0.01) == !removedFirst)
        assert(!departure.consume(detached: true, at: lost + 0.02))

        arrival.absent(at: 0)
        arrival.absent(at: attached - 0.1)
        arrival.attached(at: attached, point: idle)
        assert(arrival.waiting)
        assert(!arrival.poll(at: motion - 0.02, point: idle, splitConfirmed: true))
        if removedFirst {
            arrival.input(at: motion, dx: 0, dy: -3)
            assert(!arrival.poll(at: motion, point: idle, splitConfirmed: true))
        } else {
            assert(!arrival.poll(at: motion, point: moved, splitConfirmed: true))
            arrival.input(at: motion + 0.005, dx: 3, dy: 0)
        }
        assert(arrival.poll(at: motion + 0.02, point: moved, splitConfirmed: true))
        assert(!arrival.poll(at: motion + 0.04, point: idle, splitConfirmed: true))
    }

    // Trackpad-only movement, stale HID values and pinned motion are insufficient.
    departure.sent(at: 1)
    assert(!departure.consume(detached: true, at: 3))
    arrival.absent(at: 0)
    arrival.attached(at: 1, point: idle)
    arrival.input(at: 0.95, dx: 3, dy: 0)
    arrival.input(at: 1, dx: 0, dy: 0)
    assert(!arrival.poll(at: 1.01, point: moved, splitConfirmed: true))
    arrival.input(at: 2, dx: 1, dy: 0)
    assert(!arrival.poll(at: 2.01, point: moved, splitConfirmed: true))
    assert(!arrival.poll(at: 2.02, point: idle, splitConfirmed: false))
    assert(arrival.poll(at: 4, point: idle, splitConfirmed: true))

    arrival.absent(at: 5)
    arrival.attached(at: 6, point: idle)
    arrival.input(at: 16, dx: 0, dy: 1)
    assert(!arrival.poll(at: 16, point: moved, splitConfirmed: true))
    assert(!arrival.waiting)
    print("PASS · one departure, confirmed mouse movement on return, transient reads and expiry")
}
