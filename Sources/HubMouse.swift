import Foundation
import IOKit.hid
import IOKit.hidsystem

// Observe only relative movement and buttons on the receiver's mouse interface.
// All callbacks run on the main loop.
final class HubMouse {
    private var manager: IOHIDManager?
    private var mice = Set<IOHIDDevice>()
    var changed: (String) -> Void = { _ in }
    var input: (Double, Int, Int, Bool) -> Void = { _, _, _, _ in }
    private var secondsPerTick = 0.0
    private var buttons = Set<UInt32>()

    var attached: Bool { mice.count == 1 }
    var detached: Bool { manager != nil && mice.isEmpty }

    // Quartz identifies the event service beneath the HID interface. Look
    // it up for this attachment only. The ID changes on every USB switch.
    var movementSender: UInt64? {
        guard attached, let device = mice.first else { return nil }
        let service = IOHIDDeviceGetService(device)
        var iterator: io_iterator_t = 0
        guard service != 0, IORegistryEntryCreateIterator(service, kIOServicePlane,
              UInt32(kIORegistryIterateRecursively), &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }
        var sender: UInt64?
        while true {
            let child = IOIteratorNext(iterator)
            if child == 0 { break }
            defer { IOObjectRelease(child) }
            guard IOObjectConformsTo(child, "IOHIDEventService") != 0 else { continue }
            var id: UInt64 = 0
            guard sender == nil, IORegistryEntryGetRegistryEntryID(child, &id) == KERN_SUCCESS,
                  id != 0 else { return nil }
            sender = id
        }
        return IOIteratorIsValid(iterator) != 0 ? sender : nil
    }
    static var allowed: Bool {
        IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) == kIOHIDAccessTypeGranted
    }

    static func requestAccess() {
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }

    func start() {
        guard manager == nil else { return }
        var scale = mach_timebase_info_data_t()
        mach_timebase_info(&scale)
        secondsPerTick = Double(scale.numer) / Double(scale.denom) * 1e-9
        let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatching(m, [
            kIOHIDVendorIDKey: 0x046d, kIOHIDProductIDKey: 0xc53a,
            kIOHIDPrimaryUsagePageKey: 1, kIOHIDPrimaryUsageKey: 2
        ] as CFDictionary)
        IOHIDManagerSetInputValueMatchingMultiple(m, [
            [kIOHIDElementUsagePageKey: 1, kIOHIDElementUsageKey: 0x30],
            [kIOHIDElementUsagePageKey: 1, kIOHIDElementUsageKey: 0x31],
            [kIOHIDElementUsagePageKey: 9]
        ] as CFArray)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(m, { ctx, result, _, device in
            guard let ctx, HubMouse.onHub(device) else { return }
            let mouse = Unmanaged<HubMouse>.fromOpaque(ctx).takeUnretainedValue()
            guard result == kIOReturnSuccess else {
                mouse.changed("Cannot open shared mouse. Check Input Monitoring.")
                return
            }
            mouse.mice.insert(device)
            mouse.update()
        }, ctx)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { ctx, _, _, device in
            guard let ctx else { return }
            let mouse = Unmanaged<HubMouse>.fromOpaque(ctx).takeUnretainedValue()
            if mouse.mice.remove(device) != nil { mouse.update() }
        }, ctx)
        IOHIDManagerRegisterInputValueCallback(m, { ctx, result, _, value in
            guard let ctx, result == kIOReturnSuccess else { return }
            Unmanaged<HubMouse>.fromOpaque(ctx).takeUnretainedValue().receive(value)
        }, ctx)
        manager = m
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let result = IOHIDManagerOpen(m, 0)
        guard result == kIOReturnSuccess else {
            stop()
            changed(String(format: "Mouse unavailable (%08X). Check Input Monitoring.", result))
            return
        }
        update()
    }

    func stop() {
        guard let m = manager else { return }
        IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        IOHIDManagerClose(m, 0)
        manager = nil
        mice.removeAll()
        buttons.removeAll()
    }

    deinit { stop() }

    // The Logitech receiver also works when plugged directly into a laptop.
    // Require the USB4206 Smart Hub observed upstream in the Dell.
    private static func onHub(_ device: IOHIDDevice) -> Bool {
        var node = IOHIDDeviceGetService(device)
        guard node != 0 else { return false }
        IOObjectRetain(node)
        defer { IOObjectRelease(node) }
        func property(_ name: String) -> Int? {
            IORegistryEntryCreateCFProperty(node, name as CFString, nil, 0)?.takeRetainedValue() as? Int
        }
        while true {
            if property("idVendor") == 0x0424 && property("idProduct") == 0x4206 { return true }
            var parent: io_registry_entry_t = 0
            guard IORegistryEntryGetParentEntry(node, kIOServicePlane, &parent) == KERN_SUCCESS else { return false }
            IOObjectRelease(node)
            node = parent
        }
    }

    private func update() {
        buttons.removeAll()
        changed(mice.isEmpty ? "Waiting for the shared Logitech mouse." :
                    attached ? "Shared mouse connected." : "Multiple matching mice. Switching paused.")
    }

    private func receive(_ value: IOHIDValue) {
        let element = IOHIDValueGetElement(value)
        guard attached, mice.contains(IOHIDElementGetDevice(element)) else { return }
        let time = Double(IOHIDValueGetTimeStamp(value)) * secondsPerTick
        let delta = IOHIDValueGetIntegerValue(value)
        if IOHIDElementGetUsagePage(element) == 9 {
            let button = IOHIDElementGetUsage(element)
            if delta == 0 { buttons.remove(button) } else { buttons.insert(button) }
            input(time, 0, 0, !buttons.isEmpty)
        } else if IOHIDElementIsRelative(element), delta != 0 {
            let x = IOHIDElementGetUsage(element) == 0x30
            input(time, x ? delta : 0, x ? 0 : delta, !buttons.isEmpty)
        }
    }
}
