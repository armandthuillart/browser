import SwiftUI
import WebKit

@main
struct SearchApp: App {
    init() { NSApplication.shared.setActivationPolicy(.regular) }

    var body: some Scene {
        WindowGroup { ContentView().onAppear { NSApp.activate() } }
            .windowStyle(.hiddenTitleBar)
            .defaultWindowPlacement { _, context in
                let screen = context.defaultDisplay.visibleRect.insetBy(dx: 16, dy: 16)
                return WindowPlacement(x: screen.minX, y: screen.minY, width: screen.width, height: screen.height)
            }
    }
}

@MainActor
struct Tab: Identifiable {
    let id = UUID()
    let page = WebPage()
}

struct ContentView: View {
    @State private var tabs = [Tab]()
    @State private var selection: Tab.ID?
    @State private var address = ""
    @State private var showsSidebar = true
    @State private var handleHovered = false
    @AppStorage("sidebarWidth") private var sidebarWidth = 288.0

    private var page: WebPage? { tabs.first { $0.id == selection }?.page }

    var body: some View {
        HStack(spacing: 0) {
            if showsSidebar {
                VStack(spacing: 0) {
                    header.frame(maxWidth: .infinity, alignment: .trailing).padding(.trailing, 8)
                    sidebar
                }
                .frame(width: sidebarWidth)
                .background(Color(hex: 0xECECEB))
            }
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    if !showsSidebar {
                        HeaderButton(title: "Barre latérale", icon: "sidebar.left") { showsSidebar.toggle() }
                        header
                    }
                }
                .padding(.leading, 88)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 44)
                .background(WindowDragArea())
                .overlay(alignment: .bottom) { Color(hex: 0xD4D4D3).frame(height: 1) }
                main
            }
        }
        .overlay(alignment: .leading) {
            if showsSidebar { handle.offset(x: sidebarWidth - 5) }
        }
        .background {
            Button("Barre latérale") { showsSidebar.toggle() }
                .keyboardShortcut("s")
                .hidden()
            TrafficLights()
        }
        .backgroundStyle(Color(hex: showsSidebar ? 0xD4D4D3 : 0xE5E5E5))
        .foregroundStyle(Color(hex: 0x191919))
        .ignoresSafeArea()
        .onChange(of: page?.url) { address = page?.url?.absoluteString ?? "" }
        .onAppear(perform: newTab)
    }

    private var header: some View {
        HStack(spacing: 0) {
            HeaderButton(title: "Précédent", icon: "arrow.left") {
                if let item = page?.backForwardList.backList.last { page?.load(item) }
            }
            HeaderButton(title: "Suivant", icon: "arrow.right") {
                if let item = page?.backForwardList.forwardList.first { page?.load(item) }
            }
            HeaderButton(title: "Recharger", icon: "arrow.clockwise") { _ = page?.reload() }
        }
        .frame(height: 44)
        .background(WindowDragArea())
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("Nouvel onglet", systemImage: "plus", action: newTab)
                .keyboardShortcut("t")
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
            List(tabs, selection: $selection) { tab in
                Text(tab.page.title.isEmpty ? "Nouvel onglet" : tab.page.title)
                    .lineLimit(1)
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .padding(.horizontal, 8)
        .background(Color(hex: 0xECECEB))
    }

    private var main: some View {
        ZStack {
            if let page { WebView(page) }
            if page?.url == nil {
                TextField("Rechercher sur Google ou saisir une adresse", text: $address)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .padding(14)
                    .glassEffect(in: .capsule)
                    .frame(maxWidth: 560)
                    .onSubmit(go)
            }
        }
    }

    private var handle: some View {
        Rectangle()
            .fill(Color(hex: handleHovered ? 0x257DE0 : 0xD4D4D3))
            .frame(width: 1)
            .padding(.horizontal, 4)
            .contentShape(.rect)
            .onHover { handleHovered = $0 }
            .pointerStyle(.columnResize(directions: .all))
            .gesture(DragGesture(coordinateSpace: .global).onChanged {
                if $0.location.x < 252 {
                    showsSidebar = false
                } else {
                    sidebarWidth = min($0.location.x, 408)
                }
            })
            .ignoresSafeArea()
    }

    private func newTab() {
        let tab = Tab()
        tabs.append(tab)
        selection = tab.id
    }

    private func go() {
        let text = address.trimmingCharacters(in: .whitespaces)
        let isAddress = text.contains(".") && !text.contains(" ")
        let query = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let url = isAddress
            ? URL(string: text.hasPrefix("http") ? text : "https://" + text)
            : URL(string: "https://www.google.com/search?q=" + query)
        if let url { page?.load(URLRequest(url: url)) }
    }
}

struct HeaderButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(title, systemImage: icon, action: action)
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .font(.system(size: 16))
            .foregroundStyle(Color(hex: 0x191919))
            .frame(width: 28, height: 28)
            .background(BackgroundStyle().opacity(hovered ? 1 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
            .onHover { hovered = $0 }
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 0xFF) / 255,
                  green: Double(hex >> 8 & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255)
    }
}

/// Zone vide du header qui déplace la fenêtre quand on la glisse.
struct WindowDragArea: View {
    var body: some View { Color.clear.contentShape(.rect).gesture(WindowDragGesture()) }
}

/// Place les feux tricolores à 16 pt du bord gauche, centrés dans le header de 44 pt.
/// macOS ne propose pas d'API pour ça : on déplace ses boutons nous-mêmes.
struct TrafficLights: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { View() }
    func updateNSView(_ view: NSView, context: Context) {}

    final class View: NSView {
        override func viewDidMoveToWindow() {
            NotificationCenter.default.addObserver(self, selector: #selector(place),
                                                   name: NSWindow.didResizeNotification, object: window)
            DispatchQueue.main.async { self.place() }
        }

        @objc func place() {
            guard let window, let close = window.standardWindowButton(.closeButton),
                  let titlebar = close.superview, let container = titlebar.superview else { return }
            container.frame = NSRect(x: 0, y: window.frame.height - 44, width: container.frame.width, height: 44)
            titlebar.frame = container.bounds
            let dx = 16 - close.frame.minX
            for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                guard let button = window.standardWindowButton(type) else { continue }
                button.setFrameOrigin(NSPoint(x: button.frame.minX + dx, y: (44 - button.frame.height) / 2))
            }
        }
    }
}
