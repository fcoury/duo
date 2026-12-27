import AppKit
import SwiftUI
import Carbon.HIToolbox
import ApplicationServices
import ServiceManagement

// Check the running app's effective access, independent of whether desktop
// memory or the divider observer is currently enabled.
enum DuoPermission: String, CaseIterable {
    case mouse = "Input Monitoring"
    case accessibility = "Accessibility"

    var allowed: Bool {
        switch self {
        case .mouse: return HubMouse.allowed
        case .accessibility: return AXIsProcessTrusted()
        }
    }

    var purpose: String {
        switch self {
        case .mouse: return "Detect pushes from the shared mouse."
        case .accessibility: return "Restore windows, freeze the shared mouse and clear the Dock."
        }
    }

    func openSettings() {
        let pane: String
        switch self {
        case .mouse:
            if !allowed { HubMouse.requestAccess() }
            pane = "Privacy_ListenEvent"
        case .accessibility:
            if !allowed {
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            }
            pane = "Privacy_Accessibility"
        }
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?" + pane)!)
    }
}

final class Controls: ObservableObject {
    let practice = CommandLine.arguments.contains("--practice") ? Practice() : nil
    private let defaults = UserDefaults.standard
    @Published private(set) var left: Port
    @Published private(set) var right: Port
    @Published var live: Bool {
        didSet {
            if practice == nil { defaults.set(live, forKey: "live") }
            if !live && dividerMode == .live { dividerMode = .test }
            message = ""
            onModeChanged?()
        }
    }
    @Published var confirm = false
    @Published var help = false
    @Published var permissionHelp = false
    @Published var busy = false
    @Published var state: State?
    @Published var message = ""
    @Published var failed = false
    @Published var shortcutError = ""
    @Published var registered = Set<Action>()
    @Published var editingShortcuts = false
    @Published private(set) var shortcuts = Shortcuts.read(.standard)
    @Published private(set) var recording: Port?
    @Published var recordingError = ""
    private var keyMonitor: Any?

