import Foundation

// Read-only check of the actual WindowServer state, independent of the app's
// automatic saves and status. Never collects names or window contents.
@main struct Comparison {
    static func main() throws {
        let args = CommandLine.arguments
        guard args.count == 3 else { throw Problem("Usage: compare save|check path") }
        let path = URL(fileURLWithPath: args[2])
        let current = try Layout(geometry: MacScreens.read().geometry, windows: MacWindows.visible())
        if args[1] == "save" {
            try PropertyListEncoder().encode(current).write(to: path, options: .withoutOverwriting)
            print("Baseline:", current.geometry.kind, current.geometry.screens.count, "screens,", current.windows.count, "windows")
            return
        }
        let before = try PropertyListDecoder().decode(Layout.self, from: Data(contentsOf: path))
        print("Display modes and positions match:", current.geometry.matches(before.geometry))
        var matching = 0, absent = 0
        for (key, rect) in before.windows {
            guard let actual = current.windows[key] else { absent += 1; continue }
            if rect.near(actual) { matching += 1 }
            else { print("Window", key.number, "pid", key.pid, "was",rect,"now",actual) }
        }
        print("Windows: \(matching) matching, \(before.windows.count - absent - matching) changed, \(absent) no longer visible")
    }
}
