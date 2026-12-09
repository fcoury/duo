// A disposable regular app for testing AX restoration without moving a user's
// window. Deliberately move and resize this window when full screen returns.
import AppKit

@main struct TestWindow {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let window = NSWindow(contentRect:NSRect(x:0,y:0,width:480,height:240),
                              styleMask:[.titled,.closable,.resizable,.miniaturizable],
                              backing:.buffered, defer:false)
        window.isReleasedWhenClosed = false
        window.title = "Dell Duo · temporary restore test"
        window.setFrameTopLeftPoint(NSPoint(x:100,y:(NSScreen.screens.first?.frame.maxY ?? 1000) - 100))
        window.orderFrontRegardless()
        var seenSplit = false
        var injected = false
        let start = Date()
        let timer = Timer.scheduledTimer(withTimeInterval:0.4,repeats:true) { _ in
            if Date().timeIntervalSince(start) > 360 || !window.isVisible { app.terminate(nil) }
            guard let screens = try? MacScreens.read() else { return }
            if screens.geometry.kind == .split { seenSplit = true }
            if screens.geometry.kind == .full && seenSplit && !injected {
                injected = true
                DispatchQueue.main.asyncAfter(deadline:.now()+1) {
                    window.setContentSize(NSSize(width:340,height:140))
                    window.setFrameTopLeftPoint(NSPoint(x:460,y:(NSScreen.screens.first?.frame.maxY ?? 1000) - 300))
                    print("Injected wrong frame on return", window.frame)
                    fflush(stdout)
                }
            }
        }
        withExtendedLifetime(timer) { app.run() }
    }
}
