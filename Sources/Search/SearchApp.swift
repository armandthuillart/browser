import SwiftUI
import WebKit

@main
struct SearchApp: App {
    init() { NSApplication.shared.setActivationPolicy(.regular) }

    var body: some Scene {
        WindowGroup { ContentView().onAppear { NSApp.activate() } }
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
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button("Barre latérale", systemImage: "sidebar.left") {
                    withAnimation { showsSidebar.toggle() }
                }
                .keyboardShortcut("s")
            }
            .sharedBackgroundVisibility(.hidden)
            ToolbarItemGroup(placement: .navigation) {
                Button("Précédent", systemImage: "chevron.backward") {
                    if let item = page?.backForwardList.backList.last { page?.load(item) }
                }
                .disabled(page?.backForwardList.backList.isEmpty ?? true)
                Button("Suivant", systemImage: "chevron.forward") {
                    if let item = page?.backForwardList.forwardList.first { page?.load(item) }
                }
                .disabled(page?.backForwardList.forwardList.isEmpty ?? true)
            }
        }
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
        .background { Color.clear.glassEffect(.regular, in: .rect).ignoresSafeArea() }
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
            .fill(handleHovered ? Color(red: 37 / 255, green: 125 / 255, blue: 224 / 255)
                                : Color(red: 212 / 255, green: 212 / 255, blue: 211 / 255))
            .frame(width: 1)
            .padding(.horizontal, 4)
            .contentShape(.rect)
            .onHover { handleHovered = $0 }
            .pointerStyle(.columnResize(directions: .all))
            .gesture(DragGesture(coordinateSpace: .global).onChanged {
                if $0.location.x < 252 {
                    withAnimation { showsSidebar = false }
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
