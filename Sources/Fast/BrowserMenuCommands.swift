import AppKit
import SwiftUI

/// The menu bar exposes the same actions as the field and the tab row.
/// Numbered items use Keymap too, including the keys changed in Settings.
struct NumberedMenuButton: View {
    let title: String
    let action: Shortcut.Action?
    let perform: () -> Void

    @ViewBuilder var body: some View {
        if let action {
            Button(title, action: perform).shortcut(action)
        } else {
            Button(title, action: perform)
        }
    }
}

struct AppearanceMenu: View {
    @ObservedObject var browser: Browser

    var body: some View {
        // Settings › Appearance's Theme, in its words.
        Menu("Theme") {
            Picker("Theme", selection: Binding(
                get: { browser.prefs.look }, set: { browser.prefs.look = $0 }
            )) {
                Text("System").tag(Look.system)
                Text("Light").tag(Look.light)
                Text("Dark").tag(Look.dark)
            }
            .pickerStyle(.inline)
        }
    }
}

struct BookmarksBarMenu: View {
    @ObservedObject var browser: Browser

    /// One switch, as Settings' Bookmarks bar and the menu's other bars.
    var body: some View {
        Toggle("Show Bookmarks Bar", isOn: Binding(
            get: { browser.prefs.bookmarkBar == .always }, set: { _ in browser.toggleBookmarkBar() }
        ))
        .shortcut(.bookmarksBar)
    }
}

struct NumberedTabsMenu: View {
    @ObservedObject var browser: Browser

    var body: some View {
        Menu("Go to Tab") {
            ForEach(1...9, id: \.self) { number in
                NumberedMenuButton(title: number == 9 ? "Last Tab" : "Tab \(number)",
                                   action: Shortcut.numbered("tab", number)) {
                    browser.select(index: number == 9 ? browser.tabs.count - 1 : number - 1)
                }
                .disabled(number == 9 ? available == 0 : number > available)
            }
        }
    }

    private var available: Int { browser.tabs.filter { !Agents.shared.sealed($0) }.count }
}

struct SplitMenuCommands: View {
    @ObservedObject var browser: Browser

    var body: some View {
        Button(browser.pair(of: browser.activeID) != nil ? "Separate Split View" : "Split View") {
            if browser.pair(of: browser.activeID) != nil { browser.separate() } else { browser.splitView() }
        }
        .shortcut(.split)
        Button("Focus Other Half") {
            if let active = browser.active, let other = browser.partner(of: active) {
                browser.focus(other)
                if let web = other.builtPage { BrowserWindows.shared.window(for: browser)?.makeFirstResponder(web) }
            }
        }
        .disabled(!browser.splitShown)
        Button("Swap Halves") {
            if let pair = browser.stagePair { browser.swapHalves(pair) }
        }
        .disabled(!browser.splitShown)
    }
}

struct DeveloperMenuCommands: View {
    @ObservedObject var browser: Browser

    var body: some View {
        Menu("Developer") {
            Toggle("Developer Mode", isOn: Binding(get: { browser.menuDev }, set: { on in
                if let tab = browser.active { browser.setDevMode(tab, on) }
            }))
                .shortcut(.devMode)
                .disabled(!browser.canToggleDevMode)
            Divider()
            Button("Developer Tools") { browser.developerTools() }
                .shortcut(.inspector)
                .disabled(browser.menuBlank)
            Button("JavaScript Console") { browser.showConsole() }
                .shortcut(.console)
                .disabled(browser.menuBlank)
            Button("Inspect Element") { browser.inspectElement() }
                .shortcut(.inspectElement)
                .disabled(browser.menuBlank)
            Divider()
            Button("Errors and Network") { browser.toggleDevSheet() }
                .shortcut(.devSheet)
                .disabled(browser.menuBlank)
            Button("Measure") { browser.toggleMeasure() }
                .shortcut(.measure)
                .disabled(!browser.menuDev)
        }
    }
}

extension Browser {
    /// The same bounded, typed diagnostics attached to Send Feedback.
    /// No page contents, addresses or arbitrary logs enter the clipboard.
    func copyMenuDiagnostics() {
        Task { @MainActor [weak self] in
            let stalls = await Task.detached(priority: .utility) { Watchdog.recent() ?? "" }.value
            guard let text = FeedbackDiagnostics.shared.snapshots(stallLog: stalls).first else {
                self?.announce("Couldn’t collect diagnostics", mark: "exclamationmark.triangle")
                return
            }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
            self?.announce("Diagnostics copied", mark: "doc.on.doc")
        }
    }
}
