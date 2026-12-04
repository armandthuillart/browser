import SwiftUI
import WebKit

@main
struct SearchApp: App {
    @FocusedValue(Browser.self) private var browser

    var body: some Scene {
        WindowGroup { BrowserWindow() }
            .windowStyle(.hiddenTitleBar)
            .defaultWindowPlacement { _, context in
                let screen = context.defaultDisplay.visibleRect.insetBy(dx: 16, dy: 16)
                return WindowPlacement(x: screen.minX, y: screen.minY, width: screen.width, height: screen.height)
            }
            .commands {
                CommandGroup(replacing: .newItem) {
                    Button("Nouvel onglet") { browser?.newTab() }.keyboardShortcut("t")
                }
                CommandGroup(replacing: .sidebar) {
                    Button("Afficher ou masquer la barre latérale") { browser?.toggleSidebar() }
                        .keyboardShortcut("s")
                }
            }
    }
}

// MARK: - Modèle

@MainActor @Observable
final class Browser {
    var tabs = [Tab()]
    var selection: Tab.ID?
    var sidebarCollapsed = false
    @ObservationIgnored weak var sidebar: NSSplitViewItem?

    var tab: Tab? { tabs.first { $0.id == selection } }

    init() { selection = tabs.first?.id }

    func newTab() {
        let tab = Tab()
        tabs.append(tab)
        selection = tab.id
    }

    func toggleSidebar() { sidebar?.isCollapsed.toggle() }
}

/// Un onglet : une page web, précédée de la page d'accueil (le champ de recherche) dans l'historique.
@MainActor @Observable
final class Tab: Identifiable {
    let page = WebPage(configuration: .search)
    var query = ""
    var showsHome = true

    private var history: WebPage.BackForwardList { page.backForwardList }
    var canGoBack: Bool { !showsHome }
    // WebKit ne signale pas à SwiftUI quand l'historique change ; il signale la fin de chaque
    // chargement, alors on la lit pour que les boutons se mettent à jour.
    var canGoForward: Bool {
        _ = page.isLoading
        return page.url != nil && (showsHome || !history.forwardList.isEmpty)
    }

    // Au début de l'historique, « Précédent » ramène à l'accueil, et « Suivant » en repart.
    func back() {
        if let item = history.backList.last { page.load(item) } else { showsHome = true }
    }

    func forward() {
        if showsHome { showsHome = false } else if let item = history.forwardList.first { page.load(item) }
    }

    var isLoading: Bool { !showsHome && page.isLoading }

    // Pendant un chargement, le bouton arrête la page au lieu de la recharger, comme Safari.
    func reloadOrStop() { if isLoading { page.stopLoading() } else { _ = page.reload() } }

    func search() {
        let text = query.trimmingCharacters(in: .whitespaces)
        let isAddress = text.contains(".") && !text.contains(" ")
        let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let url = isAddress
            ? URL(string: text.hasPrefix("http") ? text : "https://" + text)
            : URL(string: "https://www.google.com/search?q=" + encoded)
        guard let url else { return }
        page.load(URLRequest(url: url))
        showsHome = false
    }
}

extension WebPage.Configuration {
    /// Les réglages communs à tous les onglets, préparés une seule fois.
    @MainActor static let search = {
        var configuration = WebPage.Configuration()
        // On se présente comme Safari, sinon Google et d'autres servent leur version basique.
        let safari = Bundle(path: "/Applications/Safari.app")?.infoDictionary?["CFBundleShortVersionString"] ?? "27.0"
        configuration.applicationNameForUserAgent = "Version/\(safari) Safari/605.1.15"
        configuration.userContentController.addUserScript(
            WKUserScript(source: prefetchOnHover, injectionTime: .atDocumentStart, forMainFrameOnly: true, in: .defaultClient))
        return configuration
    }()

