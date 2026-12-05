import AppKit
import Security

// How arc gets to where it lives.
//
// The disk image holds one thing, Open arc (Installer/Open), which puts
// arc into Applications and opens it with `--arrival x,y,w,h`: where the
// image's Finder window is, from the top-left of the main display. That
// window is the welcome's dark ground, drawn still
// (Installer/background.swift). So the browser's first window opens right
// there, over it, on the same ground, and grows to its own size
// while the image is put away behind it: the Finder window seems to become
// the browser. It happens once in the life of a Mac, which is why it moves
// at all; with Reduce Motion, or once arc has been welcomed, the window
// opens where it would anyway.

enum Arrival {
    /// Where the image's window was, in AppKit's coordinates, if arc was
    /// opened by Open arc and there is a first welcome to show.
    static let frame: CGRect? = {
        let arguments = CommandLine.arguments
        guard let at = arguments.firstIndex(of: "--arrival"), at + 1 < arguments.count else { return nil }
        let numbers = arguments[at + 1].split(separator: ",").compactMap { Double($0) }
        guard numbers.count == 4, numbers[2] > 100, numbers[3] > 100,
              let main = NSScreen.screens.first else { return nil }
        // The window server counts down from the top of the main display;
        // AppKit counts up from its bottom.
        let rect = CGRect(x: numbers[0], y: main.frame.maxY - numbers[1] - numbers[3], width: numbers[2], height: numbers[3])
        guard NSScreen.screens.contains(where: { $0.frame.intersects(rect) }) else { return nil }
        return rect
    }()

    /// The first window takes the image window's place: it is on the same
    /// ground from the first frame (see HeroView), so the two read as one.
    static var arriving: Bool {
        frame != nil && !welcomed && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private static var received = false

    /// Called as the browser's window is dressed, once. The window is put
    /// over the Finder's at once, and after a beat grows to the frame it was
    /// going to have, its own saved one, or the default in the middle.
    static func receive(_ window: NSWindow) {
        // The first launch's light reveals the window where it is; the
        // grow from the image's window is for when it doesn't play.
        let lit = MainActor.assumeIsolated { LaunchArrival.shared.offer(window) }
        guard !received, !lit, arriving, let from = frame else { return }
        received = true
        let to = window.frame
        window.setFrame(from, display: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.6
                context.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.25, 1)
                context.allowsImplicitAnimation = true
                window.animator().setFrame(to, display: true)
            }
        }
    }

    static var welcomed: Bool {
        Store.settings.bool(forKey: "welcomed") || Store.settings.object(forKey: "glyph") != nil
    }
}
