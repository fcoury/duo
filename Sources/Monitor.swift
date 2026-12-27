import Foundation

// Keep the serial across video renegotiation. The EDID timing blocks can change
// in PBP. Without a serial, require the entire original base block to match.
func identity(_ bytes: [UInt8]) -> [UInt8] {
    for i in stride(from: 54, through: 108, by: 18) {
        if bytes[i..<i+5].elementsEqual([0,0,0,0xff,0]) {
            let serial = Array(bytes[(i+5)..<(i+18)])
            if serial.contains(where: { $0 > 32 && $0 != 48 }) { return serial }
        }
    }
    return bytes
}

final class Monitor: DisplayLink {
    private var link = Link()
    private var target: [UInt8]?

    private func reconnect() throws {
        closeLink(&link)
        switch findDell(&link) {
        case 1: break
        case 0: throw Problem("Dell not found. Wake the display and check the direct video cable.")
        case -1: throw Problem("macOS display services are unavailable.")
        default: throw Problem("Multiple Dell connections found. Leave only one U5226KW connected to this Mac.")
        }
        let current = identity(withUnsafeBytes(of: link.edid) { Array($0) })
        if let target, current != target {
            closeLink(&link)
            throw Problem("Dell identity changed. Refresh before continuing.")
        }
        target = current
    }
    deinit { closeLink(&link) }

    private func read(_ reg: Register) throws -> UInt16 {
        let bytes = Packet.get(reg)
        for _ in 0..<3 {
            var reply = [UInt8](repeating: 0, count: 12)
            if exchange(&link, bytes, Int32(bytes.count), &reply, 12) == 0,
               let value = Packet.decode(reply, for: reg) { return value }
        }
        throw Problem("No valid reply for " + reg.hex + ". Enable DDC/CI on the Dell and check the cable.")
    }

    private func readRoute() throws -> VideoRoute {
        return try VideoRoute(input: read(.input), layout: read(.layout))
    }

    func route() throws -> VideoRoute {
        try reconnect()
        return try readRoute()
    }

    // Only needed when a hook must distinguish the secondary input from a hidden Mac.
    func secondaryInput() throws -> Port? {
        Port(rawValue: try read(.panes) & 31)
    }

    private func readState() throws -> State {
        let video = try readRoute()
        return try State(input: video.input, layout: video.layout, panes: read(.panes), usb: read(.usb))
    }

    func snapshot() throws -> State {
        try reconnect()
        do { return try readState() }
        catch {
            // A competing poll can interrupt the four-register snapshot.
            // Start over on a fresh link to the same Dell, before any write.
            Thread.sleep(forTimeInterval: 0.2)
            try reconnect()
            return try readState()
        }
    }

    func send(_ command: Command) throws {
        let frame = command.frame
        guard exchange(&link, frame, Int32(frame.count), nil, 0) == 0 else {
            throw Problem("Could not send " + command.description + " reliably. Check the monitor before retrying.")
        }
    }
}
