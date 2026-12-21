import AppKit

// Charge is the fraction of the half-second push. Other times are seconds
// since the corresponding event, independent of display refresh rate.
enum PortalPhase {
    case charge(Double)
    case open(Double)
    case depart(Double)
    case arrive(Double)
    case still(Bool) // true for arrival
}

final class PortalView: NSView {
    var phase: PortalPhase = .charge(0) { didSet { needsDisplay = true } }
    var side: DividerSide = .right { didSet { needsDisplay = true } }
    var centerPoint: CGPoint = .zero { didSet { needsDisplay = true } }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.clear(dirtyRect)
        context.clip(to: bounds)
        context.translateBy(x: centerPoint.x, y: centerPoint.y)
        // Positive X runs inward from the divider on either Mac.
        if side == .left { context.scaleBy(x: -1, y: 1) }
        context.setShouldAntialias(true)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        let portal = PortalDrawing(context: context, left: side == .left)
        switch phase {
        case .charge(let fraction):
            let progress = min(1, max(0, fraction))
            portal.edge(charge: progress, time: (progress - 1) * 0.5)
        case .open(let t):
            portal.edge(charge: 1, time: t)
        case .depart(let t):
            portal.edge(charge: 1, time: 0.5 + t, collapse: t)
        case .arrive(let t):
            portal.arrival(t)
        case .still(let arrival):
            portal.still(arrival: arrival)
        }
    }
}

private struct PortalDrawing {
    let context: CGContext
    let left: Bool

    // Stable seeds make the streaks travel instead of flickering between frames.
    private static let sparks = (0..<88).map { i in
        func seed(_ k: Int) -> Double {
            let v = sin(Double(113 * i + 43 * k)) * 3571.3
            return v - floor(v)
        }
        return (angle: seed(1), distance: seed(2), speed: seed(3), offset: seed(4))
    }

    private func color(_ alpha: Double, white: Double = 0) -> CGColor {
        let c = 1 - white
        return CGColor(red: 1 - c * (left ? 0.60 : 0.25),
                       green: 1 - c * (left ? 0.03 : 0.34),
                       blue: 1 - c * (left ? 0.13 : 0), alpha: alpha)
    }

    private func glow(_ alpha: Double) {
        context.setShadow(offset: .zero, blur: 10, color: color(alpha))
    }

    private func stroke(_ width: Double, _ alpha: Double, white: Double = 0) {
        context.setLineWidth(width)
        context.setStrokeColor(color(alpha, white: white))
        context.strokePath()
    }

    private func smooth(_ x: Double) -> Double {
        let t = min(1, max(0, x))
        return t * t * (3 - 2 * t)
    }

    private func chevron(x: Double, alpha: Double) {
        for outline in [true, false] {
            context.move(to: CGPoint(x: x + 11, y: -13))
            context.addLine(to: CGPoint(x: x, y: 0))
            context.addLine(to: CGPoint(x: x + 11, y: 13))
            context.setLineWidth(outline ? 7 : 4)
            context.setStrokeColor(CGColor(gray: outline ? 0.05 : 1, alpha: alpha * (outline ? 0.6 : 1)))
            context.strokePath()
        }
    }

    private func ring(radius: Double, width: Double, alpha: Double) {
        let circle = CGRect(x: -radius, y: -radius, width: 2 * radius, height: 2 * radius)
        context.setStrokeColor(CGColor(gray: 0.08, alpha: alpha * 0.4))
        context.setLineWidth(width + 2)
        context.strokeEllipse(in: circle)
        context.setStrokeColor(color(alpha, white: 0.6))
        context.setLineWidth(width)
        context.strokeEllipse(in: circle)
    }

    func still(arrival: Bool) {
        glow(0.9)
        if arrival { ring(radius: 30, width: 3, alpha: 1) }
        else { chevron(x: 88, alpha: 1) }
    }