    private func endRecording() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        recording = nil
    }

    func stopRecording() {
        guard recording != nil else { return }
        endRecording()
        onModeChanged?()
    }

    func record(_ port: Port) {
        endRecording()
        recordingError = ""
        recording = port
        onModeChanged?() // Pause global bindings so an existing chord can be recorded safely.
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.recording == port else { return event }
            if event.keyCode == kVK_Escape {
                self.stopRecording()
            } else if !event.isARepeat {
                do { self.assign(try Shortcut.record(event), to: port) }
                catch { self.recordingError = error.localizedDescription }
            }
            return nil
        }
    }

    func assign(_ shortcut: Shortcut?, to port: Port) {
        let previous = shortcuts
        endRecording()
        recordingError = ""
        do {
            try shortcuts.assign(shortcut, to: port)
            onModeChanged?()
            if live, let shortcut, !registered.contains(.input(port)) {
                throw Problem(shortcut.label + " is unavailable. Choose another shortcut.")
            }
            if practice == nil { try shortcuts.save(defaults) }
        } catch {
            shortcuts = previous
            onModeChanged?()
            recordingError = error.localizedDescription
        }
    }
    @Published private(set) var loginStatus: SMAppService.Status = .notRegistered
    @Published private(set) var loginError = ""

    func refreshLoginStatus() {
        guard practice == nil else { return }
        let current = LoginItem.status
        if current != loginStatus { loginError = "" }
        loginStatus = current
    }

    func changeLoginItem(_ enabled: Bool) {
        guard practice == nil else { return }
        loginError = ""
        do { try LoginItem.set(enabled: enabled) }
        catch { loginError = error.localizedDescription }
        loginStatus = LoginItem.status
    }
    var onModeChanged: (() -> Void)?
    var onFailure: (() -> Void)?
    var onLiveSuccess: (() -> Void)?
    // Reopening the controls while a switch settles should keep them open.
    var presentation = 0
    var pair: Pair { Pair(left: left, right: right) }
    var history = [String]()
    private let queue = DispatchQueue(label: "local.dell-duo.control", qos: .userInitiated)
    private let desktop = DesktopMemory()
    private let watcher = DisplayWatcher()
    private let divider = DividerMonitor()
    private let feedback = DividerFeedback()
    @Published var cues = FeedbackSettings(.standard) {
        didSet {
            feedback.hide()
            if practice == nil { cues.save(defaults) }
        }
    }
    @Published var freezeMouse = UserDefaults.standard.bool(forKey: "freezeMouse") {
        didSet {
            if !freezeMouse { divider.releasePointer() }
            if practice == nil { defaults.set(freezeMouse, forKey: "freezeMouse") }
        }
    }
    @Published var dividerMode: DividerMode = .off {
        didSet {
            guard practice == nil, oldValue != dividerMode else { return }
            defaults.set(dividerMode.rawValue, forKey: "dividerMode")
            configureDivider()
        }
    }
    @Published private(set) var dividerStatus = ""
    @Published private(set) var testPushes = 0

    func configureDivider() {
        guard practice == nil else { return }
        divider.stop()
        feedback.hide()
        testPushes = 0
        if dividerMode != .off {
            divider.report = { [weak self] note in
                if self?.dividerStatus != note { self?.dividerStatus = note }
            }
            divider.pushed = { [weak self] in self?.push($0, $1, edge: $2, point: $3) }
            divider.progress = { [weak self] edge, point, progress in
                guard let self, self.cues.visual == .portal, self.canPush else { return }
                self.feedback.charge(edge: edge, point: point, progress: progress)
            }
            divider.departed = { [weak self] in self?.feedback.depart() }
            divider.wantsArrival = { [weak self] in
                guard let self else { return false }
                return self.dividerMode == .live && self.live && self.cues.arrival && self.cues.hasPortal
            }
            divider.arrived = { [weak self] edge, point in
                guard let self else { return }
                self.feedback.arrive(edge: edge, point: point, settings: self.cues)
            }
            divider.invalidated = { [weak self] in self?.feedback.invalidateLiveGesture() }
            divider.start()
        }
        observeRoutes()
    }

    @Published var editingScripts = false
    @Published var scriptStatus = ""
    @Published var eventScripts = false {
        didSet {
            guard practice == nil, oldValue != eventScripts else { return }
            defaults.set(eventScripts, forKey: "eventScripts")
            observeRoutes()
        }
    }
    let hooks = EventHooks()
    private let scriptQueue = DispatchQueue(label: "local.dell-duo.scripts", qos: .utility)
    private var transitions = DisplayTransitions()
    private var latestRoute: VideoRoute?

    func runScripts(_ event: DisplayEvent) {
        guard practice == nil, eventScripts else { return }
        queue.async { self.submit(DisplaySample(event: event, route: self.latestRoute)) }
    }

    private func submit(_ sample: DisplaySample) {
        scriptQueue.async { [self] in
            let result = hooks.run(sample)
            DispatchQueue.main.async {
                self.scriptStatus = result
                self.history = Array((self.history + [result]).suffix(80))
                self.defaults.set(result, forKey: "lastScriptStatus")
            }
        }
    }

    private func observeRoutes() {
        let remember = self.remember, detect = dividerMode != .off
        let scripts = eventScripts
        queue.async { [self] in
            if scripts {
                watcher.usage = { [weak self] sample in
                    guard let self else { return }
                    self.latestRoute = sample?.route
                    if let change = self.transitions.observe(sample) { self.submit(change) }
                }
            } else {
                watcher.usage = nil
                transitions = DisplayTransitions()
                latestRoute = nil
            }
            guard remember || detect || scripts else {
                self.watcher.observeRoutes(on: self.queue, nil)
                return
            }
            self.watcher.observeRoutes(on: self.queue) { [weak self] route in
                guard let self else { return }
                if detect { DispatchQueue.main.async { self.divider.observe(route, pair: self.pair) } }
                if remember { self.desktop.tick(route) }
            }
        }
    }

    func previewCues() {
        let side = state?.route.dividerSide(pair: pair) ?? .right
        let dell = try? MacScreens.read().geometry.screens.first { $0.key.hasPrefix("Dell-") }?.value.bounds
        let bounds = dell ?? CGDisplayBounds(CGMainDisplayID())
        let edge = DividerEdge(side: side, bounds: bounds, neighbors: [])
        let point = CGPoint(x: side == .left ? bounds.maxX - 1 : bounds.minX, y: bounds.midY)
        feedback.preview(edge: edge, point: point, settings: cues)
    }

    private var canPush: Bool {
        !busy && !editingScripts && !editingShortcuts && !help && !confirm && practice == nil &&
            (dividerMode == .test || (dividerMode == .live && live && !coolingDown))
    }

    private func push(_ route: VideoRoute, _ time: Double, edge: DividerEdge, point: CGPoint) {
        guard canPush else { return }
        switch dividerMode {
        case .off: return
        case .test:
            guard divider.cancellationReason(time) == nil else { return }
            testPushes += 1
        case .live:
            if !divider.prepareHandoff(freeze: freezeMouse) {
                history.append("Mouse freeze unavailable. Continuing without it.")
            }
            let request = DividerRequest(route: route) { [weak self] in
                DispatchQueue.main.sync {
                    guard let self, self.live, self.dividerMode == .live else { return "Live switching is off." }
                    return self.divider.cancellationReason(time)
                }
            }
            run(.toggle, automatic: request)
        }
        // Acknowledge recognition before the queued monitor checks finish.
        feedback.recognize(edge: edge, point: point, settings: cues, simulate: dividerMode == .test)
    }
    @Published private(set) var disconnected = false
    @Published private(set) var connectionStatus = ""
    @Published private(set) var connectionError = false
    @Published var disconnectWhenHidden: Bool {
        didSet {
            guard practice == nil else { return }
            defaults.set(disconnectWhenHidden, forKey: "disconnectWhenHidden")
            watchDisplay()
        }
    }

    func watchDisplay() {
        guard practice == nil else { return }
        let enabled = disconnectWhenHidden
        queue.async { [self] in
            watcher.report = { [weak self] note, error in
                guard let self else { return }
                let disconnected = self.watcher.disconnected
                DispatchQueue.main.async {
                    guard self.connectionStatus != note || self.connectionError != error ||
                          self.disconnected != disconnected else { return }
                    self.connectionStatus = note
                    self.connectionError = error
                    self.disconnected = disconnected
                    if CommandLine.arguments.contains("--report-connection") {
                        print("Connection · disconnected=\(disconnected) · error=\(error) · \(note)")
                        fflush(stdout)
                    }
                }
            }
            watcher.setEnabled(enabled, on: queue)
        }
    }

    func reconnectDell() {
        guard !busy, practice == nil, disconnected else { return }
        busy = true
        queue.async {
            self.watcher.reconnect()
            DispatchQueue.main.async {
                self.busy = false
                if self.connectionError { self.onFailure?() }
            }
        }
    }

    func shutdown(_ completion: @escaping () -> Void) {
        divider.stop()
        queue.async {
            self.watcher.shutdown()
            DispatchQueue.main.async { completion() }
        }
    }

    @Published var desktopStatus = ""
    @Published private(set) var desktopPaused = true
    @Published var windowsEnabled = false
    @Published var remember = UserDefaults.standard.object(forKey: "remember") as? Bool ?? true {
        didSet {
            defaults.set(remember, forKey: "remember")
            trackDesktop()
        }
    }

    func trackDesktop() {
        guard practice == nil else { return }
        let enabled = remember
        desktopPaused = true
        queue.async { [self] in
            self.desktop.report = { [weak self] note, access in
                guard let paused = self?.desktop.paused else { return }
                DispatchQueue.main.async {
                    guard let self else { return }
                    if self.desktopPaused != paused { self.desktopPaused = paused }
                    if self.desktopStatus != note {
                        self.desktopStatus = note
                        self.defaults.set(note, forKey: "lastDesktopStatus")
                    }
                    if self.windowsEnabled != access { self.windowsEnabled = access }
                }
            }
            desktop.setEnabled(enabled)
        }
        observeRoutes()
    }

    func desktopAction(restore: Bool) {
        guard !busy, practice == nil, remember else { return }
        busy = true
        queue.async {
            self.desktop.manual(restoreSaved: restore)
            DispatchQueue.main.async { self.busy = false }
        }
    }

    private var lastSwitch: TimeInterval = -10
    private var coolingDown: Bool { ProcessInfo.processInfo.systemUptime - lastSwitch < 2 }

    init() {
        left = Port(rawValue: UInt16(clamping: defaults.integer(forKey: "left"))) ?? .thunderbolt
        right = Port(rawValue: UInt16(clamping: defaults.integer(forKey: "right"))) ?? .dp1
        live = defaults.bool(forKey: "live")
        eventScripts = practice == nil && defaults.bool(forKey: "eventScripts")
        scriptStatus = defaults.string(forKey: "lastScriptStatus") ?? ""
        disconnectWhenHidden = practice == nil ? defaults.bool(forKey: "disconnectWhenHidden") : false
        if practice != nil { left = .thunderbolt; right = .dp1; live = true }
        else if let mode = defaults.string(forKey: "dividerMode").flatMap(DividerMode.init(rawValue:)) {
            dividerMode = mode == .live && !live ? .test : mode
        }
    }

    func select(_ port: Port, onLeft: Bool) {
        guard !busy, practice == nil else { return }
        live = false
        if onLeft {
            if port == right { right = left }
            left = port
        } else {
            if port == left { left = right }
            right = port
        }
        defaults.set(Int(left.rawValue), forKey: "left")
        defaults.set(Int(right.rawValue), forKey: "right")
        divider.reset()
    }

    func run(_ action: Action? = nil, automatic: DividerRequest? = nil) {
        guard !busy else { return }
        if action != nil && coolingDown { return }
        let pair = self.pair, live = self.live, presentation = self.presentation
        busy = true
        if automatic == nil, action != nil {
            feedback.hide()
            divider.reset()
        }
        message = ""
        failed = false
        queue.async {
            var log = ["\(Date())  " + (self.practice != nil ? "Practice" : live ? "Live" : "Preview") + " · " + (action?.title(pair) ?? "Refresh")]
            let result = Result { () throws -> Outcome in
                if automatic != nil { log.append("Divider push") }
                let monitor: DisplayLink
                if let practice = self.practice { monitor = practice }
                else { monitor = Monitor() }
                if let action {
                    return try perform(action, pair: pair, on: monitor, live: live, automatic: automatic,
                                       beforeVideo: self.desktop.beforeSwitch, trace: { log.append($0) })
                }
                let state = try monitor.snapshot()
                log.append(state.report)
                return Outcome(state: state, note: "", sent: [])
            }
            DispatchQueue.main.async { [entries = log] in
                self.busy = false
                if automatic == nil, action != nil { self.divider.reset() }
                switch result {
                case .success(let outcome):
                    self.state = outcome.state
                    if let practice = self.practice {
                        self.message = "Simulated USB owner · " + practice.owner.name
                    } else {
                        self.message = outcome.note
                        if let automatic, outcome.sent == [.usb], self.dividerMode == .live, self.live {
                            self.divider.switchSent(on: automatic.route)
                        }
                        if automatic == nil, live, action != nil, presentation == self.presentation {
                            self.onLiveSuccess?()
                        }
                    }
                case .failure(let error):
                    self.failed = true
                    self.message = error.localizedDescription
                    if automatic != nil {
                        self.divider.reset("The automatic USB switch failed.")
                        self.feedback.hide()
                        NSLog("Divider: %@", error.localizedDescription)
                    }
                    self.state = nil
                    if action != nil && automatic == nil { self.onFailure?() }
                }
                if live && action == .toggle { self.lastSwitch = ProcessInfo.processInfo.systemUptime }
                self.history = Array((self.history + entries + [self.message]).suffix(80))
            }
        }
    }
}

