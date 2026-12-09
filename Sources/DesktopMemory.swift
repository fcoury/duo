import Foundation

// All access, including pre-switch capture, is serialized with Dell commands.
// Sampling Quartz also covers changes made on the other Mac or with the joystick.
// It does not poll the DDC bus, read window titles, or communicate with the peer.
final class DesktopMemory {
    static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Dell Duo/desktops.plist")
    private var layouts = Layouts()
    private var loaded = false
    private var watch = LayoutWatch()
    private var timer: DispatchSourceTimer?
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var lastNote = ""
    var report: (String, Bool) -> Void = { _, _ in }

    func start(on queue: DispatchQueue) {
        stop()
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.setEventHandler { [weak self] in self?.tick() }
        source.schedule(deadline: .now(), repeating: 2, leeway: .milliseconds(200))
        timer = source
        source.resume()
    }

    func stop() {
        timer?.cancel()
        timer = nil
        watch = LayoutWatch()
        lastNote = ""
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
        guard timer != nil else { return }
        defer { watch.leaving() }
        do {
            try load()
            let g = try MacScreens.read().geometry
            guard watch.canCapture(g), (state.layout == 0x24) == (g.kind == .split) else { return }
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
        let result = try MacWindows.restore(saved)
        watch.settled(saved.geometry, now: now, protect: false)
        lastNote = "\(g.kind.label) restored. " + result
    }

    func manual(restoreSaved: Bool) {
        do {
            try load()
            let screen = try MacScreens.read()
            if restoreSaved {
                try restore(screen)
            } else {
                try save(screen.geometry, explicit: true)
                watch.settled(screen.geometry, now: now, protect: false)
            }
        } catch { lastNote = error.localizedDescription }
        report(lastNote, MacWindows.available)
    }

    private func tick() {
        guard timer != nil else { return }
        do {
            try load()
            guard let screen = try? MacScreens.read() else {
                _ = watch.observe(nil, now: now, saved: false)
                report("Waiting for a full or split Dell desktop…", MacWindows.available)
                return
            }
            let g = screen.geometry
            let saved = layouts.profiles[g.key] != nil
            let previous = watch.current
            switch watch.observe(g, now: now, saved: saved) {
            case .wait:
                if previous != g.key {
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
