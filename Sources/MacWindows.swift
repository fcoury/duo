import AppKit
import ApplicationServices

enum MacWindows {
    // macOS exposes window numbers in Quartz, but no public AX bridge. Fail
    // closed if this symbol disappears. Never guess by title or list order.
    private typealias GetNumber = @convention(c) (AXUIElement, UnsafeMutablePointer<UInt32>) -> AXError
    private static let getNumber: GetNumber? = {
        guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow") else { return nil }
        return unsafeBitCast(p, to: GetNumber.self)
    }()

    static var available: Bool { AXIsProcessTrusted() && getNumber != nil }

    static func running(_ key: WindowKey) -> Bool {
        NSRunningApplication(processIdentifier: key.pid)?.launchDate == key.launched
    }

    // Only metadata for visible, regular app windows in the current Spaces.
    // No title or document name is needed. Both APIs use global top-left points.
    static func visible() -> [WindowKey: CGRect] {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                     kCGNullWindowID) as? [[String: Any]] else { return [:] }
        var result = [WindowKey: CGRect]()
        for item in list {
            guard item[kCGWindowLayer as String] as? Int == 0,
                  let pid = item[kCGWindowOwnerPID as String] as? Int32,
                  pid != getpid(), // Dell Duo becomes a regular app while its controls are open.
                  let number = item[kCGWindowNumber as String] as? UInt32,
                  let bounds = item[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  frame.width > 1, frame.height > 1,
                  let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
                  let launched = app.launchDate else { continue }
            result[WindowKey(pid: pid, launched: launched, number: number)] = frame
        }
        return result
    }

    private static func value(_ window: AXUIElement, _ key: String) -> CFTypeRef? {
        var ref: CFTypeRef?
        AXUIElementCopyAttributeValue(window, key as CFString, &ref)
        return ref
    }

    private static func movable(_ window: AXUIElement) -> Bool {
        var canMove = DarwinBoolean(false)
        return value(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole &&
            value(window, "AXFullScreen") as? Bool != true &&
            value(window, kAXMinimizedAttribute) as? Bool != true &&
            AXUIElementIsAttributeSettable(window, kAXPositionAttribute as CFString, &canMove) == .success &&
            canMove.boolValue
    }

    static func restore(_ layout: Layout) throws -> String {
        guard available else { return "Displays only. Window access is off." }
        let current = visible()
        let targets = layout.targets(in: current)
        var attempted = Set<WindowKey>()
        var skipped = targets.count
        for (pid, keys) in Dictionary(grouping: targets.keys, by: \.pid) {
            guard let first = keys.first, running(first) else { continue }
            let app = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app, 0.25)
            guard let windows = value(app, kAXWindowsAttribute) as? [AXUIElement] else { continue }
            for window in windows {
                var number: UInt32 = 0
                AXUIElementSetMessagingTimeout(window, 0.25)
                guard getNumber?(window, &number) == .success else { continue }
                let id = WindowKey(pid: pid, launched: first.launched, number: number)
                guard let frame = targets[id], movable(window) else { continue }
                guard try MacScreens.read().geometry.matches(layout.geometry) else {
                    throw Problem("Screens changed while restoring windows.")
                }
                var origin = frame.origin, size = frame.size
                guard let p = AXValueCreate(.cgPoint, &origin), let s = AXValueCreate(.cgSize, &size) else { continue }
                attempted.insert(id)
                skipped -= 1
                // Apps may clamp a resize to the old display or clamp the
                // first move to the old size. Re-anchor after resizing.
                AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p)
                AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, s)
                AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, p)
            }
        }
        if !attempted.isEmpty { Thread.sleep(forTimeInterval: 0.35) }
        let actual = visible()
        let confirmed = attempted.filter { targets[$0]!.near(actual[$0]) }.count
        if confirmed != attempted.count {
            throw Problem("\(confirmed) of \(attempted.count) window moves confirmed. Retry Restore or Save to keep this layout.")
        }
        return "\(confirmed) windows moved" + (skipped > 0 ? " · \(skipped) skipped." : ".")
    }
}
