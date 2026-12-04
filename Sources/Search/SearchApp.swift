import SwiftUI
import WebKit

@main
struct SearchApp: App {
    init() { NSApplication.shared.setActivationPolicy(.regular) }

    var body: some Scene {
        WindowGroup { ContentView().onAppear { NSApp.activate() } }
            .windowToolbarStyle(.unifiedCompact)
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
            if showsSidebar { sidebar.frame(width: sidebarWidth) }
            main.frame(maxWidth: .infinity, maxHeight: .infinity)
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
        .toolbar {
            ToolbarItem(placement: .navigation) {
                HStack(spacing: 0) {
                    HeaderButton(title: "Précédent", icon: "arrow.left") {
                        if let item = page?.backForwardList.backList.last { page?.load(item) }
                    }
                    HeaderButton(title: "Suivant", icon: "arrow.right") {
                        if let item = page?.backForwardList.forwardList.first { page?.load(item) }
                    }
                    HeaderButton(title: "Recharger", icon: "arrow.clockwise") { _ = page?.reload() }
                }
                .frame(width: showsSidebar ? sidebarWidth - 93 : nil, alignment: .trailing)
                .backgroundStyle(Color(hex: showsSidebar ? 0xD4D4D3 : 0xE5E5E5))
            }
            .sharedBackgroundVisibility(.hidden)
        }
        .foregroundStyle(Color(hex: 0x191919))
        .toolbar(removing: .title)
        .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
        .onChange(of: page?.url) { address = page?.url?.absoluteString ?? "" }
        .onAppear(perform: newTab)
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

/// Décale les feux tricolores à 16 pt du bord gauche (macOS les met à ~12 en header compact).
struct TrafficLights: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { View() }
    func updateNSView(_ view: NSView, context: Context) {}

    final class View: NSView {
        override func viewDidMoveToWindow() {
            NotificationCenter.default.addObserver(self, selector: #selector(place),
                                                   name: NSWindow.didResizeNotification, object: window)
            place()
        }

        @objc func place() {
            let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
                .compactMap { window?.standardWindowButton($0) }
            guard let dx = buttons.first.map({ 16 - $0.frame.minX }), dx != 0 else { return }
            buttons.forEach { $0.setFrameOrigin(NSPoint(x: $0.frame.minX + dx, y: $0.frame.minY)) }
        }
    }
}
