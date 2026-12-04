import SwiftUI
import WebKit

@main
struct BrowserApp: App {
    init() { NSApplication.shared.setActivationPolicy(.regular) }

    var body: some Scene {
        WindowGroup { ContentView().onAppear { NSApp.activate() } }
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

    private var page: WebPage? { tabs.first { $0.id == selection }?.page }

    var body: some View {
        NavigationSplitView {
            List(tabs, selection: $selection) { tab in
                Text(tab.page.title.isEmpty ? "Nouvel onglet" : tab.page.title)
                    .lineLimit(1)
            }
            .toolbar {
                Button("Nouvel onglet", systemImage: "plus", action: newTab)
                    .keyboardShortcut("t")
            }
        } detail: {
            if let page { WebView(page) }
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button("Précédent", systemImage: "chevron.backward") {
                    if let item = page?.backForwardList.backList.last { page?.load(item) }
                }
                Button("Suivant", systemImage: "chevron.forward") {
                    if let item = page?.backForwardList.forwardList.first { page?.load(item) }
                }
            }
            ToolbarItem(placement: .principal) {
                TextField("Rechercher ou saisir une adresse", text: $address)
                    .frame(minWidth: 400)
                    .onSubmit(go)
            }
        }
        .onChange(of: page?.url) { address = page?.url?.absoluteString ?? "" }
        .onAppear(perform: newTab)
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
            : URL(string: "https://duckduckgo.com/?q=" + query)
        if let url { page?.load(URLRequest(url: url)) }
    }
}