struct Panel: View {
    @ObservedObject var c: Controls

    func selector(_ left: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(left ? "Left Mac" : "Right Mac").font(.caption).foregroundStyle(.secondary)
            Picker(left ? "Left input" : "Right input",
                   selection: Binding(get: { left ? c.left : c.right }, set: { c.select($0, onLeft: left) })) {
                ForEach(Port.allCases, id: \.self) { Text($0.name).tag($0) }
            }.labelsHidden()
        }
    }

    func tile(_ a: Action, _ title: String, _ symbol: String) -> some View {
        Button { c.run(a) } label: {
            HStack(spacing: 6) {
                Image(systemName: symbol).foregroundStyle(.tint)
                Text(title).fontWeight(.medium)
                Spacer(minLength: 2)
                if c.registered.contains(a), let shortcut = c.shortcuts[a] {
                    Text(shortcut.label).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 4).frame(maxWidth: .infinity, minHeight: 36)
        }.buttonStyle(.bordered).help(a.title(c.pair))
    }

    func pane(_ port: Port?, inset: Bool = false, trailing: CGFloat = 0) -> some View {
        VStack(spacing: inset ? 3 : 6) {
            if !inset { Image(systemName: "laptopcomputer").font(.title2) }
            Text(port?.name ?? "Unknown input").font(inset ? .caption : .body).fontWeight(.semibold)
            Text(port != nil && c.state?.arrival == port ? "This Mac" : "Video input").font(.caption)
        }
        .padding(.trailing, trailing)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.white)
        .background(port == c.left ? Color(red:0.12,green:0.29,blue:0.51) : Color(red:0.17,green:0.41,blue:0.40))
    }

    @ViewBuilder var picture: some View {
        if let state = c.state, let mode = state.mode {
            if mode.isPIP {
                let width: CGFloat = mode == .pipSmall ? 118 : 164
                ZStack(alignment: .bottomTrailing) {
                    pane(state.main, trailing: width)
                    pane(state.sub, inset: true)
                        .frame(width: width, height: mode == .pipSmall ? 48 : 68)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).stroke(.white.opacity(0.8), lineWidth: 1))
                        .padding(8)
                }
                .help("The inset shows the second input. Its position here is illustrative.")
            } else {
                HStack(spacing: 3) {
                    pane(state.main)
                    if mode == .split { pane(state.sub) }
                }
            }
        } else {
            Image(systemName: "display").font(.largeTitle).frame(maxWidth:.infinity).foregroundStyle(.secondary)
        }
    }

    var connectionControls: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Toggle("Disconnect Dell when this Mac is hidden", isOn: $c.disconnectWhenHidden)
                    .toggleStyle(.checkbox)
                    .help("Remove the Dell from this Mac’s desktop when another input takes over. Reconnect automatically when this Mac is visible again.")
                Spacer()
                Button("Reconnect Dell") { c.reconnectDell() }
                    .disabled(!c.disconnected)
                    .help("Restore this Mac’s desktop connection without switching the Dell’s video input.")
            }
            if !c.connectionStatus.isEmpty && (c.disconnectWhenHidden || c.disconnected || c.connectionError) {
                Text(c.connectionStatus).font(.caption).foregroundStyle(c.connectionError ? Color.red : Color.secondary)
            }
        }.controlSize(.small)
    }

    var memoryControls: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Toggle("Remember this Mac’s desktop", isOn: $c.remember)
                    .toggleStyle(.checkbox)
                    .help("Restore after a video change from either Mac, even when monitor controls are in preview.")
                Spacer()
                Button("Save") { c.desktopAction(restore: false) }.disabled(!c.remember || c.disconnected || c.desktopPaused)
                    .help("Replace the layout for the current displays and mode.")
                Button("Restore") { c.desktopAction(restore: true) }.disabled(!c.remember || c.disconnected || c.desktopPaused)
                    .help("Apply the saved local layout for this mode.")
            }
            if c.remember && !c.disconnected {
                Text(c.desktopStatus).font(.caption).foregroundStyle(.secondary)
                if !c.windowsEnabled {
                    Text("Displays only · Window restoration is unavailable.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if !c.desktopPaused {
                    Text("Window restoration on · visible windows only").font(.caption).foregroundStyle(.secondary)
                }
            }
        }.controlSize(.small)
    }

    private var monitorControls: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.practice == nil ? "Dell U5226KW" : "Practice · simulated Dell").font(.title2.bold())
                    Text(c.busy ? "Reading the Dell…" : c.state?.summary ?? "Display state unavailable")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if c.busy { ProgressView().controlSize(.small) }
                Button { c.run() } label: { Image(systemName:"arrow.clockwise") }
                    .help("Refresh display state").accessibilityLabel("Refresh")
            }
            picture.frame(height:100).background(Color.primary.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius:10))
            HStack(spacing:12) { selector(true); selector(false) }.disabled(c.practice != nil)
            Divider()
            HStack {
                Text(c.practice != nil ? "Practice · no hardware access" : c.live ? "Control the monitor" : "Monitor preview").font(.headline)
                Spacer()
                if c.practice == nil { Toggle("Live controls", isOn: Binding(get:{ c.live },set:{ value in
                    if value { c.confirm = true } else { c.live = false }
                })).toggleStyle(.switch).controlSize(.small) }
            }
            VStack(spacing:7) {
                HStack(spacing:7) {
                    tile(.split, "Equal split", "rectangle.split.2x1")
                    tile(.pip, "Picture in Picture", "pip")
                }
                HStack(spacing:7) {
                    tile(.left, "Full left", "rectangle.lefthalf.filled")
                    tile(.right, "Full right", "rectangle.righthalf.filled")
                }
                if c.state?.mode?.isPIP == true {
                    HStack(spacing:7) {
                        tile(.toggle, "Switch USB", "keyboard")
                        tile(.swap, "Swap pictures", "arrow.left.arrow.right")
                    }
                } else {
                    tile(.toggle, "Switch keyboard & mouse", "keyboard")
                }
            }
            Text(c.message.isEmpty ? hint : c.message)
                .font(.callout).foregroundStyle(c.failed ? Color.red : Color.secondary)
                .frame(maxWidth:.infinity, minHeight:44, alignment:.topLeading).textSelection(.enabled)
            if !c.shortcutError.isEmpty { Text(c.shortcutError).foregroundStyle(.red) }
        }.frame(width: 416)
    }

    private var macSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("This Mac").font(.title2.bold())
                Spacer()
                Button("Event scripts…") { c.editingScripts = true }.controlSize(.small)
            }
            dividerControls
            Divider()
            connectionControls
            memoryControls
            HStack {
                Toggle("Open at login on this Mac",
                       isOn: Binding(get: { c.loginStatus == .enabled }, set: c.changeLoginItem))
                    .toggleStyle(.checkbox)
                    .help("Start Dell Duo in the menu bar when you sign in. The other Mac has its own setting.")
                Spacer()
                Button("Input shortcuts…") { c.editingShortcuts = true }
            }.controlSize(.small)
            if c.loginStatus == .requiresApproval || !c.loginError.isEmpty {
                HStack {
                    Text(c.loginStatus == .requiresApproval ? "Approve Dell Duo in Login Items." : c.loginError)
                        .font(.caption)
                    Button("Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }.controlSize(.small)
            }
            Divider()
            permissionControls
        }.frame(width: 416)
    }

    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .top, spacing: 20) {
                monitorControls
                if c.practice == nil {
                    Divider()
                    macSettings
                }
            }
            Divider()
            HStack {
                Button("Setup & recovery") { c.help = true }
                Spacer()
                if c.practice == nil,
                   let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                   let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String {
                    Text("Dell Duo \(version) · Build \(build)")
                        .font(.caption).foregroundStyle(.secondary)
                        .help(Bundle.main.bundlePath)
                    Spacer()
                }
                Button("Copy diagnostics") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(c.history.joined(separator:"\n"), forType:.string)
                }.disabled(c.history.isEmpty)
            }
        }
        .padding(22).fixedSize()
        .disabled(c.busy)
        .sheet(isPresented: $c.editingScripts) { ScriptSettings(c: c) }
        .sheet(isPresented: $c.editingShortcuts, onDismiss: c.stopRecording) {
            InputShortcuts(c: c)
        }
        .alert("Enable live controls?", isPresented: $c.confirm) {
            Button("Enable") { c.live = true }
            Button("Cancel", role:.cancel) {}
        } message: {
            Text("Check both video feeds and USB assignments first. Actions and global shortcuts can blank the screen or disconnect USB devices. Eject drives on the hub. Enabling alone changes nothing on the Dell. This preference is saved on this Mac.")
        }
        .sheet(isPresented: $c.help) {
            VStack(alignment:.leading, spacing:14) {
                Text("Connect both Macs directly").font(.title2.bold())
                Text("1. Connect one Mac to the Dell’s Thunderbolt upstream. Connect the other to DisplayPort or HDMI and USB-C 2 upstream.")
                Text("2. Plug your keyboard and mouse into the Dell. In its USB menu, assign the second video input to USB-C 2. Enable DDC/CI and turn off Screen Partition.")
                Text("3. Choose the same left and right inputs on both Macs. Enable live controls on each. Changing either input returns this Mac to preview.")
                Text("Picture in Picture").font(.headline)
                Text("Duo starts with a small inset. If PIP is already active, Duo keeps its size. Use Swap pictures to exchange the inputs or Switch USB to move the keyboard and mouse.")
                Text("Remember this Mac’s desktop").font(.headline)
                Text("Arrange full screen and equal split once. Duo remembers them even in preview and pauses desktop memory in PIP. Allow Accessibility on each Mac to move open windows.")
                Text("Reconnect Dell").font(.headline)
                Text("Automatic disconnection applies only to this Mac, even in preview. Use Reconnect Dell in the menu bar to keep the Dell connected until this Mac is visible again.")
                Text("If you lose control").font(.headline)
                Text("Use a laptop trackpad. On the Dell joystick, turn PIP/PBP off and select Thunderbolt. In split or PIP, use USB Switch to move the hub back.")
                Button("Done") { c.help = false }.keyboardShortcut(.defaultAction)
            }.padding(24).frame(width:370).fixedSize(horizontal:false, vertical:true)
        }
    }

    private var permissionControls: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text("Permissions on this Mac").font(.headline)
                Spacer()
                Button { c.permissionHelp.toggle() } label: { Image(systemName: "questionmark.circle") }
                    .buttonStyle(.plain).accessibilityLabel("Permission help")
                    .popover(isPresented: $c.permissionHelp) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Allow Dell Duo in System Settings").font(.headline)
                            Text("Choose Request and enable Dell Duo. Accept Quit & Reopen if macOS asks.")
                            Text("Already enabled? Reopen Duo. If access is still missing, remove only the Dell Duo entry and add this copy again.")
                            Text(Bundle.main.bundlePath).font(.caption).textSelection(.enabled)
                            Button("Show this copy in Finder") {
                                NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                            }
                        }.padding(16).frame(width: 320).fixedSize(horizontal: false, vertical: true)
                    }
            }
            // Keep these rows current even while Settings has focus. The
            // preflight checks never prompt or open the mouse device.
            TimelineView(.periodic(from: .now, by: 2)) { _ in
                VStack(alignment: .leading, spacing: 9) {
                    ForEach(DuoPermission.allCases, id: \.self) { permission in
                        permissionRow(permission)
                    }
                }
            }
        }.controlSize(.small)
    }

    private func permissionRow(_ permission: DuoPermission) -> some View {
        let allowed = permission.allowed
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(permission.rawValue).fontWeight(.medium)
                Text(permission.purpose).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: permission.openSettings) {
                Group {
                    if allowed { Label("Granted", systemImage: "checkmark").foregroundStyle(.green) }
                    else { Text("Request…") }
                }.frame(width: 72)
            }
            .accessibilityLabel(allowed ? "Review " + permission.rawValue : "Request " + permission.rawValue)
            .help("Open " + permission.rawValue + " in System Settings.")
        }
    }

    private var dividerControls: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("Push at divider", selection: Binding(get: { c.dividerMode }, set: { mode in
                if mode != .live || c.live { c.dividerMode = mode }
            })) {
                ForEach(DividerMode.allCases, id: \.self) { mode in
                    Text(mode.rawValue).tag(mode).disabled(mode == .live && !c.live)
                }
            }.pickerStyle(.segmented)
            Text("In equal split, push for ½ second. Switch USB moves the whole hub, including drives, and requires Live controls.")
                .foregroundStyle(.secondary).font(.caption)
            if c.dividerMode != .off {
                HStack {
                    Picker("Visual", selection: $c.cues.visual) {
                        ForEach(FeedbackSettings.Visual.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.frame(width: 139)
                    Picker("Sound", selection: $c.cues.sound) {
                        ForEach(FeedbackSettings.Sound.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }.frame(width: 139)
                    Spacer()
                    Button("Preview", action: c.previewCues)
                        .disabled(!c.cues.enabled)
                        .help("Play the selected effects on this Mac without switching USB.")
                }
                if c.cues.hasPortal {
                    Toggle("Highlight returning mouse", isOn: $c.cues.arrival)
                        .toggleStyle(.checkbox)
                        .help("Play the selected Portal effects on first movement after USB reconnects, including manual switches.")
                }
                if c.dividerMode == .live {
                    Toggle("Freeze shared mouse during handoff", isOn: $c.freezeMouse)
                        .toggleStyle(.checkbox)
                        .help("Hold only the shared mouse from the cue until USB leaves, for up to two seconds. Requires Accessibility. The trackpad stays available.")
                }
                HStack {
                    Text(c.dividerStatus).font(.caption)
                    Spacer()
                    if c.dividerMode == .test {
                        Text("Pushes detected · \(c.testPushes)").font(.caption.monospacedDigit())
                    }
                }
            }
        }.controlSize(.small)
    }

    private var hint: String {
        if !c.live { return "Choose an action to preview its monitor commands." }
        if c.state?.mode?.isPIP == true {
            return "Switch USB moves the keyboard and mouse. Swap pictures keeps USB on the same Mac."
        }
        return "Switch USB in PIP or equal split to move the keyboard and mouse."
    }
}

