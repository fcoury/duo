import AppKit

// Quartz measures Y down from the primary display's top. AppKit measures
// it up from that display's bottom, even when the Dell is a second screen.
func feedbackFrame(edge: DividerEdge, point: CGPoint, mainHeight: CGFloat) -> CGRect {
    let b = edge.bounds
    let size = min(48, b.width, b.height)
    let inset = min(128, b.width / 2)
    let x = edge.side == .left ? b.maxX - inset : b.minX + inset
    let margin = min(size / 2 + 36, b.height / 2)
    let y = min(max(point.y, b.minY + margin), b.maxY - margin)
    return CGRect(x: x - size / 2, y: mainHeight - y - size / 2, width: size, height: size)
}

struct FeedbackSettings: Equatable {
    enum Visual: String, CaseIterable { case off = "Off", chevron = "Chevron", portal = "Portal" }
    enum Sound: String, CaseIterable { case off = "Off", tick = "Tick", portal = "Portal" }
    var visual: Visual
    var sound: Sound
    var arrival: Bool

    var hasPortal: Bool { visual == .portal || sound == .portal }
    var enabled: Bool { visual != .off || sound != .off }

    init(visual: Visual, sound: Sound, arrival: Bool) {
        self.visual = visual
        self.sound = sound
        self.arrival = arrival
    }

    init(_ defaults: UserDefaults) {
        visual = defaults.string(forKey: "dividerVisual").flatMap(Visual.init(rawValue:))
            ?? (defaults.object(forKey: "showChevron") as? Bool == false ? .off : .chevron)
        sound = defaults.string(forKey: "dividerSound").flatMap(Sound.init(rawValue:))
            ?? (defaults.object(forKey: "playTick") as? Bool == false ? .off : .tick)
        arrival = defaults.bool(forKey: "dividerArrival")
    }

    func save(_ defaults: UserDefaults) {
        defaults.set(visual.rawValue, forKey: "dividerVisual")
        defaults.set(sound.rawValue, forKey: "dividerSound")
        defaults.set(arrival, forKey: "dividerArrival")
    }
}

// Use a single small, click-through surface. Its local origin is measured
// from the bottom left, while the input point is in global Quartz coordinates.
struct PortalPlacement {
    let frame: CGRect
    let center: CGPoint

    init(bounds: CGRect, side: DividerSide, point: CGPoint, mainHeight: CGFloat, arrival: Bool) {
        let anchor = CGPoint(x: arrival ? point.x : (side == .left ? bounds.maxX : bounds.minX), y: point.y)
        let area = arrival ? CGRect(x: anchor.x - 150, y: anchor.y - 150, width: 300, height: 300)
                           : CGRect(x: side == .left ? anchor.x - 198 : anchor.x,
                                    y: anchor.y - 178, width: 198, height: 356)
        let clipped = area.integral.intersection(bounds)
        frame = CGRect(x: clipped.minX, y: mainHeight - clipped.maxY,
                       width: clipped.width, height: clipped.height)
        center = CGPoint(x: anchor.x - clipped.minX, y: clipped.maxY - anchor.y)
    }
}

final class DividerFeedback {
    private enum Stage { case idle, charge, recognized, departure, arrival }
    private var stage = Stage.idle
    private var started: TimeInterval = 0
    private var timer: Timer?
    private var edge: DividerEdge?
    private var point = CGPoint.zero
    private var fraction = 0.0
    private let audio = PortalAudio()
    private lazy var tick = NSSound(data: Self.tickData())
    private let portal = PortalView(frame: .zero)
    private var panel: NSPanel?
    private var reduced = false
    private var settings = FeedbackSettings(.standard)
    private var recognitionTime = 0.0
    private var previewStart: TimeInterval?
    private var fixedPreviewEdge = false
    private let cursorPosition: () -> CGPoint?
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    init(cursorPosition: @escaping () -> CGPoint? = { CGEvent(source: nil)?.location }) {
        self.cursorPosition = cursorPosition
    }

    // The divider stays on the Dell. Vertical motion can continue after the
    // final horizontal HID sample, even while the monitor command is pending.
    private func followDivider(_ edge: DividerEdge) {
        guard !fixedPreviewEdge, let cursor = cursorPosition(), edge.bounds.contains(cursor) else { return }
        point.y = cursor.y
    }

