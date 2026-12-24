import AppKit
import SwiftUI

// A bare SwiftPM executable has no app bundle, so bootstrap AppKit explicitly:
// set a regular activation policy, host the SwiftUI view in a window, and bring
// it to the front. Quits when the window closes.
final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    let model = AppModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.reload()
        let root = ContentView().environmentObject(model)
        window = NSWindow(contentViewController: NSHostingController(rootView: root))
        window.title = "Cellar — Windows games on Apple Silicon"
        window.setContentSize(NSSize(width: 940, height: 580))
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = AppDelegate()
app.delegate = delegate
app.run()