struct InputShortcuts: View {
    @ObservedObject var c: Controls

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Input shortcuts").font(.title2.bold())
            Text("Select an input full screen, regardless of which side it’s on. Changes apply only to this Mac.")
                .foregroundStyle(.secondary)
            Divider()
            ForEach(Port.allCases, id: \.self) { port in
                let key = c.shortcuts[.input(port)]
                let recording = c.recording == port
                HStack {
                    Text(port.name)
                    Spacer()
                    Button {
                        if recording { c.stopRecording() }
                        else { c.record(port) }
                    } label: {
                        Text(recording ? "Press keys…" : key?.label ?? "Record…")
                            .frame(width: 104)
                    }
                    .accessibilityLabel("Shortcut for " + port.name)
                    .accessibilityValue(key?.label ?? "Unassigned")
                    Button { c.assign(nil, to: port) } label: {
                        Image(systemName: "xmark.circle")
                    }.buttonStyle(.borderless).disabled(key == nil)
                        .help("Clear shortcut").accessibilityLabel("Clear " + port.name + " shortcut")
                }
            }
            Divider()
            if c.recording != nil {
                Text("Press a shortcut or Esc to cancel. Global shortcuts are paused.")
            } else if !c.live {
                Text("Turn on Live controls to use these shortcuts.")
            } else {
                Text("Assign connected inputs only. A port without a signal may show a blank screen.")
                    .foregroundStyle(.secondary)
            }
            if !c.recordingError.isEmpty || !c.shortcutError.isEmpty {
                Text(c.recordingError.isEmpty ? c.shortcutError : c.recordingError).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Done") { c.stopRecording(); c.editingShortcuts = false }
                    .keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 390).fixedSize(horizontal: false, vertical: true)
            .onAppear { c.recordingError = "" }
    }
}

