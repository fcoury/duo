import AppKit
import Carbon
import ServiceManagement

enum LoginItem {
    // Read the macOS registration, including changes made in System Settings.
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    static func set(enabled: Bool) throws {
        let service = SMAppService.mainApp
        if enabled {
            guard service.status != .enabled else { return }
            try service.register()
        } else {
            guard service.status != .notRegistered else { return }
            try service.unregister()
        }
    }

    static func isLoginLaunch(_ event: NSAppleEventDescriptor?) -> Bool {
        event?.eventClass == kCoreEventClass && event?.eventID == kAEOpenApplication &&
            event?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem
    }

    // Also supports setup on a second Mac without opening a controls window.
    static func configure(_ argument: String) throws {
        switch argument {
        case "on": try set(enabled: true)
        case "off": try set(enabled: false)
        case "status": break
        default: throw Problem("Use --login-item on, off or status.")
        }
        switch status {
        case .enabled:
            print("Open at login is on.")
            if argument == "off" { throw Problem("Still registered.") }
        case .notRegistered:
            print("Open at login is off.")
            if argument == "on" { throw Problem("Registration not confirmed.") }
        case .requiresApproval: throw Problem("Approve Dell Duo in System Settings → Login Items.")
        default: throw Problem("macOS could not find the login item.")
        }
    }
}
