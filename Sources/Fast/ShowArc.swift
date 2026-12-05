import AppKit

/// Brings Arc to the front: the window last used, out of the Dock if it was
/// put there; with none, a new one, as a click on the Dock icon gives.
@MainActor
enum ShowArc {
    static func bring() {
        if Headless.hidden { Headless.show(.person) }
        NSApp.activate()
        guard let window = BrowserWindows.shared.lastWindow else {
            Links.showBrowser()
            return
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }
}