    /// Au survol d'un lien, on ouvre la connexion d'avance (preconnect) et on demande à WebKit de
    /// précharger la page (speculation rules, actif par défaut à partir de Safari 27.3).
    private static let prefetchOnHover = """
        const warmed = new Set()
        addEventListener('pointerover', event => {
          const link = event.target.closest?.('a[href^="http"]')
          if (!link || warmed.has(link.href)) return
          warmed.add(link.href)
          const preconnect = Object.assign(document.createElement('link'), {
            rel: 'preconnect', href: new URL(link.href).origin
          })
          const prefetch = Object.assign(document.createElement('script'), {
            type: 'speculationrules', textContent: JSON.stringify({ prefetch: [{ urls: [link.href] }] })
          })
          document.head.append(preconnect, prefetch)
        }, { passive: true })
        """
}

// MARK: - Fenêtre

struct BrowserWindow: View {
    @State private var browser = Browser()

    var body: some View {
        Split(browser: browser)
            .ignoresSafeArea()
            .background(TrafficLights())
            .focusedSceneValue(browser)
    }
}

struct Split: NSViewControllerRepresentable {
    let browser: Browser
    func makeNSViewController(context: Context) -> SplitController { SplitController(browser: browser) }
    func updateNSViewController(_ controller: SplitController, context: Context) {}
}

/// Le split view d'AppKit, celui de Finder et Mail : redimensionnement, repli, curseur
/// et mémorisation de la largeur sont gérés par macOS.
final class SplitController: NSSplitViewController {
    let browser: Browser
    let sidebar: NSSplitViewItem
    private var collapse: NSKeyValueObservation?

