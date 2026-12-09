import AppKit
import SwiftUI
import Carbon.HIToolbox
import ApplicationServices

extension Action {
    var key: String { ["1","2","3","K"][rawValue] }
    var shortcut: String { "⌃⌥⌘" + key }
    var code: UInt32 { UInt32([kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_K][rawValue]) }
}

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
    var onModeChanged: (() -> Void)?
    var onFailure: (() -> Void)?
    var pair: Pair { Pair(left: left, right: right) }
    var history = [String]()
    private let queue = DispatchQueue(label: "local.dell-duo.control", qos: .userInitiated)
    private let desktop = DesktopMemory()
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
        let pair = self.pair, live = self.live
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
                    } else { self.message = outcome.note }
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
                if c.live && c.shortcutError.isEmpty {
                    Text(a.shortcut).font(.caption).foregroundStyle(.secondary)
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

    var memoryControls: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Toggle("Remember this Mac’s desktop", isOn: $c.remember)
                    .toggleStyle(.checkbox)
                    .help("Restore after a video change from either Mac, even when monitor controls are in preview.")
                Spacer()
                Button("Save") { c.desktopAction(restore: false) }.disabled(!c.remember)
                    .help("Replace the layout for the current displays and mode.")
                Button("Restore") { c.desktopAction(restore: true) }.disabled(!c.remember)
                    .help("Apply the saved local layout for this mode.")
            }
            if c.remember {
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
                memoryControls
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
                Text("If you lose control").font(.headline)
                Text("Use a laptop trackpad. On the Dell joystick, turn PIP/PBP off and select Thunderbolt. In split mode, use USB Switch to move the hub back.")
                Button("Done") { c.help = false }.keyboardShortcut(.defaultAction)
            }.padding(24).frame(width:370).fixedSize(horizontal:false, vertical:true)
        }
    }
}

final class Desktop: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let controls = Controls()
    let item = NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
    private var window: NSWindow!
    private var keys = [EventHotKeyRef]()
    private var handler: EventHandlerRef?
    private static let signature: OSType = 0x44554f31

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.image = NSImage(systemSymbolName:"rectangle.split.2x1", accessibilityDescription:"Dell Duo")
        item.button?.toolTip = "Dell Duo"
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        let hosting = NSHostingController(rootView:Panel(c:controls))
        hosting.sizingOptions = [.preferredContentSize, .minSize, .maxSize]
        window = NSWindow(contentViewController:hosting)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.title = "Dell Duo"
        window.isReleasedWhenClosed = false
        window.center()
        controls.onFailure = { [weak self] in self?.present() }
        controls.onModeChanged = { [weak self] in self?.registerKeys() }
        registerKeys()
        controls.trackDesktop()
        showPanel()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return true
    }
    func present() {
        NSApp.activate(ignoringOtherApps:true)
        window.makeKeyAndOrderFront(nil)
    }
    @objc func showPanel() { present(); controls.run() }
    @objc func choose(_ sender: NSMenuItem) {
        guard let action = Action(rawValue:sender.tag) else { return }
        if !controls.live { present() }
        controls.run(action)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let header = controls.busy ? "Dell Duo · Working…" : "Dell Duo · " + (controls.practice != nil ? "Practice" : controls.live ? "Live" : "Preview only")
        menu.addItem(withTitle:header, action:nil, keyEquivalent:"").isEnabled = false
        menu.addItem(.separator())
        for a in Action.allCases {
            let label = a.title(controls.pair) + (keys.isEmpty ? "" : "    " + a.shortcut)
            let choice = menu.addItem(withTitle:label, action:#selector(choose(_:)), keyEquivalent:"")
            choice.target = self
            choice.tag = a.rawValue
            choice.isEnabled = !controls.busy
        }
        menu.addItem(.separator())
        menu.addItem(withTitle:"Controls & setup…",action:#selector(showPanel),keyEquivalent:"").target = self
        menu.addItem(withTitle:"Quit Dell Duo",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"").target = NSApp
    }

    private func clearKeys() {
        keys.forEach { _ = UnregisterEventHotKey($0) }
        keys.removeAll()
    }

    func registerKeys() {
        clearKeys()
        controls.shortcutError = ""
        guard controls.live else { return }
        if handler == nil {
            var type = EventTypeSpec(eventClass:OSType(kEventClassKeyboard), eventKind:UInt32(kEventHotKeyReleased))
            let result = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
                var hot = EventHotKeyID()
                guard let context, GetEventParameter(event, EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &hot) == noErr,
                    hot.signature == Desktop.signature, let action = Action(rawValue:Int(hot.id)) else {
                    return OSStatus(eventNotHandledErr)
                }
                let app = Unmanaged<Desktop>.fromOpaque(context).takeUnretainedValue()
                if app.controls.live { app.controls.run(action) }
                return noErr
            }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
            guard result == noErr else {
                controls.shortcutError = "Global shortcuts unavailable. Use the menu bar."
                return
            }
        }
        for a in Action.allCases {
            var key: EventHotKeyRef?
            let result = RegisterEventHotKey(a.code, UInt32(controlKey | optionKey | cmdKey),
                EventHotKeyID(signature:Self.signature,id:UInt32(a.rawValue)), GetApplicationEventTarget(),
                UInt32(kEventHotKeyExclusive), &key)
            guard result == noErr, let key else {
                clearKeys()
                controls.shortcutError = a.shortcut + " is unavailable. Shortcuts are off. Use the menu bar."
                return
            }
            keys.append(key)
        }
    }
}

@main struct DellDuo {
    static func main() {
        let args = CommandLine.arguments.dropFirst()
        if args.first == "--desktop" {
            do {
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
                    let pair = Controls().pair
                    for a in Action.allCases {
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
