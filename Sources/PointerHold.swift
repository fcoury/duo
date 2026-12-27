import AppKit

// An unknown sender is never safe to block. In particular the built-in
// trackpad and synthesized pointer movements must always pass through.
struct PointerHoldWindow {
    static let duration = 2.0
    let sender: UInt64
    let deadline: Double

    init?(sender: UInt64?, now: Double) {
        guard let sender, sender != 0 else { return nil }
        self.sender = sender
        self.deadline = now + Self.duration
    }

    func suppress(_ type: CGEventType, sender: UInt64?, now: Double) -> Bool {
        type == .mouseMoved && self.sender == sender && now < deadline
    }
}

// The public Quartz fields don't identify the physical pointer. Resolve
// both optional functions at runtime, and skip the hold on unsupported OSes.
private enum PointerSender {
    typealias CopyEvent = @convention(c) (CGEvent) -> Unmanaged<CFTypeRef>?
    typealias ReadSender = @convention(c) (CFTypeRef) -> UInt64
    static let read: ((CGEvent) -> UInt64?)? = {
        let handle = UnsafeMutableRawPointer(bitPattern: -2)
        guard let copy = dlsym(handle, "CGEventCopyIOHIDEvent"),
              let sender = dlsym(handle, "IOHIDEventGetSenderID") else { return nil }
        let copyEvent = unsafeBitCast(copy, to: CopyEvent.self)
        let readSender = unsafeBitCast(sender, to: ReadSender.self)
        return { event in
            guard let hid = copyEvent(event)?.takeRetainedValue() else { return nil }
            return readSender(hid)
        }
    }()
}

// Installed only between live gesture recognition and departure. Never
// disassociate the system cursor or pull it back after the trackpad moves.
final class PointerHold {
    private var window: PointerHoldWindow?
    private var tap: CFMachPort?
    private var timeout: Timer?
    private var suppressed = 0
    private(set) var passed = 0

    func begin(sender: UInt64?) -> Bool {
        stop()
        suppressed = 0
        passed = 0
        guard let window = PointerHoldWindow(sender: sender, now: ProcessInfo.processInfo.systemUptime),
              PointerSender.read != nil, AXIsProcessTrusted() else { return false }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
              options: .defaultTap, eventsOfInterest: 1 << CGEventType.mouseMoved.rawValue,
              callback: { _, type, event, context in
                  guard let context else { return Unmanaged.passUnretained(event) }
                  let hold = Unmanaged<PointerHold>.fromOpaque(context).takeUnretainedValue()
                  if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                      hold.stop()
                  } else if hold.window?.suppress(type, sender: PointerSender.read?(event),
                                                 now: ProcessInfo.processInfo.systemUptime) == true {
                      hold.suppressed += 1
                      return nil
                  } else if type == .mouseMoved {
                      hold.passed += 1
                  }
                  return Unmanaged.passUnretained(event)
              }, userInfo: context),
              let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else { return false }
        self.window = window
        self.tap = tap
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        // The callback checks the deadline independently in case the main
        // run loop resumes late. Never extend the hold on a delayed send.
        let timer = Timer(fire: Date().addingTimeInterval(PointerHoldWindow.duration),
                          interval: 0, repeats: false) { [weak self] _ in
            self?.stop()
        }
        timeout = timer
        RunLoop.main.add(timer, forMode: .common)
        return true
    }

    func stop() {
        window = nil
        timeout?.invalidate()
        timeout = nil
        if let tap {
            self.tap = nil
            CFMachPortInvalidate(tap)
            if CommandLine.arguments.contains("--report-freeze") {
                print("Mouse freeze ended · held \(suppressed) · passed \(passed)")
                fflush(stdout)
            }
        }
    }

    deinit { stop() }
}
