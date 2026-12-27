import Foundation

enum DisplayEvent: String, CaseIterable {
    case active = "dell-active"
    case inactive = "dell-inactive"

    var title: String { self == .active ? "Dell active" : "Dell inactive" }
}

struct DisplaySample {
    let event: DisplayEvent
    let route: VideoRoute?

    // DDC can remain reachable after macOS disconnects the display. Conversely,
    // a failed read while the screen is still present tells us nothing.
    static func read(_ route: VideoRoute?, secondary: Port?, present: Bool?) -> Self? {
        guard let present else { return nil }
        if !present { return Self(event: .inactive, route: route) }
        guard let route, let mode = route.mode, let local = route.arrival, let main = route.main else { return nil }
        if main == local { return Self(event: .active, route: route) }
        if mode != .full {
            guard let secondary else { return nil }
            if secondary == local { return Self(event: .active, route: route) }
        }
        return Self(event: .inactive, route: route)
    }
}

struct DisplayTransitions {
    private var candidate: DisplayEvent?
    private var last: DisplayEvent?

    mutating func observe(_ sample: DisplaySample?) -> DisplaySample? {
        defer { candidate = sample?.event }
        guard let sample, candidate == sample.event, last != sample.event else { return nil }
        last = sample.event
        return sample
    }
}

struct EventHooks {
    var root = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".config/duo/hooks")
    var timeout: TimeInterval = 10

    func folder(_ event: DisplayEvent) -> URL { root.appendingPathComponent(event.rawValue) }

    func scripts(_ event: DisplayEvent) throws -> [URL] {
        let fm = FileManager.default
        do {
            return try fm.contentsOfDirectory(at: folder(event), includingPropertiesForKeys: [.isRegularFileKey],
                                              options: .skipsHiddenFiles).filter {
                (try? $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true &&
                fm.isExecutableFile(atPath: $0.path)
            }.sorted { $0.lastPathComponent < $1.lastPathComponent }
        } catch CocoaError.fileReadNoSuchFile { return [] }
    }

    // Called on a dedicated serial queue. A failed script doesn't skip its siblings.
    func run(_ sample: DisplaySample) -> String {
        let name = sample.event.rawValue
        var environment = ProcessInfo.processInfo.environment
        environment["DUO_EVENT"] = name
        environment["DUO_LAYOUT"] = sample.route?.mode?.label ?? ""
        environment["DUO_INPUT"] = sample.route?.arrival?.name ?? ""
        let files: [URL]
        do { files = try scripts(sample.event) }
        catch { return "\(name) · \(error.localizedDescription)" }
        if files.isEmpty { return "\(name) · No scripts" }
        var errors = [String]()
        for file in files {
            let task = Process()
            task.executableURL = file
            task.currentDirectoryURL = folder(sample.event)
            task.environment = environment
            task.standardInput = FileHandle.nullDevice
            task.standardOutput = FileHandle.nullDevice
            task.standardError = FileHandle.nullDevice
            let done = DispatchSemaphore(value: 0)
            task.terminationHandler = { _ in done.signal() }
            do {
                try task.run()
                if done.wait(timeout: .now() + timeout) == .timedOut {
                    if task.isRunning {
                        let pid = task.processIdentifier
                        // Kill children in the hook's own process group, never Duo's.
                        kill(getpgid(pid) == pid ? -pid : pid, SIGKILL)
                    }
                    errors.append("\(file.lastPathComponent) timed out")
                } else if task.terminationStatus != 0 {
                    errors.append("\(file.lastPathComponent) exited \(task.terminationStatus)")
                }
            } catch { errors.append("\(file.lastPathComponent) · \(error.localizedDescription)") }
        }
        return name + " · " + (errors.isEmpty ? "Successful" : errors.joined(separator: ", "))
    }
}
