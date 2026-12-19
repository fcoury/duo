import CoreGraphics
import Foundation

// WindowServer can assign a new display number when the link renegotiates.
struct DellDisplayID: Equatable {
    let model: UInt32
    let serial: UInt32
}

struct MacDisplayConnection {
    struct Screen {
        let id: CGDirectDisplayID
        let dell: DellDisplayID?
        let physical: Bool
        var active: Bool
        var online: Bool
        var mirrored: Bool

        var backup: Bool { physical && dell == nil && active && !mirrored }
    }

    // Only disconnect needs AppKit's model name and the current full-screen
    // timings. Reconnection must work without NSScreen, DDC or the main queue.
    var fullScreenDell: () throws -> (key: String, value: CGDirectDisplayID) = {
        let screens = try MacScreens.read()
        guard screens.geometry.kind == .full,
              let dell = screens.ids.first(where: { $0.key.hasPrefix("Dell-") }) else {
            throw Problem("Waiting for a full-screen Dell.")
        }
        return dell
    }
    var screens: () throws -> [Screen] = DisplayServices.screens
    var configure: (CGDirectDisplayID, Bool) throws -> Void = DisplayServices.configure

    func hasBackup() -> Bool {
        (try? screens().contains(where: \.backup)) ?? false
    }

    func disconnect() throws -> DellDisplayID {
        let (key, id) = try fullScreenDell()
        let all = try screens()
        guard let display = all.first(where: { $0.id == id }), display.active, display.online,
              let target = display.dell, target.model != 0, target.serial != 0,
              key == "Dell-\(target.serial)",
              all.filter({ $0.dell == target }).count == 1 else {
            throw Problem("Cannot uniquely identify the active Dell.")
        }
        guard !all.contains(where: \.mirrored), all.contains(where: \.backup) else {
            throw Problem("Keep another physical display awake and turn off mirroring.")
        }
        try configure(id, false)
        return target
    }

    private func find(_ target: DellDisplayID) throws -> Screen? {
        let matches = try screens().filter { $0.dell == target }
        guard matches.count < 2 else { throw Problem("Multiple displays match the disconnected Dell.") }
        return matches.first
    }

    func isActive(_ target: DellDisplayID) -> Bool {
        (try? find(target)?.active) == true
    }

    func reconnect(_ target: DellDisplayID) throws -> Bool {
        guard let display = try find(target) else { return false }
        // An online display can still be waking or negotiating a video mode.
        if display.online { return display.active }
        try configure(display.id, true)
        return isActive(target)
    }
}

private enum DisplayServices {
    typealias List = @convention(c) (UInt32, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<UInt32>?) -> CGError
    typealias Enable = @convention(c) (CGDisplayConfigRef?, UInt32, Bool) -> CGError
    typealias Info = @convention(c) (UInt32) -> Unmanaged<CFDictionary>?

    // The public Quartz display lists omit software-disconnected screens.
    // Require both private operations before allowing any changes.
    static let api: (list: List, enable: Enable)? = {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let list = dlsym(h, "SLSGetDisplayList") ?? dlsym(h, "CGSGetDisplayList"),
              let enable = dlsym(h, "SLSConfigureDisplayEnabled") ?? dlsym(h, "CGSConfigureDisplayEnabled")
        else { return nil }
        return (unsafeBitCast(list, to: List.self), unsafeBitCast(enable, to: Enable.self))
    }()

    static let info: Info? = {
        guard let p = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDisplay_DisplayCreateInfoDictionary")
        else { return nil }
        return unsafeBitCast(p, to: Info.self)
    }()

    // Virtual screens also appear in the active list. Count an external
    // backup only when it is on an Apple silicon physical display controller.
    static func external(_ id: CGDirectDisplayID) -> Bool {
        guard let dict = info?(id)?.takeRetainedValue() as? [String: Any],
              let path = dict["IODisplayLocation"] as? String else { return false }
        return path.hasPrefix("IOService:/") && path.contains("/dispext")
    }

    static func screens() throws -> [MacDisplayConnection.Screen] {
        guard let api else { throw Problem("This macOS version lacks display connection controls.") }
        var ids = [UInt32](repeating: 0, count: 32)
        var count: UInt32 = 0
        guard api.list(32, &ids, &count) == .success, count < 32 else {
            throw Problem("Cannot read the full display list.")
        }
        return ids.prefix(Int(count)).map { id in
            let active = CGDisplayIsActive(id) != 0 && CGDisplayIsAsleep(id) == 0
            let builtIn = CGDisplayIsBuiltin(id) != 0
            let dell = !builtIn && CGDisplayVendorNumber(id) == 0x10ac
                ? DellDisplayID(model: CGDisplayModelNumber(id), serial: CGDisplaySerialNumber(id)) : nil
            return MacDisplayConnection.Screen(id: id, dell: dell,
                physical: builtIn || (active && dell == nil && external(id)),
                active: active, online: CGDisplayIsOnline(id) != 0, mirrored: CGDisplayIsInMirrorSet(id) != 0)
        }
    }

    static func configure(_ id: CGDirectDisplayID, _ enabled: Bool) throws {
        var config: CGDisplayConfigRef?
        guard let api, CGBeginDisplayConfiguration(&config) == .success, let config else {
            throw Problem("Could not begin display configuration.")
        }
        guard api.enable(config, id, enabled) == .success else {
            CGCancelDisplayConfiguration(config)
            throw Problem("macOS rejected the Dell connection change.")
        }
        guard CGCompleteDisplayConfiguration(config, .forAppOnly) == .success else {
            throw Problem("Could not apply the temporary Dell connection change.")
        }
    }
}
