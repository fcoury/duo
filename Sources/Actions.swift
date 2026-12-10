import Foundation

struct Pair: Equatable {
    let left, right: Port
    func other(_ port: Port) -> Port? {
        if port == left { return right }
        if port == right { return left }
        return nil
    }
}

enum Action: Hashable, CaseIterable {
    case split, left, right, toggle
    case input(Port)
    static let allCases: [Action] = [.split, .left, .right, .toggle] + Port.allCases.map(Action.input)

    var fixedInput: Port? {
        if case .input(let port) = self { return port }
        return nil
    }

    func title(_ pair: Pair) -> String {
        switch self {
        case .split: return "Show both Macs"
        case .left: return "Full screen · " + pair.left.name
        case .right: return "Full screen · " + pair.right.name
        case .toggle: return "Switch keyboard & mouse"
        case .input(let port): return "Full screen · " + port.name
        }
    }
}

// Only these commands can reach the send path. Never write the E7 assignment map.
enum Command: Equatable {
    case layout(Bool), input(Port), secondary(UInt16), swap, usb
    var wire: (UInt8, UInt16) {
        switch self {
        case .layout(let split): return (0xe9, split ? 0x24 : 0)
        case .input(let port): return (0x60, port.rawValue)
        case .secondary(let word): return (0xe8, word)
        case .swap: return (0xe5, 0xf010)
        case .usb: return (0xe7, 0xff00)
        }
    }
    var description: String { String(format: "%02X ← %04X", wire.0, wire.1) }
    var label: String {
        switch self {
        case .layout(let split): return split ? "Equal split" : "Exit split"
        case .input(let port): return "Select " + port.name
        case .secondary(let word): return "Right pane " + (Port(rawValue: word & 31)?.name ?? "?")
        case .swap: return "Swap pictures"
        case .usb: return "Move USB to the other Mac"
        }
    }
    var frame: [UInt8] {
        Packet.frame([3, wire.0, UInt8(wire.1 >> 8), UInt8(truncatingIfNeeded: wire.1)])
    }

    // Predict the result for previews. Live operations always re-read the panel.
    func applying(to s: State) -> State {
        var result = s
        switch self {
        case .layout(let both): result.layout = both ? 0x24 : 0
        case .input(let port): result.input = (s.input & 0xff00) | port.rawValue
        case .secondary(let packed): result.panes = packed
        case .swap:
            result.input = (s.input & 0xff00) | (s.panes & 31)
            result.panes = (s.panes & ~31) | (s.input & 31)
        case .usb: break
        }
        return result
    }

    func confirmed(before: State, after: State) -> Bool {
        let expected = applying(to: before)
        guard expected.layout == after.layout else { return false }
        switch self {
        case .layout: return true // Dell may also recall different pane sources.
        case .input: return expected.main == after.main
        case .secondary, .swap: return expected.main == after.main && expected.sub == after.sub
        case .usb: return false // E7 reads the association, never the active host.
        }
    }
}

extension Action {
    // Compute one step at a time. Keep both pictures alive through a swap.
    func next(_ s: State, _ pair: Pair) throws -> Command? {
        guard pair.left != pair.right else { throw Problem("Choose two different inputs.") }
        guard let main = s.main, let local = s.arrival else {
            throw Problem("The Dell reported an unknown input. Check the cable and refresh.")
        }
        guard s.layout == 0 || s.layout == 0x24 else {
            throw Problem("Use the Dell menu to exit other PIP/PBP layouts first.")
        }
        guard fixedInput != nil || pair.other(local) != nil else {
            throw Problem("Select this Mac’s input in Setup.")
        }
        switch self {
        case .split:
            guard let other = pair.other(main) else {
                if s.layout == 0 { return .input(pair.left) }
                throw Problem("Select the current input in Setup before changing the split.")
            }
            if s.layout == 0 { return .layout(true) }
            if s.sub != other { return .secondary((s.panes & ~31) | other.rawValue) }
            return main == pair.left ? nil : .swap
        case .left, .right, .input:
            let target = fixedInput ?? (self == .left ? pair.left : pair.right)
            if s.layout == 0 { return main == target ? nil : .input(target) }
            if main == target { return .layout(false) }
            if s.sub == target { return .swap }
            // Leave PBP before selecting a third host to preserve the pane sources.
            if fixedInput != nil { return .layout(false) }
            throw Problem("Show both configured Macs before expanding the second picture.")
        case .toggle:
            guard let other = pair.other(main), s.layout == 0x24, s.sub == other else {
                throw Problem("Show both configured Macs before switching USB.")
            }
            return .usb
        }
    }

    func preview(_ state: State, _ pair: Pair) throws -> [Command] {
        var commands = [Command]()
        var s = state
        while let step = try next(s, pair) {
            guard commands.count < 4 else { throw Problem("No stable layout.") }
            commands.append(step)
            if step == .usb { break }
            s = step.applying(to: s)
        }
        return commands
    }
}

protocol DisplayLink {
    func snapshot() throws -> State
    func send(_ command: Command) throws
}

struct Outcome {
    let state: State
    let note: String
    let sent: [Command]
}

func perform(_ action: Action, pair: Pair, on display: DisplayLink, live: Bool,
             wait: (TimeInterval) -> Void = Thread.sleep, beforeVideo: (State) -> Void = { _ in },
             trace: (String) -> Void = { _ in }) throws -> Outcome {
    var state = try display.snapshot()
    trace(state.report)
    if !live {
        let plan = try action.preview(state, pair)
        for step in plan { trace("Preview " + step.description) }
        let frames = plan.map(\.label).joined(separator: " → ")
        return Outcome(state: state, note: plan.isEmpty ? "Already selected." : "Preview only\n" + frames, sent: [])
    }
    var sent = [Command]()
    while let step = try action.next(state, pair) {
        guard sent.count < 4, !sent.contains(step) else {
            throw Problem("The display changed unexpectedly. Check the picture and refresh.")
        }
        trace(step.description)
        if sent.isEmpty && step != .usb { beforeVideo(state) }
        try display.send(step)
        sent.append(step)
        if step == .usb {
            return Outcome(state: state, note: "USB switch sent once. Check which Mac receives input.", sent: sent)
        }
        // A layout change can interrupt DDC and even replace the display service.
        // Retry only reads. A timed-out Set may still have reached the monitor.
        var verified: State?
        for _ in 0..<6 {
            wait(0.65)
            if let after = try? display.snapshot() {
                trace(after.report)
                if step.confirmed(before: state, after: after) { verified = after; break }
            }
        }
        guard let after = verified else {
            throw Problem("Sent " + step.description + " but could not confirm it. Check the picture on both Macs. No retry.")
        }
        state = after
    }
    return Outcome(state: state, note: sent.isEmpty ? "Already selected." : "Layout confirmed by the Dell.", sent: sent)
}

final class Practice: DisplayLink {
    var value = State(input: 0x1919, layout: 0, panes: 0x6733, usb: 0x140)
    var owner = Port.thunderbolt
    func snapshot() -> State { value }
    func send(_ command: Command) {
        value = command.applying(to: value)
        if command == .usb {
            owner = (owner == value.main ? value.sub : value.main) ?? owner
        } else if value.layout == 0 {
            owner = value.main ?? owner
        }
    }
}
