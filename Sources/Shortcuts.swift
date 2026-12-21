import AppKit
import Carbon.HIToolbox

struct Shortcut: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32
    let key: String

    private static let flags: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"), (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
    ]
    var label: String {
        let symbols = Self.flags.filter { modifiers & UInt32($0.1) != 0 }.map { $0.2 }
        return symbols.joined() + key
    }

    func conflicts(with other: Shortcut) -> Bool {
        code == other.code && modifiers == other.modifiers
    }

    static func standard(_ code: Int, _ key: String) -> Shortcut {
        Shortcut(code: UInt32(code), modifiers: UInt32(controlKey | optionKey | cmdKey), key: key)
    }

    static func record(_ event: NSEvent) throws -> Shortcut {
        let modifiers = flags.filter { event.modifierFlags.contains($0.0) }.reduce(0) { $0 | $1.1 }
        let functions = [kVK_F1,kVK_F2,kVK_F3,kVK_F4,kVK_F5,kVK_F6,kVK_F7,kVK_F8,kVK_F9,kVK_F10,
                         kVK_F11,kVK_F12,kVK_F13,kVK_F14,kVK_F15,kVK_F16,kVK_F17,kVK_F18,kVK_F19,kVK_F20]
        let code = Int(event.keyCode)
        let key: String
        if let index = functions.firstIndex(of: code) {
            key = "F\(index + 1)"
        } else {
            guard modifiers & (controlKey | optionKey | cmdKey) != 0 else {
                throw Problem("Include Control, Option or Command.")
            }
            let special = [kVK_Space: "Space", kVK_LeftArrow: "←", kVK_RightArrow: "→",
                           kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
            if let title = special[code] { key = title }
            else if let chars = event.characters(byApplyingModifiers: []),
                    chars.count == 1, chars.unicodeScalars.allSatisfy({ $0.value >= 33 && $0.value < 0xF700 }) {
                key = chars.uppercased()
            } else { throw Problem("Try a letter, number, arrow or function key.") }
        }
        return Shortcut(code: UInt32(code), modifiers: UInt32(modifiers), key: key)
    }
}

struct Shortcuts: Codable, Equatable {
    // Persist by physical port code. An empty map deliberately disables all input shortcuts.
    private var inputs: [UInt16: Shortcut] = [
        Port.thunderbolt.rawValue: .standard(kVK_ANSI_T, "T"),
        Port.dp1.rawValue: .standard(kVK_ANSI_D, "D")
    ]

    // Older versions allowed P as a full-screen input binding. Keep that
    // binding active until its owner clears or changes it in Input shortcuts.
    private static let pip = Shortcut.standard(kVK_ANSI_P, "P")
    var pipConflict: Port? {
        Port.allCases.first { inputs[$0.rawValue]?.conflicts(with: Self.pip) == true }
    }

    var menuActions: [Action] {
        Action.allCases.filter { $0.fixedInput == nil || self[$0] != nil }
    }

    subscript(_ action: Action) -> Shortcut? {
        switch action {
        case .split: return .standard(kVK_ANSI_1, "1")
        case .pip: return pipConflict == nil ? Self.pip : nil
        case .swap: return nil
        case .left: return .standard(kVK_ANSI_2, "2")
        case .right: return .standard(kVK_ANSI_3, "3")
        case .toggle: return .standard(kVK_ANSI_K, "K")
        case .input(let port): return inputs[port.rawValue]
        }
    }

    mutating func assign(_ shortcut: Shortcut?, to port: Port) throws {
        if let shortcut {
            for action in Action.allCases where action != .input(port) {
                if let bound = self[action], bound.conflicts(with: shortcut) {
                    throw Problem(shortcut.label + " is already assigned in Dell Duo.")
                }
            }
        }
        inputs[port.rawValue] = shortcut
    }

    static func read(_ defaults: UserDefaults) -> Shortcuts {
        guard let data = defaults.data(forKey: "inputShortcuts"),
              let saved = try? PropertyListDecoder().decode(Shortcuts.self, from: data) else { return Shortcuts() }
        return saved
    }

    func save(_ defaults: UserDefaults) throws {
        defaults.set(try PropertyListEncoder().encode(self), forKey: "inputShortcuts")
    }
}
