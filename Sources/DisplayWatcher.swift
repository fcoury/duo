import CoreGraphics
import Foundation

protocol DisplayConnection {
    func hasBackup() -> Bool
    func isActive(_ target: DellDisplayID) -> Bool
    func disconnect() throws -> DellDisplayID
    func reconnect(_ target: DellDisplayID) throws -> Bool
}

extension MacDisplayConnection: DisplayConnection {}

// Runs on the same serial queue as monitor commands and desktop restoration.
// Only restore a display this instance disabled, even if the cable is moved.
final class DisplayWatcher {
    private let display: DisplayConnection
    private let read: (() throws -> VideoRoute)?
    var usage: ((DisplaySample?) -> Void)?
    private var timer: DispatchSourceTimer?
    private var observer: ((VideoRoute?) -> Void)?
    private var enabled = false
    private var target: DellDisplayID?
    private var candidate: VideoRoute?
    private var manualOverride = false
    private var failedReads = 0
    var disconnected: Bool { target != nil }
    var report: (String, Bool) -> Void = { _, _ in }

    init(display: DisplayConnection = MacDisplayConnection(),
         read: (() throws -> VideoRoute)? = nil) {
        self.display = display
        self.read = read
    }

    func setEnabled(_ enabled: Bool, on queue: DispatchQueue) {
        self.enabled = enabled
        candidate = nil
        failedReads = 0
        manualOverride = false
        if !enabled {
            restore()
            return
        }
        start(on: queue)
        report("Checking which input is visible…", false)
    }

    // Desktop memory needs the actual layout even with auto-disconnect off.
    // One poll serves both features without sharing a stale DDC connection.
    func observeRoutes(on queue: DispatchQueue, _ observer: ((VideoRoute?) -> Void)?) {
        self.observer = observer
        if observer != nil { start(on: queue) }
        else { stopIfIdle() }
    }

    private func start(on queue: DispatchQueue) {
        guard timer == nil else { return }
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.setEventHandler { [weak self] in
            self?.tick(asleep: CGDisplayIsAsleep(CGMainDisplayID()) != 0)
        }
        source.schedule(deadline: .now(), repeating: 2, leeway: .milliseconds(250))
        timer = source
        source.resume()
    }

    private func stopIfIdle() {
        guard !enabled, observer == nil, !disconnected else { return }
        timer?.cancel()
        timer = nil
    }

    func shutdown() {
        timer?.cancel()
        timer = nil
        observer = nil
        usage = nil
        enabled = false
        restore()
    }

    // A manual reconnect must outlast the next poll of the same hidden input.
    func reconnect() {
        guard disconnected else { return }
        manualOverride = true
        candidate = nil
        restore()
    }

    private func restore() {
        if let target {
            do {
                guard try display.reconnect(target) else {
                    report("Waiting for the Dell to reconnect…", false)
                    return
                }
                self.target = nil
            } catch {
                report(error.localizedDescription, true)
                return
            }
        }
        if !enabled {
            stopIfIdle()
            report("", false)
        } else {
            report(manualOverride ? "Keeping the Dell connected until this Mac is visible again." :
                       "Dell connected to this Mac.", false)
        }
    }

    func tick(asleep: Bool = false) {
        if asleep { usage?(nil) }
        if !enabled {
            if disconnected { restore(); return }
            guard observer != nil else { return }
        }
        if let target {
            if display.isActive(target) {
                // macOS can bring the display back on wake or after a replug.
                self.target = nil
                candidate = nil
            } else if manualOverride || !display.hasBackup() {
                restore()
                return
            }
        }
        guard !asleep else { candidate = nil; return }
        let route: VideoRoute
        do {
            let monitor = Monitor()
            route = try read?() ?? monitor.route()
            if let usage {
                var sub: Port?
                if read == nil, route.mode != .full, route.main != route.arrival {
                    sub = try? monitor.secondaryInput()
                }
                usage(DisplaySample.read(route, secondary: sub, present: MacScreens.dellPresent()))
            }
            failedReads = 0
        } catch {
            usage?(DisplaySample.read(nil, secondary: nil, present: MacScreens.dellPresent()))
            observer?(nil)
            guard enabled else { return }
            candidate = nil
            failedReads += 1
            // The panel briefly drops DDC during a switch. Longer outages
            // must not strand a Mac on a disabled screen.
            if disconnected && failedReads >= 4 {
                // Some links only answer while connected. Don't immediately
                // disable the screen again just because reads start working.
                reconnect()
            } else {
                report("Waiting for the Dell to respond…", false)
            }
            return
        }

        defer { observer?(route) }
        guard enabled else { return }
        if !route.hidden {
            candidate = nil
            if let mode = route.mode, mode != .full || (route.main != nil && route.arrival == route.main) {
                manualOverride = false
            }
            restore()
            return
        }
        if manualOverride { restore(); return }
        if !disconnected {
            // Require two consecutive readings of the same remote input.
            guard candidate == route else {
                candidate = route
                report("Checking the full-screen input…", false)
                return
            }
            do {
                target = try display.disconnect()
                candidate = nil
            }
            catch { report(error.localizedDescription, true); return }
        }
        report("Dell disconnected here while another input is full screen.", false)
    }
}
