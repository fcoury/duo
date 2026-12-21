import Foundation

enum DesktopKind: String, Codable {
    case full, split
    var label: String { self == .split ? "Split" : "Full screen" }

    // A PIP main picture advertises the same 6144 × 2560 modes as full
    // screen. Only a matching monitor layout and macOS timing may use a profile.
    static func confirmed(by route: VideoRoute) -> DesktopKind? {
        guard route.main != nil, route.arrival != nil else { return nil }
        switch route.mode {
        case .full: return .full
        case .split: return .split
        default: return nil
        }
    }
}

struct Resolution: Codable, Equatable {
    let width, height, pixelsWide, pixelsHigh: Int
    let milliHz: Int

    func matches(_ other: Resolution) -> Bool {
        width == other.width && height == other.height &&
        pixelsWide == other.pixelsWide && pixelsHigh == other.pixelsHigh &&
        abs(Double(milliHz) - Double(other.milliHz)) < 10
    }
}

struct ScreenLayout: Codable, Equatable {
    let mode: Resolution
    let x, y: Int32
    let rotation: Double
    var bounds: CGRect { CGRect(x: Int(x), y: Int(y), width: mode.width, height: mode.height) }
}

struct Geometry: Codable, Equatable {
    let kind: DesktopKind
    let screens: [String: ScreenLayout]

    // Stable across mode changes and CGDisplayID renumbering. A different set
    // of connected screens gets its own profiles (including lid-open/closed).
    var key: String { ([kind.rawValue] + screens.keys.sorted()).joined(separator: "/") }

    func matches(_ other: Geometry) -> Bool {
        key == other.key && screens.allSatisfy { key, screen in
            guard let peer = other.screens[key] else { return false }
            return screen.x == peer.x && screen.y == peer.y &&
                screen.rotation == peer.rotation && screen.mode.matches(peer.mode)
        }
    }
}

struct WindowKey: Codable, Hashable {
    let pid: Int32
    let launched: Date
    let number: UInt32
}

struct Layout: Codable, Equatable {
    let geometry: Geometry
    var windows: [WindowKey: CGRect]
}

struct Layouts: Codable {
    private(set) var profiles = [String: Layout]()

    mutating func save(_ snapshot: Layout, running: (WindowKey) -> Bool) -> Bool {
        let key = snapshot.geometry.key
        let old = profiles[key]
        var next = snapshot
        // Retain minimized windows or windows on other Spaces while geometry
        // remains valid. Never use an old app instance's window numbers.
        if let old, old.geometry.matches(snapshot.geometry) {
            for (id, frame) in old.windows where next.windows[id] == nil && running(id) {
                next.windows[id] = frame
            }
        }
        guard next != old else { return false }
        profiles[key] = next
        return true
    }
}

// Resolve a transition before recording anything under the destination key.
// A missing screen or a transient mode must never replace a good profile.
struct LayoutWatch {
    enum Decision: Equatable { case wait, learn, restore }
    private(set) var current: String?
    private var candidate: Geometry?
    private var since = 0.0
    private(set) var interrupted = false
    private var protected = false

    mutating func observe(_ geometry: Geometry?, now: Double, saved: Bool) -> Decision {
        if geometry != candidate {
            candidate = geometry
            since = now
        }
        guard let geometry else {
            if current != nil { interrupted = true }
            return .wait
        }
        if let current, current != geometry.key { interrupted = true }
        guard now - since >= 3 else { return .wait }
        if interrupted {
            interrupted = false
            protected = false
            current = geometry.key
            if saved { return .restore }
        }
        current = geometry.key
        return protected ? .wait : .learn
    }

    mutating func leaving() {
        interrupted = true
        candidate = nil
    }

    mutating func settled(_ geometry: Geometry, now: Double, protect: Bool) {
        current = geometry.key
        candidate = geometry
        since = now
        interrupted = false
        protected = protect
    }

    func canCapture(_ geometry: Geometry) -> Bool {
        !interrupted && !protected && (current == nil || geometry.key == current)
    }
}

extension CGRect {
    func near(_ other: CGRect?) -> Bool {
        guard let other else { return false }
        return abs(minX - other.minX) <= 2 && abs(minY - other.minY) <= 2 &&
            abs(width - other.width) <= 2 && abs(height - other.height) <= 2
    }
}

extension Layout {
    func targets(in visible: [WindowKey: CGRect]) -> [WindowKey: CGRect] {
        windows.filter { id, rect in
            guard let actual = visible[id], !rect.near(actual),
                  !rect.isEmpty, rect.width < 32768, rect.height < 32768 else { return false }
            return geometry.screens.values.contains { screen in
                let overlap = screen.bounds.intersection(rect)
                return overlap.width >= 32 && overlap.height >= 16
            }
        }
    }
}
