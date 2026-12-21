import Foundation

// All access, including pre-switch capture, is serialized with Dell commands.
// DisplayWatcher supplies the layout even for changes made on the other Mac
// or with the joystick. Manual actions always check the layout afresh.
final class DesktopMemory {
    static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Dell Duo/desktops.plist")
    private var layouts = Layouts()
    private var loaded = false
    private var watch = LayoutWatch()
    private var enabled = false
    private(set) var paused = true
    private let readRoute: () throws -> VideoRoute
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var lastNote = ""
    var report: (String, Bool) -> Void = { _, _ in }

    init(readRoute: @escaping () throws -> VideoRoute = { try Monitor().route() }) {
        self.readRoute = readRoute
    }

    func setEnabled(_ enabled: Bool) {
        self.enabled = enabled
        paused = true
        watch = LayoutWatch()
        lastNote = ""
    }

    private func desktop(for route: VideoRoute) throws -> MacScreens {
        paused = true
        guard let kind = DesktopKind.confirmed(by: route) else {
            // The main Mac may never see a geometry change in or out of PIP.
            watch.leaving()
            throw Problem(route.mode?.isPIP == true ? "Desktop memory paused during PIP." :
                          "Desktop memory paused for an unknown Dell layout.")
        }
        guard let screen = try? MacScreens.read(), screen.geometry.kind == kind else {
            _ = watch.observe(nil, now: now, saved: false)
            throw Problem("Waiting for a full or split Dell desktop…")
        }
        paused = false
        return screen
    }

    private func load() throws {
        if loaded { return }
        if FileManager.default.fileExists(atPath: Self.file.path) {
            layouts = try PropertyListDecoder().decode(Layouts.self, from: Data(contentsOf: Self.file))
        }
        loaded = true
    }

    private func save(_ geometry: Geometry, explicit: Bool = false) throws {
        let windows = MacWindows.available ? MacWindows.visible() : [:]
        guard try MacScreens.read().geometry.matches(geometry) else {
            throw Problem("Desktop is still changing.")
        }
        var updated = layouts
        if updated.save(Layout(geometry: geometry, windows: windows), running: MacWindows.running) {
            let fm = FileManager.default
            try fm.createDirectory(at: Self.file.deletingLastPathComponent(), withIntermediateDirectories: true,
                                   attributes: [.posixPermissions: 0o700])
            let data = try PropertyListEncoder().encode(updated)
            try data.write(to: Self.file, options: .atomic)
            layouts = updated
        }
        if explicit || lastNote.isEmpty {
            lastNote = "\(geometry.kind.label) saved · \(geometry.screens.count) displays"
        }
    }

    // Called only once, immediately before the first live video write.
    func beforeSwitch(_ state: State) {
        guard enabled else { return }
        defer { watch.leaving() }
        do {
            let g = try desktop(for: state.route).geometry
            try load()
            guard watch.canCapture(g) else { return }
            if watch.current == nil, let previous = layouts.profiles[g.key],
               !previous.geometry.matches(g) { return }
            try save(g, explicit: true)
        } catch { report(error.localizedDescription, MacWindows.available) }
    }

    private func restore(_ screen: MacScreens) throws {
        let g = screen.geometry
        guard let saved = layouts.profiles[g.key] else { throw Problem("No saved layout for these displays yet.") }
        // Protect the last good profile if any step fails. A manual Save
        // explicitly accepts the current layout, or Restore retries.
        watch.settled(g, now: now, protect: true)
        report("Restoring " + g.kind.label.lowercased() + "…", MacWindows.available)
        try screen.restore(saved.geometry)
        // Wait for consecutive matching observations after the transaction.
        var stable = 0
        for _ in 0..<10 {
            Thread.sleep(forTimeInterval: 0.4)
            if let check = try? MacScreens.read(), check.geometry.matches(saved.geometry) {
                stable += 1
                if stable == 3 { break }
            } else { stable = 0 }
        }
        guard stable == 3 else { throw Problem("Arrangement not confirmed. Saved layout kept.") }
        guard try DesktopKind.confirmed(by: readRoute()) == g.kind else {
            throw Problem("The Dell layout changed during restore. Saved layout kept.")
        }
        let result = try MacWindows.restore(saved)
        watch.settled(saved.geometry, now: now, protect: false)
        lastNote = "\(g.kind.label) restored. " + result
    }

    func manual(restoreSaved: Bool) {
        guard enabled else { return }
        do {
            let screen = try desktop(for: readRoute())
            try load()
            if restoreSaved {
                try restore(screen)
            } else {
                try save(screen.geometry, explicit: true)
                watch.settled(screen.geometry, now: now, protect: false)
            }
        } catch { lastNote = error.localizedDescription }
        report(lastNote, MacWindows.available)
    }

    func tick(_ route: VideoRoute?) {
        guard enabled else { return }
        // A missing reply alone is not a transition. Skip this sample without
        // causing a restore when the same layout answers again.
        guard let route else {
            paused = true
            report("Waiting for the Dell layout…", MacWindows.available)
            return
        }
        do {
            let screen = try desktop(for: route)
            try load()
            let g = screen.geometry
            let saved = layouts.profiles[g.key] != nil
            let previous = watch.current
            switch watch.observe(g, now: now, saved: saved) {
            case .wait:
                if previous != g.key || watch.interrupted {
                    report("Waiting for displays to settle…", MacWindows.available)
                    return
                }
            case .learn:
                if previous == nil, let profile = layouts.profiles[g.key], !profile.geometry.matches(g) {
                    watch.settled(g, now: now, protect: true)
                    throw Problem("Desktop differs from the saved layout. Choose Restore or Save.")
                }
                try save(g, explicit: previous != g.key)
            case .restore:
                try restore(screen)
            }
        } catch { lastNote = error.localizedDescription }
        report(lastNote, MacWindows.available)
    }
}