    private func present(_ view: NSView, frame: CGRect) {
        let cue: NSPanel
        if let panel { cue = panel }
        else {
            cue = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
            cue.isOpaque = false
            cue.backgroundColor = .clear
            cue.level = .popUpMenu
            cue.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
            cue.ignoresMouseEvents = true
            cue.hidesOnDeactivate = false
            cue.animationBehavior = .none
            panel = cue
        }
        if cue.frame != frame { cue.setFrame(frame, display: false) }
        if cue.contentView !== view {
            cue.hasShadow = view !== portal
            view.frame = CGRect(origin: .zero, size: frame.size)
            cue.contentView = view
        }
        if !cue.isVisible {
            cue.alphaValue = 1
            cue.orderFrontRegardless()
        }
    }

    private func chevron(_ edge: DividerEdge, point: CGPoint, height: CGFloat) {
        let frame = feedbackFrame(edge: edge, point: point, mainHeight: height)
        if let panel, panel.isVisible, panel.contentView is NSImageView {
            if panel.frame != frame { panel.setFrame(frame, display: false) }
            return
        }
        let icon = NSImageView(frame: CGRect(origin: .zero, size: frame.size))
        let symbol = edge.side == .left ? "chevron.right" : "chevron.left"
        icon.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        icon.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 22, weight: .bold)
        icon.imageScaling = .scaleNone
        icon.contentTintColor = .white
        icon.wantsLayer = true
        icon.layer?.cornerRadius = frame.width / 2
        icon.layer?.backgroundColor = NSColor(white: 0.10, alpha: 0.93).cgColor
        icon.layer?.borderColor = NSColor(white: 1, alpha: 0.40).cgColor
        icon.layer?.borderWidth = 1
        present(icon, frame: frame)
    }

    // HID samples can arrive at 1000 Hz. Only draw the latest point on a frame.
    func charge(edge: DividerEdge, point: CGPoint, progress: Double) {
        guard progress >= 0.2 else {
            if stage == .charge, previewStart == nil { hide() }
            return
        }
        if stage != .idle && (stage != .charge || previewStart != nil) { hide() }
        if stage == .idle {
            guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
            self.edge = edge
            stage = .charge
            reduced = false
            startFrames()
        }
        self.point = point
        fraction = progress
        started = now
    }

    func recognize(edge: DividerEdge, point: CGPoint, settings: FeedbackSettings, simulate: Bool) {
        if stage != .charge || previewStart != nil { hide() }
        guard settings.enabled else { return }
        self.edge = edge
        self.point = point
        self.settings = settings
        reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if simulate { previewStart = now - DividerGesture.duration }
        beginRecognition()
        startFrames()
    }

    private func beginRecognition() {
        guard let edge else { return }
        stage = .recognized
        started = now
        recognitionTime = started
        if settings.sound == .portal { audio.play(.tick, side: edge.side) }
        if settings.sound == .tick { tick?.play() }
        drawFrame()
    }

    func depart() {
        guard stage == .recognized, let edge else { return }
        // Finish at the last handoff position, before Dock clearance or a
        // different input device can move the cursor on the outgoing Mac.
        if settings.visual != .off { followDivider(edge) }
        stage = .departure
        started = now
        if settings.sound == .portal { audio.play(.depart, side: edge.side) }
    }

    func arrive(edge: DividerEdge, point: CGPoint, settings: FeedbackSettings) {
        guard settings.arrival, settings.hasPortal else { return }
        hide()
        self.edge = edge
        self.point = point
        self.settings = settings
        reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        stage = .arrival
        started = now
        if settings.sound == .portal { audio.play(.arrive, side: edge.side) }
        drawFrame()
        startFrames()
    }

    // Preview uses the real renderer with a simulated 0.5 s departure and
    // the measured 2.93 s median handoff. It has no monitor or input callbacks.
    func preview(edge: DividerEdge, point: CGPoint, settings: FeedbackSettings) {
        hide()
        guard settings.enabled else { return }
        self.edge = edge
        self.point = point
        self.settings = settings
        reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        stage = .charge
        fixedPreviewEdge = true
        previewStart = now
        started = now
        startFrames()
    }

    private func startFrames() {
        guard timer == nil else { return }
        let source = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in self?.frame() }
        RunLoop.main.add(source, forMode: .common)
        timer = source
    }

    private func frame() {
        let time = now
        if let previewStart, let edge {
            let elapsed = time - previewStart - DividerGesture.duration
            if stage == .charge {
                if elapsed >= 0 { beginRecognition(); return }
                fraction = 1 + elapsed / DividerGesture.duration
                if settings.visual != .portal || reduced || fraction < 0.2 { return }
            } else if stage == .recognized && elapsed >= 0.5 {
                depart()
            } else if stage == .departure && elapsed >= 2.93 {
                if settings.arrival && settings.hasPortal, let p = cursorPosition() {
                    arrive(edge: edge, point: p, settings: settings)
                } else { hide() }
                return
            }
        }
        if stage == .charge && previewStart == nil && time - started > DividerGesture.maxGap { hide(); return }
        drawFrame()
    }

    private func drawFrame() {
        guard let edge else { return }
        let age = max(0, now - started)
        // A missing removal, cancellation or missed input report must never
        // leave an overlay visible or repeat an audio cue.
        if (!settings.hasPortal && stage != .charge && now - recognitionTime > 0.52) ||
            (stage == .recognized && age > 4) || (stage == .arrival && age > 0.75) ||
            (stage == .departure && age > 1.8 && previewStart == nil) { hide(); return }
        if stage != .charge && settings.visual != .portal {
            if settings.visual == .chevron, stage != .arrival {
                let elapsed = now - recognitionTime
                guard elapsed < 0.52 else {
                    if panel?.isVisible == true { panel?.orderOut(nil) }
                    return
                }
                if stage == .recognized { followDivider(edge) }
                if let screen = NSScreen.screens.first { chevron(edge, point: point, height: screen.frame.maxY) }
                panel?.alphaValue = min(1, (0.52 - elapsed) / 0.14)
            }
            return
        }
        if stage == .departure && (reduced || age > 1.8) {
            if panel?.isVisible == true { panel?.orderOut(nil) }
            return
        }
        let screens = NSScreen.screens
        guard let screen = screens.first else { return }
        let height = screen.frame.maxY
        var bounds = edge.bounds
        if stage == .arrival {
            // Sample on the first frame too. The pointer can already have
            // moved since the incoming receiver reported its first motion.
            point = cursorPosition() ?? point
            if !bounds.contains(point) {
                guard let target = screens.lazy.map({ screen in
                    let frame = screen.frame
                    return CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height)
                }).first(where: { $0.contains(point) }) else { hide(); return }
                bounds = target
            }
        } else if stage == .charge || stage == .recognized {
            followDivider(edge)
        }
        let placement = PortalPlacement(bounds: bounds, side: edge.side, point: point,
                                        mainHeight: height, arrival: stage == .arrival)
        portal.side = edge.side
        portal.centerPoint = placement.center
        switch stage {
        case .idle: return
        case .charge: portal.phase = .charge(fraction)
        case .recognized: portal.phase = reduced ? .still(false) : .open(age)
        case .departure: portal.phase = .depart(age)
        case .arrival: portal.phase = reduced ? .still(true) : .arrive(age)
        }
        present(portal, frame: placement.frame)
    }

    func invalidateLiveGesture() {
        if previewStart == nil { hide() }
    }

    func hide() {
        timer?.invalidate()
        timer = nil
        stage = .idle
        previewStart = nil
        fixedPreviewEdge = false
        edge = nil
        panel?.orderOut(nil)
        audio.stop()
        if tick?.isPlaying == true { tick?.stop() }
    }

    deinit { hide() }

    // An 80 ms, low-amplitude mono PCM tick on the normal audio output.
    // Ramp in and decay to silence to avoid abrupt clicks at either end.
    private static func tickData() -> Data {
        let rate: UInt32 = 48_000
        let count = rate * 80 / 1_000
        var wave = Data()
        func write<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { wave.append(contentsOf: $0) }
        }
        wave.append(contentsOf: "RIFF".utf8)
        write(36 + count * 2)
        wave.append(contentsOf: "WAVEfmt ".utf8)
        write(UInt32(16))
        write(UInt16(1)) // PCM
        write(UInt16(1)) // mono
        write(rate)
        write(rate * 2)
        write(UInt16(2))
        write(UInt16(16))
        wave.append(contentsOf: "data".utf8)
        write(count * 2)
        for i in 0..<count {
            let t = Double(i) / Double(rate)
            let envelope = min(1, t / 0.003) * exp(-80 * t)
            let phase = 2 * Double.pi * 950 * t
            write(Int16(4_800 * envelope * (sin(phase) + 0.25 * sin(2 * phase))))
        }
        return wave
    }
}
