import AppKit
import SwiftUI
import Carbon.HIToolbox
import ApplicationServices
import ServiceManagement

final class Controls: ObservableObject {
    let practice = CommandLine.arguments.contains("--practice") ? Practice() : nil
    private let defaults = UserDefaults.standard
    @Published private(set) var left: Port
    @Published private(set) var right: Port
    @Published var live: Bool {
        didSet {
            if practice == nil { defaults.set(live, forKey: "live") }
            message = ""
            onModeChanged?()
        }
    }
    @Published var confirm = false
    @Published var help = false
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
        queue.async {
            self.watcher.shutdown()
            DispatchQueue.main.async { completion() }
        }
    }

    @Published var desktopStatus = ""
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
        queue.async { [self] in
            self.desktop.report = { [weak self] note, access in
                DispatchQueue.main.async {
                    guard let self else { return }
                    if self.desktopStatus != note {
                        self.desktopStatus = note
                        self.defaults.set(note, forKey: "lastDesktopStatus")
                    }
                    if self.windowsEnabled != access { self.windowsEnabled = access }
                }
            }
            if enabled { self.desktop.start(on: self.queue) }
            else { self.desktop.stop() }
        }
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

    init() {
        left = Port(rawValue: UInt16(clamping: defaults.integer(forKey: "left"))) ?? .thunderbolt
        right = Port(rawValue: UInt16(clamping: defaults.integer(forKey: "right"))) ?? .dp1
        live = defaults.bool(forKey: "live")
        disconnectWhenHidden = practice == nil ? defaults.bool(forKey: "disconnectWhenHidden") : false
        if practice != nil { left = .thunderbolt; right = .dp1; live = true }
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
    }

    func run(_ action: Action? = nil) {
        guard !busy else { return }
        if action != nil && ProcessInfo.processInfo.systemUptime - lastSwitch < 2 { return }
        let pair = self.pair, live = self.live, presentation = self.presentation
        busy = true
        message = ""
        failed = false
        queue.async {
            var log = ["\(Date())  " + (self.practice != nil ? "Practice" : live ? "Live" : "Preview") + " · " + (action?.title(pair) ?? "Refresh")]
            let result = Result { () throws -> Outcome in
                let monitor: DisplayLink
                if let practice = self.practice { monitor = practice }
                else { monitor = Monitor() }
                if let action {
                    return try perform(action, pair: pair, on: monitor, live: live,
                                       beforeVideo: self.desktop.beforeSwitch, trace: { log.append($0) })
                }
                let state = try monitor.snapshot()
                log.append(state.report)
                return Outcome(state: state, note: "", sent: [])
            }
            DispatchQueue.main.async { [entries = log] in
                self.busy = false
                switch result {
                case .success(let outcome):
                    self.state = outcome.state
                    if let practice = self.practice {
                        self.message = "Simulated USB owner · " + practice.owner.name
                    } else {
                        self.message = outcome.note
                        if live, action != nil, presentation == self.presentation {
                            self.onLiveSuccess?()
                        }
                    }
                case .failure(let error):
                    self.failed = true
                    self.message = error.localizedDescription
                    self.state = nil
                    if action != nil { self.onFailure?() }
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
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(.tint)
                Text(title).fontWeight(.medium)
                Spacer(minLength: 5)
                if c.registered.contains(a), let shortcut = c.shortcuts[a] {
                    Text(shortcut.label).font(.caption).foregroundStyle(.secondary)
                }
            }.padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 36)
        }.buttonStyle(.bordered).help(a.title(c.pair))
    }

    func pane(_ port: Port?) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "laptopcomputer").font(.title2)
            Text(port?.name ?? "Unknown input").fontWeight(.semibold)
            Text(port != nil && c.state?.arrival == port ? "This Mac" : "Video input").font(.caption)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.white)
        .background(port == c.left ? Color(red:0.12,green:0.29,blue:0.51) : Color(red:0.17,green:0.41,blue:0.40))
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
                Button("Save") { c.desktopAction(restore: false) }.disabled(!c.remember || c.disconnected)
                    .help("Replace the layout for the current displays and mode.")
                Button("Restore") { c.desktopAction(restore: true) }.disabled(!c.remember || c.disconnected)
                    .help("Apply the saved local layout for this mode.")
            }
            if c.remember && !c.disconnected {
                Text(c.desktopStatus).font(.caption).foregroundStyle(.secondary)
                if !c.windowsEnabled {
                    HStack {
                        Text("Displays only · Windows need Accessibility").font(.caption)
                        Spacer()
                        Button("Allow windows…") {
                            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    }
                } else {
                    Text("Window restoration on · visible windows only").font(.caption).foregroundStyle(.secondary)
                }
            }
        }.controlSize(.small)
    }

    var body: some View {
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
            HStack(spacing: 3) {
                if let s = c.state, s.layout == 0 || s.layout == 0x24 {
                    pane(s.main)
                    if s.layout == 0x24 { pane(s.sub) }
                } else {
                    Image(systemName: "display").font(.largeTitle).frame(maxWidth:.infinity).foregroundStyle(.secondary)
                }
            }
            .frame(height:100).background(Color.primary.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius:10))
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
                tile(.split, "Show both Macs", "rectangle.split.2x1")
                HStack(spacing:7) {
                    tile(.left, "Full left", "rectangle.lefthalf.filled")
                    tile(.right, "Full right", "rectangle.righthalf.filled")
                }
                tile(.toggle, "Switch keyboard & mouse", "keyboard")
            }
            Text(c.message.isEmpty ? (c.live ? "USB switching needs both pictures active." :
                "Choose an action to preview its monitor commands.") : c.message)
                .font(.callout).foregroundStyle(c.failed ? Color.red : Color.secondary)
                .frame(maxWidth:.infinity, minHeight:44, alignment:.topLeading).textSelection(.enabled)
            if !c.shortcutError.isEmpty { Text(c.shortcutError).foregroundStyle(.red) }
            if c.practice == nil {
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
            }
            HStack {
                Button("Setup & recovery") { c.help = true }
                Spacer()
                Button("Copy diagnostics") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(c.history.joined(separator:"\n"), forType:.string)
                }.disabled(c.history.isEmpty)
            }
        }
        .padding(22).frame(width:460).fixedSize(horizontal: false, vertical: true)
        .disabled(c.busy)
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
                Text("Remember this Mac’s desktop").font(.headline)
                Text("Arrange each mode once. Dell Duo remembers it automatically while running, even in monitor preview. Save replaces the current profile. Allow Accessibility on each Mac to move open windows.")
                Text("Reconnect Dell").font(.headline)
                Text("Automatic disconnection applies only to this Mac, even in preview. Use Reconnect Dell in the menu bar to keep the Dell connected until this Mac is visible again.")
                Text("If you lose control").font(.headline)
                Text("Use a laptop trackpad. On the Dell joystick, turn PIP/PBP off and select Thunderbolt. In split mode, use USB Switch to move the hub back.")
                Button("Done") { c.help = false }.keyboardShortcut(.defaultAction)
            }.padding(24).frame(width:370).fixedSize(horizontal:false, vertical:true)
        }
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
        // The menu bar and shortcuts need no window at login. Keep layout
        // independent of the status text as it changes during a switch.
        let content = ScrollView { Panel(c: controls) }
        let hosting = NSHostingController(rootView: content)
        hosting.sizingOptions = []
        let window = ControlsWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable],
                                    backing: .buffered, defer: false)
        window.contentViewController = hosting
        window.title = "Dell Duo"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let height: CGFloat = controls.practice == nil ? 760 : 570
        let available = (NSScreen.main?.visibleFrame.height ?? 800) - 48
        window.setContentSize(NSSize(width: 476, height: min(height, available)))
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
        dismissControls()
    }

    func windowWillMiniaturize(_ notification: Notification) { minimizing = true }
    func windowDidMiniaturize(_ notification: Notification) { minimizing = false }

    private func dismissControls() {
        guard let window, window.isVisible, !minimizing, !window.isMiniaturized, window.attachedSheet == nil,
              !controls.help, !controls.confirm, !controls.editingShortcuts else { return }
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
        for a in Action.allCases {
            guard let shortcut = controls.shortcuts[a] else { continue }
            let suffix = controls.registered.contains(a) ? "    " + shortcut.label : ""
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
        if args.first == "--login-item" {
            do {
                guard args.count == 2 else { throw Problem("Use --login-item on, off or status.") }
                try LoginItem.configure(args.last!)
            } catch { fputs(error.localizedDescription + "\n", stderr); exit(1) }
            return
        }
        if args.first == "--desktop" {
            do {
                let g = try MacScreens.read().geometry
                print(g.kind.label)
                print("Window access for this process:", MacWindows.available ? "on" : "off")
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
                    for a in Action.allCases where controls.shortcuts[a] != nil {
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
