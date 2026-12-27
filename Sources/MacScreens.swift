import AppKit

extension Resolution {
    init(_ m: CGDisplayMode) {
        self.init(width: m.width, height: m.height, pixelsWide: m.pixelWidth,
                  pixelsHigh: m.pixelHeight, milliHz: Int((m.refreshRate * 1000).rounded()))
    }
}

struct MacScreens {
    let ids: [String: CGDirectDisplayID]
    let geometry: Geometry

    static func modes(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        return CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? []
    }

    private static func isDell(_ id: CGDirectDisplayID, _ name: String) -> Bool {
        CGDisplayVendorNumber(id) == 0x10ac && ["DELL U5226KW", "U5226KW"].contains(name)
    }

    private static func displayNames() -> [(CGDirectDisplayID, String)] {
        func names() -> [(CGDirectDisplayID, String)] {
            NSScreen.screens.compactMap { screen in
                guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? UInt32
                else { return nil }
                return (id, screen.localizedName)
            }
        }
        return Thread.isMainThread ? names() : DispatchQueue.main.sync(execute: names)
    }

    // Geometry may be unsettled during a mode change. Check presence independently.
    static func dellPresent() -> Bool? {
        let displays = displayNames()
        guard !displays.isEmpty, displays.allSatisfy({ id, _ in
            CGDisplayIsActive(id) != 0 && CGDisplayIsAsleep(id) == 0
        }) else { return nil }
        return displays.contains(where: isDell)
    }

    static func read() throws -> MacScreens {
        let displays = displayNames()
        var ids = [String: CGDirectDisplayID]()
        var screens = [String: ScreenLayout]()
        var kind: DesktopKind?
        for (id, name) in displays {
            guard CGDisplayIsActive(id) != 0, CGDisplayIsInMirrorSet(id) == 0,
                  let m = CGDisplayCopyDisplayMode(id),
                  let uuid = CGDisplayCreateUUIDFromDisplayID(id)?.takeRetainedValue() else {
                throw Problem("Waiting for active, unmirrored displays.")
            }
            let key: String
            if isDell(id, name) {
                guard kind == nil else { throw Problem("Multiple Dell displays. Desktop restore is paused.") }
                key = "Dell-" + String(CGDisplaySerialNumber(id))
                // macOS changes the available native timings when the Dell
                // presents half a panel. Current logical width alone is
                // ambiguous: 3072 points can also mean 6K at 2x scale.
                let widths = Set(modes(id).filter { $0.pixelHeight == 2560 }.map(\.pixelWidth))
                switch (widths.contains(6144), widths.contains(3072)) {
                case (true, false): kind = .full
                case (false, true): kind = .split
                default: throw Problem("Waiting for a recognizable Dell full or split timing.")
                }
            } else {
                key = CFUUIDCreateString(nil, uuid) as String
            }
            guard ids[key] == nil else { throw Problem("Ambiguous display identity.") }
            let b = CGDisplayBounds(id)
            guard b.width == CGFloat(m.width), b.height == CGFloat(m.height) else {
                throw Problem("Waiting for macOS display geometry.")
            }
            ids[key] = id
            screens[key] = ScreenLayout(mode: Resolution(m), x: Int32(b.minX), y: Int32(b.minY),
                                        rotation: CGDisplayRotation(id))
        }
        guard let kind, screens.values.filter({ $0.x == 0 && $0.y == 0 }).count == 1 else {
            throw Problem("Waiting for the Dell desktop.")
        }
        return MacScreens(ids: ids, geometry: Geometry(kind: kind, screens: screens))
    }

    func restore(_ desired: Geometry) throws {
        guard geometry.key == desired.key else { throw Problem("Connected displays changed.") }
        if geometry.matches(desired) { return }
        var replacements = [CGDirectDisplayID: CGDisplayMode]()
        for (key, target) in desired.screens {
            guard let id = ids[key], let current = geometry.screens[key],
                  target.rotation == current.rotation else { throw Problem("Display orientation changed.") }
            if !current.mode.matches(target.mode) {
                guard let found = Self.modes(id).first(where: {
                    $0.isUsableForDesktopGUI() && Resolution($0).matches(target.mode)
                }) else { throw Problem("A saved display mode is unavailable.") }
                replacements[id] = found
            }
        }

        let check = try Self.read()
        guard ids == check.ids && geometry.matches(check.geometry) else {
            throw Problem("Displays changed during restore.")
        }
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else {
            throw Problem("Could not begin display configuration.")
        }
        for (id, mode) in replacements {
            if CGConfigureDisplayWithDisplayMode(config, id, mode, nil) != .success {
                CGCancelDisplayConfiguration(config)
                throw Problem("macOS rejected a saved resolution.")
            }
        }
        // Origin (0,0) selects the main display. Apply all origins in one
        // transaction so a width change cannot strand an adjacent display.
        let order = desired.screens.sorted { a, b in
            if a.value.x == 0 && a.value.y == 0 { return true }
            if b.value.x == 0 && b.value.y == 0 { return false }
            return a.key < b.key
        }
        for (key, s) in order {
            if CGConfigureDisplayOrigin(config, ids[key]!, s.x, s.y) != .success {
                CGCancelDisplayConfiguration(config)
                throw Problem("macOS rejected the saved arrangement.")
            }
        }
        guard CGCompleteDisplayConfiguration(config, .forSession) == .success else {
            throw Problem("macOS could not apply the display layout.")
        }
    }
}
