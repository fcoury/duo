import Foundation

struct Pair: Equatable {
    let left, right: Port
    func other(_ port: Port) -> Port? {
        if port == left { return right }
        if port == right { return left }
        return nil
    }
}

extension VideoRoute {
    // In equal split the Dell's main picture is on the left, even if the
    // pictures were swapped outside Duo. Check the secondary input at send time.
    func dividerSide(pair: Pair) -> DividerSide? {
        guard mode == .split, pair.left != pair.right,
              let main, let other = pair.other(main), let arrival else { return nil }
        if arrival == main { return .left }
        if arrival == other { return .right }
        return nil
    }
}

struct DividerRequest {
    let route: VideoRoute
    let cancellationReason: () -> String?
}

enum Action: Hashable, CaseIterable {
    case split, pip, swap, left, right, toggle
    case input(Port)
    static let allCases: [Action] = [.split, .pip, .swap, .left, .right, .toggle] + Port.allCases.map(Action.input)

    var fixedInput: Port? {
        if case .input(let port) = self { return port }
        return nil
    }

    func title(_ pair: Pair) -> String {
        switch self {
        case .split: return "Equal split"
        case .pip: return "Picture in Picture"
        case .swap: return "Swap PIP pictures"
        case .left: return "Full screen · " + pair.left.name
        case .right: return "Full screen · " + pair.right.name
        case .toggle: return "Switch keyboard & mouse"
        case .input(let port): return "Full screen · " + port.name
        }
    }
}

// Only these commands can reach the send path. Never write the E7 assignment map.
enum Command: Equatable {
    case layout(PictureLayout), input(Port), secondary(UInt16), swap, usb
    var wire: (UInt8, UInt16) {
        switch self {
        case .layout(let mode): return (0xe9, mode.rawValue)
        case .input(let port): return (0x60, port.rawValue)
        case .secondary(let word): return (0xe8, word)
        case .swap: return (0xe5, 0xf010)
        case .usb: return (0xe7, 0xff00)
        }
    }
    var description: String { String(format: "%02X ← %04X", wire.0, wire.1) }
    var label: String {
        switch self {
        case .layout(let mode): return mode.label
        case .input(let port): return "Select " + port.name
        case .secondary(let word): return "Secondary input " + (Port(rawValue: word & 31)?.name ?? "?")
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
        case .layout(let mode): result.layout = mode.rawValue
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
        guard expected.layout == after.layout, before.arrival == after.arrival else { return false }
        switch self {
        case .layout: return true // Dell may also recall different pane sources.
        case .input: return expected.main == after.main
        case .secondary, .swap: return expected.main == after.main && expected.sub == after.sub
        case .usb: return false // E7 reads the association, never the active host.
        }
    }
}

// Resolve the requested pictures once. A layout change can recall different
// inputs, and a confirmed swap must not turn into another swap on the next read.
private enum Destination {
    case pictures(PictureLayout, main: Port, secondary: Port)
    case full(Port, direct: Bool)
    case usb

    init(_ action: Action, from s: State, pair: Pair) throws {
        guard pair.left != pair.right else { throw Problem("Choose two different inputs.") }
        guard let main = s.main, let local = s.arrival else {
            throw Problem("The Dell reported an unknown input. Check the cable and refresh.")
        }
        guard let mode = s.mode else {
            throw Problem("Use the Dell menu to exit other PIP/PBP layouts first.")
        }
        guard action.fixedInput != nil || pair.other(local) != nil else {
            throw Problem("Select this Mac’s input in Setup.")
        }
        switch action {
        case .split:
            self = .pictures(.split, main: pair.left, secondary: pair.right)
        case .pip:
            guard let other = pair.other(main) else {
                throw Problem("Select the current main input in Setup before starting PIP.")
            }
            self = .pictures(mode.isPIP ? mode : .pipSmall, main: main, secondary: other)
        case .swap:
            guard mode.isPIP, let other = pair.other(main), s.sub == other else {
                throw Problem("Show both configured Macs in PIP before swapping pictures.")
            }
            self = .pictures(mode, main: other, secondary: main)
        case .left, .right, .input:
            let target = action.fixedInput ?? (action == .left ? pair.left : pair.right)
            self = .full(target, direct: action.fixedInput != nil)
        case .toggle:
            guard mode != .full, let other = pair.other(main), s.sub == other else {
                throw Problem("Show both configured Macs in PIP or equal split before switching USB.")
            }
            self = .usb
        }
    }

    func next(_ s: State) throws -> Command? {
        guard let main = s.main, let mode = s.mode else { throw Problem("Unknown display state. Refresh first.") }
        switch self {
        case .pictures(let layout, let primary, let secondary):
            guard main == primary || main == secondary else {
                if mode == .full && layout == .split { return .input(primary) }
                throw Problem("The main picture is outside the configured pair. Check both inputs.")
            }
            if mode != layout { return .layout(layout) }
            let other = main == primary ? secondary : primary
            if s.sub != other { return .secondary((s.panes & ~31) | other.rawValue) }
            return main == primary ? nil : .swap
        case .full(let target, let direct):
            if mode == .full { return main == target ? nil : .input(target) }
            if main == target { return .layout(.full) }
            if s.sub == target { return .swap }
            // Leave the two-picture mode before selecting an unrelated input.
            if direct { return .layout(.full) }
            throw Problem("Show both configured Macs before expanding the second picture.")
        case .usb: return .usb
        }
    }
}

extension Action {
    func preview(_ state: State, _ pair: Pair) throws -> [Command] {
        let destination = try Destination(self, from: state, pair: pair)
        var commands = [Command]()
        var s = state
        while let step = try destination.next(s) {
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
             automatic: DividerRequest? = nil,
             wait: (TimeInterval) -> Void = Thread.sleep, beforeVideo: (State) -> Void = { _ in },
             trace: (String) -> Void = { _ in }) throws -> Outcome {
    var state = try display.snapshot()
    trace(state.report)
    if let automatic {
        guard live, action == .toggle, automatic.route == state.route,
              state.route.dividerSide(pair: pair) != nil else {
            throw Problem("Automatic USB switch canceled. Check live controls and the split.")
        }
    }
    if !live {
        let plan = try action.preview(state, pair)
        for step in plan { trace("Preview " + step.description) }
        let frames = plan.map(\.label).joined(separator: " → ")
        return Outcome(state: state, note: plan.isEmpty ? "Already selected." : "Preview only\n" + frames, sent: [])
    }
    var sent = [Command]()
    let destination = try Destination(action, from: state, pair: pair)
    while let step = try destination.next(state) {
        guard sent.count < 4, !sent.contains(step) else {
            throw Problem("The display changed unexpectedly. Check the picture and refresh.")
        }
        if sent.isEmpty && step != .usb { beforeVideo(state) }
        if let reason = automatic?.cancellationReason() {
            throw Problem("USB switch canceled. " + reason)
        }
        trace(step.description)
        try display.send(step)
        sent.append(step)
        if step == .usb {
            return Outcome(state: state, note: "USB switch sent once. Check which Mac receives input.", sent: sent)
        }
        // A PIP swap can interrupt DDC for about five seconds. Allow time
        // for a fresh connection. A timed-out Set must never be repeated.
        var verified: State?
        for _ in 0..<10 {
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
        } else if value.mode == .full {
            owner = value.main ?? owner
        }
    }
}
