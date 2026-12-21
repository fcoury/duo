import CoreGraphics

enum DividerSide: Equatable { case left, right }

// Quartz cursor positions and display bounds use global logical coordinates.
// maxX is outside the display, so its last whole point is maxX - 1.
private func dividerDistance(_ point: CGPoint, bounds: CGRect, side: DividerSide) -> CGFloat {
    side == .left ? bounds.maxX - 1 - point.x : point.x - bounds.minX
}

func atDivider(_ point: CGPoint, bounds: CGRect, side: DividerSide) -> Bool {
    bounds.contains(point) && dividerDistance(point, bounds: bounds, side: side) <= 1
}

struct DividerGesture {
    private var armed = false
    private var push: (start: Double, last: Double)?
    private(set) var recognizedAt: Double?
    static let duration = 0.5
    static let maxGap = 0.12

    var progress: Double {
        guard let push else { return 0 }
        return min(1, (push.last - push.start) / Self.duration)
    }

    mutating func reset() {
        armed = false
        push = nil
        recognizedAt = nil
    }

    // time is monotonic seconds, dx is relative mouse motion even when the
    // cursor is pinned. Only another outward sample can complete the push.
    mutating func sample(time: Double, dx: Int, point: CGPoint, bounds: CGRect,
                         side: DividerSide, blocked: Bool) -> Bool {
        guard !blocked, time.isFinite, bounds.contains(point) else {
            reset()
            return false
        }
        guard atDivider(point, bounds: bounds, side: side) else {
            push = nil
            if dx != 0 && dividerDistance(point, bounds: bounds, side: side) >= 24 {
                armed = true
            }
            return false
        }
        guard armed, dx != 0 else { return false }
        guard side == .left ? dx > 0 : dx < 0 else {
            push = nil
            return false
        }
        // Allow one rounding step at the inclusive time boundaries.
        guard let previous = push, time >= previous.last, time <= (previous.last + Self.maxGap).nextUp else {
            push = (time, time)
            return false
        }
        push = (previous.start, time)
        guard time.nextUp >= previous.start + Self.duration else { return false }
        reset()
        // Releasing pressure, including a small reversal, is expected after
        // the cue. It must not undo this push during the monitor read.
        recognizedAt = time
        return true
    }
}