    func edge(charge: Double, time: Double, collapse: Double? = nil) {
        let age = collapse ?? 0
        let intensity = charge * (1 - smooth((age - 0.12) / 1.64))
        guard intensity > 0 else { return }
        let folded = smooth(age / 0.255)
        let burst = time >= 0 && collapse == nil ? exp(-8 * time) : 0
        let flash = burst + 0.6 * exp(-pow((age - 0.115) / 0.09, 2)) * (collapse == nil ? 0 : 1)
        let radius = (14 + 68 * pow(charge, 1.4) + 30 * burst) * (1 - folded)
        let spine = 1.15 * radius + (24 + 7 * cos(7 * age)) * folded

        // A translucent dark backing keeps the edge visible on white desktops.
        context.setLineWidth(9 + 9 * flash)
        context.setStrokeColor(CGColor(gray: 0.07, alpha: 0.38 * intensity))
        context.move(to: CGPoint(x: 2, y: -spine))
        context.addLine(to: CGPoint(x: 2, y: spine))
        context.strokePath()
        glow(intensity)
        if radius > 1 {
            field(radius: radius, time: time, strength: charge * (1 - folded), burst: burst)
        }
        context.move(to: CGPoint(x: 2, y: -spine))
        context.addLine(to: CGPoint(x: 2, y: spine))
        stroke(4 + flash * 2, intensity, white: 0.8)
        if flash > 0.01 {
            context.move(to: .zero)
            context.addLine(to: CGPoint(x: 86 * flash, y: 0))
            stroke(2, flash, white: 0.8)
        }
        if age > 0.1 {
            let z = 11 + 136 * (1 - exp(-3 * (age - 0.1)))
            for y in [-z, z] {
                context.move(to: CGPoint(x: 2, y: y))
                context.addLine(to: CGPoint(x: 2, y: y * 0.86))
            }
            stroke(2, exp(-4 * (age - 0.1)) * intensity)
        }
        if time >= 0 && time < 0.43 {
            for delay in [0.0, 0.06] where time >= delay {
                let p = smooth((time - delay) / 0.37)
                chevron(x: 105 - 69 * p, alpha: 1 - p)
            }
        }
    }

    private func field(radius: Double, time: Double, strength: Double, burst: Double) {
        // Batch the filaments and the moving particles into one stroke each.
        for k in 0..<6 {
            let phase = Double(k) * .pi / 3 + time * 4
            context.move(to: CGPoint(x: 1, y: -radius))
            for j in 1...48 {
                let z = Double(j) / 24 - 1
                let amplitude = radius * (0.28 + 0.38 * strength + 0.22 * burst)
                let twist = 0.58 + 0.38 * cos(phase + 4.3 * z + time * 1.9)
                let x = amplitude * twist * pow(max(0, cos(z * .pi / 2)), 0.74)
                context.addLine(to: CGPoint(x: 1 + x, y: z * radius))
            }
        }
        stroke(1.35, 0.65 * strength)
        for k in [0.0, 1.0, 2.0] {
            let w = radius * (0.12 + 0.07 * k + 0.22 * burst)
            let h = radius * (1 - 0.09 * k)
            context.move(to: CGPoint(x: 1, y: -h))
            context.addCurve(to: CGPoint(x: 1, y: h), control1: CGPoint(x: 1 + 1.33 * w, y: -h),
                             control2: CGPoint(x: 1 + 1.33 * w, y: h))
            stroke(2 - 0.3 * k, (1 - 0.25 * k) * strength, white: 0.75 - 0.28 * k)
        }
        for seed in Self.sparks.prefix(Int(strength * Double(Self.sparks.count))) {
            let cycles = seed.angle + time * (0.85 + seed.speed * 0.68)
            let p = 1 - (cycles - floor(cycles))
            let x = radius * p * p * (0.35 + 1.1 * seed.distance)
            let y = radius * (seed.offset - 0.5) * 2.6 * pow(p, 0.75)
            let length = radius * (0.07 + 0.12 * burst) * sin(.pi * p)
            context.move(to: CGPoint(x: x, y: y))
            context.addLine(to: CGPoint(x: x + length, y: y * (1.03 + 0.11 * burst)))
        }
        stroke(1.5, 0.85 * strength, white: 0.62)
    }

    func arrival(_ time: Double) {
        guard time >= 0 && time < 0.75 else { return }
        glow(0.95)
        for k in [0.0, 1.0, 2.0] {
            let p = (time - 0.045 * k) / 0.52
            guard p >= 0, p < 1 else { continue }
            let r = 12 + 86 * (1 - pow(1 - p, 3)) * (1 - 0.17 * k)
            ring(radius: r, width: 3.4 - 2 * p, alpha: 1 - pow(p, 0.55))
        }
        for seed in Self.sparks.prefix(48) {
            let p = (time - 0.04 * seed.speed) / (0.35 + 0.33 * seed.offset)
            guard p >= 0, p < 1 else { continue }
            let theta = seed.angle * 2 * .pi
            let r = 10 + (49 + 80 * seed.distance) * (1 - pow(1 - p, 3))
            let inner = max(8, r - 19 * pow(1 - p, 2))
            context.move(to: CGPoint(x: inner * cos(theta), y: inner * sin(theta)))
            context.addLine(to: CGPoint(x: r * cos(theta), y: r * sin(theta)))
        }
        stroke(1.7, pow(1 - time / 0.75, 1.6), white: 0.68)
    }
}
