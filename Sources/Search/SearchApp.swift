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

@MainActor
struct Tab: Identifiable {
    let id = UUID()
    let page = {
        // On se présente comme Safari, sinon Google et d'autres servent leur version basique.
        let safari = Bundle(path: "/Applications/Safari.app")?.infoDictionary?["CFBundleShortVersionString"] ?? "27.0"
        var configuration = WebPage.Configuration()
        configuration.applicationNameForUserAgent = "Version/\(safari) Safari/605.1.15"
        return WebPage(configuration: configuration)
    }()
}

@MainActor @Observable
final class Browser {
    var tabs = [Tab]()
    var selection: Tab.ID?
    var address = ""
    var sidebarCollapsed = false
    @ObservationIgnored weak var sidebar: NSSplitViewItem?

    var page: WebPage? { tabs.first { $0.id == selection }?.page }

    init() { newTab() }

    func newTab() {
        let tab = Tab()
        tabs.append(tab)
        selection = tab.id
    }

    func toggleSidebar() { sidebar?.isCollapsed.toggle() }
    func back() { if let item = page?.backForwardList.backList.last { page?.load(item) } }
    func forward() { if let item = page?.backForwardList.forwardList.first { page?.load(item) } }
    func reload() { _ = page?.reload() }

    func go() {
        let text = address.trimmingCharacters(in: .whitespaces)
        let isAddress = text.contains(".") && !text.contains(" ")
        let query = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let url = isAddress
            ? URL(string: text.hasPrefix("http") ? text : "https://" + text)
            : URL(string: "https://www.google.com/search?q=" + query)
        if let url { page?.load(URLRequest(url: url)) }
    }
}

// MARK: - Fenêtre

struct BrowserWindow: View {
    @State private var browser = Browser()

    var body: some View {
        Split(browser: browser)
            .ignoresSafeArea()
            .background(TrafficLights())
            .focusedSceneValue(browser)
            .onChange(of: browser.page?.url) { browser.address = browser.page?.url?.absoluteString ?? "" }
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
            NavigationButtons(browser: browser)
                .frame(maxWidth: .infinity, alignment: .trailing)
                .frame(height: 44)
                .background(WindowDragArea())
            Button("Nouvel onglet", systemImage: "plus", action: browser.newTab)
                .buttonStyle(.plain)
                .padding(.horizontal, 8)
            List(browser.tabs, selection: $browser.selection) { tab in
                Text(tab.page.title.isEmpty ? "Nouvel onglet" : tab.page.title).lineLimit(1)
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
                    NavigationButtons(browser: browser)
                }
            }
            .padding(.leading, 88)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 44)
            .background(WindowDragArea())
            .overlay(alignment: .bottom) { Color(hex: 0xD4D4D3).frame(height: 1) }
            ZStack {
                if let page = browser.page { WebView(page) }
                if browser.page?.url == nil {
                    TextField("Rechercher sur Google ou saisir une adresse", text: $browser.address)
                        .textFieldStyle(.plain)
                        .font(.title3)
                        .padding(14)
                        .glassEffect(in: .capsule)
                        .frame(maxWidth: 560)
                        .onSubmit(browser.go)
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

struct NavigationButtons: View {
    let browser: Browser

    var body: some View {
        HStack(spacing: 0) {
            HeaderButton(title: "Précédent", icon: "arrow.left", action: browser.back)
            HeaderButton(title: "Suivant", icon: "arrow.right", action: browser.forward)
            HeaderButton(title: "Recharger", icon: "arrow.clockwise", action: browser.reload)
        }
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
            .frame(width: 28, height: 28)
            .background(BackgroundStyle().opacity(hovered ? 1 : 0), in: .rect(cornerRadius: 8))
            .contentShape(.rect)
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