    init(browser: Browser) {
        self.browser = browser
        sidebar = NSSplitViewItem(sidebarWithViewController: Self.host(Sidebar(browser: browser)))
        super.init(nibName: nil, bundle: nil)
        let divider = DividerSplitView()
        divider.onClick = { [weak self] in self?.sidebar.isCollapsed = true }
        splitView = divider
        splitView.autosaveName = "Sidebar"
        sidebar.canCollapse = true
        sidebar.minimumThickness = 252
        sidebar.maximumThickness = 408
        addSplitViewItem(sidebar)
        addSplitViewItem(NSSplitViewItem(viewController: Self.host(Content(browser: browser))))
        browser.sidebar = sidebar
        collapse = sidebar.observe(\.isCollapsed) { [weak self] _, _ in
            MainActor.assumeIsolated { if let self { self.browser.sidebarCollapsed = self.sidebar.isCollapsed } }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func host(_ view: some View) -> NSViewController {
        let controller = NSHostingController(rootView: view)
        controller.sizingOptions = []
        return controller
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // Premier lancement : 288 pt. Ensuite, autosaveName restaure la dernière largeur.
        if UserDefaults.standard.object(forKey: "NSSplitView Subview Frames Sidebar") == nil {
            splitView.setPosition(288, ofDividerAt: 0)
        }
    }

    // La zone où l'on peut saisir le séparateur : 4 pt de chaque côté de la ligne.
    override func splitView(_ splitView: NSSplitView, effectiveRect proposedEffectiveRect: NSRect,
                            forDrawnRect drawnRect: NSRect, ofDividerAt dividerIndex: Int) -> NSRect {
        drawnRect.insetBy(dx: -4, dy: 0)
    }
}

/// Séparateur d'épaisseur 0 : la ligne est un calque à nous, qui s'épaissit et bleuit au survol.
final class DividerSplitView: NSSplitView {
    var onClick: () -> Void = {}
    private let line = CALayer()
    private var hovered = false { didSet { if hovered != oldValue { drawLine(animated: true) } } }

    private var lineX: CGFloat { arrangedSubviews.first?.frame.maxX ?? 0 }
    private var collapsed: Bool { arrangedSubviews.first.map(isSubviewCollapsed) ?? true }
    private func onLine(_ event: NSEvent) -> Bool {
        !collapsed && abs(convert(event.locationInWindow, from: nil).x - lineX) <= 4
    }

    override var dividerThickness: CGFloat { 0 }

    override init(frame: NSRect) {
        super.init(frame: frame)
        isVertical = true
        wantsLayer = true
        line.zPosition = 1
        layer?.addSublayer(line)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited,
                                                              .activeInKeyWindow, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        if collapsed { hovered = false }
        drawLine(animated: false)
    }

    override func mouseMoved(with event: NSEvent) { hovered = onLine(event) }
    override func mouseExited(with event: NSEvent) { hovered = false }

    // AppKit suit le glisser jusqu'au relâchement ; si la ligne n'a pas bougé, c'était un clic.
    override func mouseDown(with event: NSEvent) {
        let start = lineX, clicked = onLine(event)
        super.mouseDown(with: event)
        if clicked, lineX == start { onClick() }
    }

    private func drawLine(animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(!animated)
        CATransaction.setAnimationDuration(0.15)
        CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        let width: CGFloat = hovered ? 2 : 1
        line.frame = NSRect(x: lineX - width / 2, y: 0, width: width, height: bounds.height)
        line.backgroundColor = NSColor(hex: hovered ? 0x257DE0 : 0xD4D4D3).cgColor
        line.isHidden = collapsed
        CATransaction.commit()
    }
}

// MARK: - Vues

struct Sidebar: View {
    @Bindable var browser: Browser

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            NavigationButtons(tab: browser.tab)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .frame(height: 44)
                .background(WindowDragArea())
            Button("Nouvel onglet", systemImage: "plus", action: browser.newTab)
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
            List(browser.tabs, selection: $browser.selection) { tab in
                HStack {
                    Text(tab.showsHome || tab.page.title.isEmpty ? "Nouvel onglet" : tab.page.title).lineLimit(1)
                    Spacer()
                    if tab.isLoading { ProgressView().controlSize(.mini) }
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .padding(.horizontal, 8)
        // Le matériau vient de NSSplitViewItem ; on l'éclaircit vers #ECECEB en descendant.
        .background(LinearGradient(stops: [.init(color: Color(hex: 0xECECEB).opacity(0), location: 0),
                                           .init(color: Color(hex: 0xECECEB), location: 0.5)],
                                   startPoint: .top, endPoint: .bottom))
        .backgroundStyle(Color(hex: 0xD4D4D3))
        .foregroundStyle(Color(hex: 0x191919))
        .ignoresSafeArea()
    }
}

struct Content: View {
    @Bindable var browser: Browser

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                if browser.sidebarCollapsed {
                    HeaderButton(title: "Barre latérale", icon: "sidebar.left", action: browser.toggleSidebar)
                    NavigationButtons(tab: browser.tab)
                }
            }
            .padding(.leading, 88)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 44)
            .background(WindowDragArea())
            .overlay(alignment: .bottom) {
                Color(hex: 0xD4D4D3).frame(height: 1)
                if let tab = browser.tab { LoadingBar(tab: tab) }
            }
            Group {
                // La page web reste affichée sous l'accueil : en revenir est instantané, sans flash blanc.
                if let tab = browser.tab {
                    WebView(tab.page).overlay { if tab.showsHome { Home(tab: tab) } }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(.white)
        .backgroundStyle(Color(hex: 0xE5E5E5))
        .foregroundStyle(Color(hex: 0x191919))
        .ignoresSafeArea()
    }
}

/// La page d'accueil d'un onglet : un champ de recherche centré.
struct Home: View {
    @Bindable var tab: Tab
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Rechercher sur Google ou saisir une adresse", text: $tab.query)
            .textFieldStyle(.plain)
            .font(.title3)
            .padding(14)
            .glassEffect(in: .capsule)
            .frame(maxWidth: 560)
            .focused($focused)
            .focusEffectDisabled()
            .onAppear { focused = true } // On peut taper tout de suite.
            .onSubmit(tab.search)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white)
    }
}

