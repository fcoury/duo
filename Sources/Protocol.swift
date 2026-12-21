import Foundation

struct Problem: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Port: UInt16, CaseIterable {
    case thunderbolt = 0x19, dp1 = 0x0f, dp2 = 0x13, hdmi1 = 0x11, hdmi2 = 0x12
    var name: String {
        switch self {
        case .thunderbolt: return "Thunderbolt"
        case .dp1: return "DisplayPort 1"
        case .dp2: return "DisplayPort 2"
        case .hdmi1: return "HDMI 1"
        case .hdmi2: return "HDMI 2"
        }
    }
}

enum Register: UInt8, CaseIterable {
    case input = 0x60, layout = 0xe9, panes = 0xe8, usb = 0xe7
    var hex: String { String(format: "%02X", rawValue) }
}

// E9 advertises other layouts too. Keep unknown values in diagnostics, but
// only plan commands for layouts whose main and secondary inputs we understand.
enum PictureLayout: UInt16, CaseIterable {
    case full = 0, pipSmall = 0x21, pipLarge = 0x22, split = 0x24

    var isPIP: Bool { self == .pipSmall || self == .pipLarge }
    var label: String {
        switch self {
        case .full: return "Full screen"
        case .split: return "Equal split"
        case .pipSmall: return "Small PIP"
        case .pipLarge: return "Large PIP"
        }
    }
}

enum Packet {
    static func frame(_ payload: [UInt8]) -> [UInt8] {
        let body = [0x80 | UInt8(payload.count)] + payload
        return body + [body.reduce(0x6e ^ 0x51, ^)]
    }
    static func get(_ reg: Register) -> [UInt8] { frame([1, reg.rawValue]) }

    static func decode(_ r: [UInt8], for reg: Register) -> UInt16? {
        guard r.count >= 11, r[0] == 0x6e, r[1] == 0x88, r[2] == 2,
              r[3] == 0, r[4] == reg.rawValue, r.prefix(11).reduce(0x50, ^) == 0 else { return nil }
        return UInt16(r[8]) << 8 | UInt16(r[9])
    }
}

// The two registers needed to tell if another Mac has the whole panel.
// The USB mapping and saved secondary input don't affect this decision.
struct VideoRoute: Equatable {
    let input, layout: UInt16
    var mode: PictureLayout? { PictureLayout(rawValue: layout) }
    var main: Port? { Port(rawValue: input & 0xff) }
    var arrival: Port? { Port(rawValue: input >> 8) }

    var hidden: Bool {
        mode == .full && main != nil && arrival != nil && main != arrival
    }
}

struct State: Equatable {
    var input, layout, panes, usb: UInt16
    var route: VideoRoute { VideoRoute(input: input, layout: layout) }
    var mode: PictureLayout? { route.mode }
    var main: Port? { route.main }
    var arrival: Port? { route.arrival }
    var sub: Port? { Port(rawValue: panes & 31) }
    var summary: String {
        let primary = main?.name ?? "Unknown"
        guard let mode else { return String(format: "Other layout (0x%02X)", layout) }
        let secondary = sub?.name ?? "Unknown"
        switch mode {
        case .full: return "Full screen · " + primary
        case .split: return primary + "  |  " + secondary
        case .pipSmall, .pipLarge: return "\(mode.label) · \(primary) main · \(secondary) inset"
        }
    }
    var report: String {
        "DELL U5226KW · " + summary + "\nLocal connection: " + (arrival?.name ?? "unknown") +
        String(format: "\n60=%04X  E9=%04X  E8=%04X  E7=%04X", input, layout, panes, usb)
    }
}