final class ControlsWindow: NSWindow {
    // A taller status message can otherwise push the footer below the screen.
    func keepOnScreen() {
        guard !isMiniaturized, let visible = (screen ?? NSScreen.main)?.visibleFrame else { return }
        let x = max(visible.minX, min(frame.minX, visible.maxX - frame.width))
        let y = min(visible.maxY - frame.height, max(frame.minY, visible.minY))
        let origin = NSPoint(x: x, y: y)
        if origin != frame.origin { setFrameOrigin(origin) }
    }

    // SwiftUI controls can consume Escape without forwarding cancelOperation.
    // Handle it only in the controls window, never in a sheet or other app.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == kVK_Escape,
           event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
           attachedSheet == nil {
            close()
            return
        }
        super.sendEvent(event)
    }
}

final class Desktop: NSObject, NSApplicationDelegate, NSMenuDelegate, NSWindowDelegate {
    let controls = Controls()
    let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    private var window: ControlsWindow?
    private var minimizing = false

    private func makeWindow() -> ControlsWindow {
        // The fixed-size root supplies matching minimum and maximum sizes.
        // AppKit follows its natural height when controls or messages change.
        let hosting = NSHostingController(rootView: Panel(c: controls))
        hosting.sizingOptions = .standardBounds
        let window = ControlsWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable],
                                    backing: .buffered, defer: false)
        window.contentViewController = hosting
        window.title = "Dell Duo"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.setContentSize(hosting.view.fittingSize)
        window.center()
        return window
    }
    private var keys = [UInt32: (ref: EventHotKeyRef, action: Action)]()
    private var nextKeyID: UInt32 = 0
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x44554f31

    func applicationDidFinishLaunching(_ notification: Notification) {
        let quiet = LoginItem.isLoginLaunch(NSAppleEventManager.shared().currentAppleEvent)
            || CommandLine.arguments.contains("--background")
        item.button?.image = NSImage(systemSymbolName:"rectangle.split.2x1", accessibilityDescription:"Dell Duo")
        item.button?.toolTip = "Dell Duo"
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        controls.onFailure = { [weak self] in self?.present() }
        controls.onLiveSuccess = { [weak self] in self?.dismissControls() }
        controls.onModeChanged = { [weak self] in self?.registerKeys() }
        registerKeys()
        if CommandLine.arguments.contains("--report-shortcuts") {
            for action in Action.allCases where controls.registered.contains(action) {
                print(controls.shortcuts[action]!.label, action.title(controls.pair))
            }
            if !controls.shortcutError.isEmpty { print(controls.shortcutError) }
            fflush(stdout)
        }
        controls.trackDesktop()
        if controls.dividerMode != .off { controls.configureDivider() }
        controls.watchDisplay()
        if !quiet { showPanel() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard controls.disconnectWhenHidden || controls.disconnected else { return .terminateNow }
        // Screen reads on the control queue may need the main thread.
        controls.shutdown { sender.reply(toApplicationShouldTerminate: true) }
        return .terminateLater
    }

    func applicationDidBecomeActive(_ notification: Notification) { controls.refreshLoginStatus() }

    func applicationDidResignActive(_ notification: Notification) {
        controls.stopRecording()
    }

    func windowWillMiniaturize(_ notification: Notification) { minimizing = true }
    func windowDidMiniaturize(_ notification: Notification) { minimizing = false }
    func windowDidResize(_ notification: Notification) { window?.keepOnScreen() }

    private func dismissControls() {
        guard let window, window.isVisible, !minimizing, !window.isMiniaturized, window.attachedSheet == nil,
              !controls.help, !controls.editingScripts, !controls.confirm, !controls.editingShortcuts else { return }
        window.close()
    }

    func windowWillClose(_ notification: Notification) {
        minimizing = false
        // Wait until AppKit finishes closing. If the window reopened in the
        // meantime, it still needs its Dock icon.
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window, !window.isVisible, !window.isMiniaturized else { return }
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return true
    }
    func present() {
        controls.presentation += 1
        controls.refreshLoginStatus()
        if window == nil { window = makeWindow() }
        if NSApp.activationPolicy() != .regular { NSApp.setActivationPolicy(.regular) }
        NSApp.activate(ignoringOtherApps:true)
        if window?.isMiniaturized == true { window?.deminiaturize(nil) }
        window?.keepOnScreen()
        window?.makeKeyAndOrderFront(nil)
    }
    @objc func showPanel() { present(); controls.run() }
    @objc func reconnectDell() { controls.reconnectDell() }
    @objc func choose(_ sender: NSMenuItem) {
        guard let action = sender.representedObject as? Action else { return }
        if !controls.live { present() }
        controls.run(action)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let header = controls.busy ? "Dell Duo · Working…" : "Dell Duo · " + (controls.practice != nil ? "Practice" : controls.live ? "Live" : "Preview only")
        menu.addItem(withTitle:header, action:nil, keyEquivalent:"").isEnabled = false
        menu.addItem(.separator())
        let inputs = NSMenu()
        inputs.autoenablesItems = false
        for a in controls.shortcuts.menuActions {
            let suffix = controls.registered.contains(a) ? "    " + (controls.shortcuts[a]?.label ?? "") : ""
            let label = (a.fixedInput?.name ?? a.title(controls.pair)) + suffix
            let parent = a.fixedInput == nil ? menu : inputs
            let choice = parent.addItem(withTitle:label, action:#selector(choose(_:)), keyEquivalent:"")
            choice.target = self
            choice.representedObject = a
            choice.isEnabled = !controls.busy && !controls.editingShortcuts
        }
        if !inputs.items.isEmpty {
            menu.addItem(withTitle:"Full screen by input", action:nil, keyEquivalent:"").submenu = inputs
        }
        menu.addItem(.separator())
        if controls.practice == nil {
            let reconnect = menu.addItem(withTitle:"Reconnect Dell", action:#selector(reconnectDell), keyEquivalent:"")
            reconnect.target = self
            reconnect.isEnabled = controls.disconnected && !controls.busy
        }
        menu.addItem(withTitle:"Controls & setup…",action:#selector(showPanel),keyEquivalent:"").target = self
        menu.addItem(withTitle:"Quit Dell Duo",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"").target = NSApp
    }

    private func clearKeys() {
        keys.values.forEach { _ = UnregisterEventHotKey($0.ref) }
        keys.removeAll()
        controls.registered.removeAll()
    }

    func registerKeys() {
        clearKeys()
        controls.shortcutError = ""
        guard controls.live, controls.recording == nil else { return }
        if handler == nil {
            var type = EventTypeSpec(eventClass:OSType(kEventClassKeyboard), eventKind:UInt32(kEventHotKeyReleased))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                var hot = EventHotKeyID()
                guard let context, GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hot) == noErr,
                    hot.signature == Desktop.signature else {
                    return OSStatus(eventNotHandledErr)
                }
                let app = Unmanaged<Desktop>.fromOpaque(context).takeUnretainedValue()
                if app.controls.live, !app.controls.editingShortcuts, let binding = app.keys[hot.id] {
                    app.controls.run(binding.action)
                }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else {
                controls.shortcutError = "Global shortcuts unavailable. Use the menu bar."
                return
            }
        }
        var conflicts = [String]()
        if let port = controls.shortcuts.pipConflict {
            conflicts.append("⌃⌥⌘P still selects \(port.name). Change its input shortcut to enable PIP by keyboard.")
        }
        for a in Action.allCases {
            guard let shortcut = controls.shortcuts[a] else { continue }
            // A release queued before rebinding must never trigger a new action.
            nextKeyID &+= 1
            var key: EventHotKeyRef?
            let result = RegisterEventHotKey(shortcut.code, shortcut.modifiers,
                EventHotKeyID(signature:Self.signature,id:nextKeyID), GetApplicationEventTarget(),
                UInt32(kEventHotKeyExclusive), &key)
            guard result == noErr, let key else {
                conflicts.append(shortcut.label)
                continue
            }
            keys[nextKeyID] = (key, a)
            controls.registered.insert(a)
        }
        if !conflicts.isEmpty {
            controls.shortcutError = "Unavailable shortcuts · " + conflicts.joined(separator: ", ")
        }
    }
}

#if !PANEL_TESTS
@main struct DellDuo {
    static func main() {
        let args = CommandLine.arguments.dropFirst()
        if args.first == "--permissions" {
            // Use Launch Services to measure the installed app's grants,
            // without borrowing Terminal's identity or prompting the user.
            let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
            print("Build", build, "·", Bundle.main.bundlePath)
            for permission in DuoPermission.allCases {
                print(permission.rawValue, permission.allowed ? "granted" : "missing")
            }
            print("Mouse event posting", CGPreflightPostEventAccess() ? "granted" : "missing")
            return
        }
        if args.first == "--test-divider" {
            // No action handler, desktop restoration, shortcuts or disconnects.
            // Launch as an app to test its own Input Monitoring permission.
            let pair = Controls().pair
            let divider = DividerMonitor()
            let watcher = DisplayWatcher()
            let queue = DispatchQueue(label: "local.dell-duo.test-divider")
            var count = 0
            divider.report = { print($0); fflush(stdout) }
            divider.pushed = { [weak divider] _, time, _, _ in
                guard let divider, divider.cancellationReason(time) == nil else { return }
                count += 1
                print("Push \(count) · USB unchanged")
                fflush(stdout)
            }
            if !HubMouse.allowed {
                print("Input Monitoring is off. Allow Dell Duo and restart the test.")
                fflush(stdout)
                HubMouse.requestAccess()
                return
            }
            divider.start()
            queue.async {
                watcher.observeRoutes(on: queue) { route in
                    DispatchQueue.main.async { divider.observe(route, pair: pair) }
                }
            }
            RunLoop.main.run(until: Date().addingTimeInterval(600))
            divider.stop()
            queue.sync { watcher.shutdown() }
            return
        }
        if args.first == "--login-item" {
            do {
                guard args.count == 2 else { throw Problem("Use --login-item on, off or status.") }
                try LoginItem.configure(args.last!)
            } catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
            return
        }
        if args.first == "--desktop" {
            print("Window access for this process:", MacWindows.available ? "on" : "off")
            do {
                if let route = try? Monitor().route(), let mode = route.mode, mode.isPIP {
                    print(mode.label, "· Desktop memory paused during PIP.")
                    return
                }
                let g = try MacScreens.read().geometry
                print(g.kind.label)
                if let note = UserDefaults.standard.string(forKey: "lastDesktopStatus") {
                    print("Last app status:", note)
                }
                for key in g.screens.keys.sorted() {
                    let s = g.screens[key]!
                    print(key.hasPrefix("Dell-") ? "Dell" : "Display", s.mode, "origin", s.x, s.y)
                }
                if let data = try? Data(contentsOf: DesktopMemory.file) {
                    let saved = try PropertyListDecoder().decode(Layouts.self, from: data)
                    for value in saved.profiles.values {
                        print(value.geometry.kind.label, value.geometry.screens.count, "screens,",
                              value.windows.count, "saved windows",
                              value.geometry.matches(g) ? "· current geometry" : "")
                    }
                }
            } catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
            return
        }
        if args.first == "--status" || args.first == "--preview" {
            do {
                let state = try Monitor().snapshot()
                print(state.report)
                if args.first == "--preview" {
                    let controls = Controls()
                    let pair = controls.pair
                    for a in controls.shortcuts.menuActions {
                        do {
                            let steps = try a.preview(state, pair)
                            print(a.title(pair), steps.isEmpty ? "Already selected." : steps.map(\.description).joined(separator:", "))
                        } catch { print(a.title(pair), error.localizedDescription) }
                    }
                }
            } catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let desktop = Desktop()
        app.delegate = desktop
        withExtendedLifetime(desktop) { app.run() }
    }
}
#endif

private struct ScriptSettings: View {
    @ObservedObject var c: Controls
    @State private var counts = [DisplayEvent: Int]()

    private func refresh() {
        for event in DisplayEvent.allCases {
            do { counts[event] = try c.hooks.scripts(event).count }
            catch { counts[event] = nil; c.scriptStatus = error.localizedDescription }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Event scripts").font(.title2.bold())
            Toggle("Run scripts when display usage changes", isOn: $c.eventScripts)
            Text("Duo runs executable files on this Mac when it starts or the Dell’s visibility changes. Only add scripts you trust. Run triggers an event immediately.")
                .font(.callout).foregroundStyle(.secondary)
            ForEach(DisplayEvent.allCases, id: \.self) { event in
                HStack {
                    Text(event.title)
                    Spacer()
                    let count = counts[event] ?? 0
                    Text(count == 1 ? "1 script" : "\(count) scripts").foregroundStyle(.secondary)
                    Button("Run") { c.runScripts(event) }.disabled(!c.eventScripts || count == 0)
                }
            }
            if !c.scriptStatus.isEmpty {
                Text(c.scriptStatus).font(.caption).textSelection(.enabled).lineLimit(4)
            }
            HStack {
                Button("Open Scripts Folder…") {
                    do {
                        for event in DisplayEvent.allCases {
                            try FileManager.default.createDirectory(at: c.hooks.folder(event), withIntermediateDirectories: true)
                        }
                        NSWorkspace.shared.open(c.hooks.root)
                    } catch { c.scriptStatus = error.localizedDescription }
                }
                Spacer()
                Button("Done") { c.editingScripts = false }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 410).fixedSize(horizontal: false, vertical: true)
            .onAppear { refresh() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }
}