/// Fine barre bleue sous le header qui avance pendant qu'une page charge, puis s'efface.
struct LoadingBar: View {
    let tab: Tab
    @State private var progress = 0.0

    var body: some View {
        GeometryReader { proxy in
            Color(hex: 0x257DE0).frame(width: proxy.size.width * progress)
        }
        .frame(height: 2)
        .opacity(tab.isLoading ? 1 : 0)
        .animation(.easeOut(duration: 0.25), value: tab.isLoading)
        // Chaque chargement repart de zéro et la barre ne fait qu'avancer. WebKit annonce souvent
        // presque 100 % bien avant la fin : on plafonne à 90 % tant que la page n'est pas prête,
        // puis la barre se termine et s'efface d'un seul geste.
        .onChange(of: tab.isLoading) {
            if tab.isLoading { progress = 0 } else { withAnimation(.easeOut(duration: 0.25)) { progress = 1 } }
        }
        .onChange(of: tab.page.estimatedProgress) { _, new in
            withAnimation(.easeOut(duration: 0.15)) { progress = max(progress, min(new, 0.9)) }
        }
    }
}

struct NavigationButtons: View {
    let tab: Tab?

    var body: some View {
        HStack(spacing: 0) {
            HeaderButton(title: "Précédent", icon: "arrow.left") { tab?.back() }
                .disabled(tab?.canGoBack != true)
            HeaderButton(title: "Suivant", icon: "arrow.right") { tab?.forward() }
                .disabled(tab?.canGoForward != true)
            HeaderButton(title: tab?.isLoading == true ? "Arrêter" : "Recharger",
                         icon: tab?.isLoading == true ? "xmark" : "arrow.clockwise") { tab?.reloadOrStop() }
                .disabled(tab?.showsHome != false)
        }
    }
}

struct HeaderButton: View {
    let title: String
    let icon: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    var body: some View {
        // Le cadre et la forme cliquable sont dans le label : tout le carré de 28 pt réagit au clic,
        // pas seulement le dessin de l'icône.
        Button(action: action) {
            Label(title, systemImage: icon)
                .labelStyle(.iconOnly)
                .font(.system(size: 12))
                .frame(width: 28, height: 28)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(BackgroundStyle().opacity(hovered && isEnabled ? 1 : 0), in: .rect(cornerRadius: 8))
        .onHover { hovered = $0 }
    }
}

/// Zone vide du header qui déplace la fenêtre quand on la glisse.
struct WindowDragArea: View {
    var body: some View { Color.clear.contentShape(.rect).gesture(WindowDragGesture()) }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

// MARK: - Seule exception aux API d'Apple

/// macOS n'a pas d'API pour placer les feux tricolores. On les met à 16 pt du bord, centrés dans
/// le header de 44 pt, comme l'app Claude. À revoir si une version de macOS change leur mise en page.
struct TrafficLights: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { View() }
    func updateNSView(_ view: NSView, context: Context) {}

    final class View: NSView {
        // AppKit les remet à sa place à chaque mise en page : on les replace dès qu'un cadre change.
        override func viewDidMoveToWindow() {
            guard let close = window?.standardWindowButton(.closeButton),
                  let container = close.superview?.superview else { return }
            for view in [close, container] {
                view.postsFrameChangedNotifications = true
                NotificationCenter.default.addObserver(self, selector: #selector(placeLater),
                                                       name: NSView.frameDidChangeNotification, object: view)
            }
            placeLater()
        }

        // On attend la fin de la passe de mise en page d'AppKit, sinon il nous écrase aussitôt.
        @objc func placeLater() { DispatchQueue.main.async { self.place() } }

        func place() {
            guard let window, let close = window.standardWindowButton(.closeButton),
                  let titlebar = close.superview, let container = titlebar.superview,
                  close.frame.minX != 16 || container.frame.height != 44 else { return }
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
