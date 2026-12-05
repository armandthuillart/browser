import AppKit
import Combine
import SwiftUI
import UniformTypeIdentifiers

// A chat in full, in a column on the right of the window: the chat of the
// tab in front, or the one pinned there. The ⌘J field stays for the
// quick; Expand hands its chat over here, and a task's is here too. The
// column is the window's, as the sidebar is, and comes and goes the way
// the errors sheet does (DevRoom): the page held, the column and the
// page's new outline moved on one curve, WebKit given the width the page
// shows along the way.

enum ChatLook {
    /// As Messages (iOS 26, measured 2026-10-11): the bubbles near the
    /// column's edge, 12 in, their tails hanging under their corners; the
    /// field and what stands over it (the choices, a page's ideas) deeper,
    /// 20 in, as Messages' field stands in from its bubbles.
    static let turnsInset: CGFloat = 12
    static let fieldInset: CGFloat = 20
    /// The column's width now: the window's, as dragged (Browser.chatWidth),
    /// less in a room too narrow for it (fit).
    @MainActor static var width: CGFloat { fit(dragged) }
    /// As dragged, whatever the room.
    @MainActor static var dragged: CGFloat = stored
    /// The most the room leaves it, the page keeping 400 as it does beside
    /// the developer tools (DevLook.pageBeside); measured as the window
    /// lays the room out (ContentView).
    @MainActor static var widest: CGFloat = .infinity
    static let normal: CGFloat = 380
    static let least: CGFloat = 320
    static let most: CGFloat = 620

    /// `width` in this room: never wider than it leaves, nor under 320.
    @MainActor static func fit(_ width: CGFloat) -> CGFloat { max(least, min(width, widest)) }

    /// The width it was last left at, or the usual one.
    static var stored: CGFloat {
        let kept = Store.settings.double(forKey: "chat.width")
        return kept > 0 ? min(most, max(least, kept)) : normal
    }
}

extension Browser {
    /// The chat's column is on the window's left: the tabs' column is on
    /// the right, and the two stand on either side of the page.
    var chatLeads: Bool { flank == .right }

    /// A question about what is on screen belongs to Peek while it is up.
    var chatPage: Tab? { peekFront.page ?? active }

    /// Peek pages are alive outside the tab row until kept or closed.
    func chatTab(_ id: Tab.ID) -> Tab? {
        tabs.first { $0.id == id } ?? outside.first { $0.id == id }
    }
}

/// The page, and the column when it is out, in from the card's edges, the
/// page taking what is left.
struct ChatRoom: Layout {
    var open: Bool
    var rim: DevRoom.Rim
    var width: CGFloat
    /// The column on the left of the page (Browser.chatLeads).
    var leading = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let page = subviews.first else { return }
        guard subviews.count > 1 else {
            page.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size))
            return
        }
        let pageRect = pageFrame(in: bounds)
        let column = CGRect(x: leading ? bounds.minX + rim.inset : bounds.maxX - rim.inset - width, y: bounds.minY + rim.inset,
                            width: width, height: bounds.height - 2 * rim.inset)
        page.place(at: pageRect.origin, proposal: ProposedViewSize(pageRect.size))
        subviews[1].place(at: column.origin, proposal: ProposedViewSize(column.size))
    }

    func pageFrame(in bounds: CGRect) -> CGRect {
        var pageRect = bounds
        if open {
            pageRect.size.width = max(240, bounds.width - ChatRoom.room(rim, width: width))
            if leading { pageRect.origin.x = bounds.maxX - pageRect.width }
        }
        return pageRect
    }

    /// What the column takes from the page.
    static func room(_ rim: DevRoom.Rim, width: CGFloat) -> CGFloat { width + rim.gap + rim.inset }
}

// MARK: - its edge

/// The column's edge, in the air between it and the page: nothing drawn at
/// rest, under the pointer the resize cursor and a short grip, as a split's
/// divider (SplitDivider). Dragged, the page is held and takes its new width
/// once, when the edge is let go; a double click puts it back at 380.
struct ChatEdge: View {
    let browser: Browser
    @State private var hovering = false
    @State private var held = false

    var body: some View {
        ZStack {
            Capsule()
                .fill(Palette.ink.opacity(held ? 0.5 : 0.28))
                .frame(width: 3, height: 28)
                .opacity(hovering || held ? 1 : 0)
                .animation(Motion.quick, value: hovering || held)
            EdgeHandle(
                changed: { travel in
                    if !held {
                        held = true
                        browser.chatGrabbed = ChatLook.width
                        browser.chatSizing = true
                    }
                    let wanted = (browser.chatGrabbed ?? browser.chatWidth) + (browser.chatLeads ? travel : -travel)
                    // Within what the room allows, so what is kept is
                    // what was seen.
                    browser.chatWidth = ChatLook.fit(min(ChatLook.most, wanted.rounded()))
                },
                ended: { _, _ in
                    held = false
                    browser.settleChatWidth()
                },
                doubled: {
                    browser.chatWidth = ChatLook.normal
                    browser.settleChatWidth()
                },
                hover: { hovering = $0 }
            )
        }
        .frame(width: Backdrop.inset)
        .frame(maxHeight: .infinity)
    }
}

// MARK: - the window's column


extension Browser {
    /// The edge let go: the width kept, and the page given it, a frame on.
    func settleChatWidth() {
        chatGrabbed = nil
        Store.settings.set(Double(chatWidth), forKey: "chat.width")
        DispatchQueue.main.async { [self] in
            var still = Transaction()
            still.disablesAnimations = true
            withTransaction(still) { chatSizing = false }
        }
    }

    /// The menu command or column controls put the chat out or away.
    func toggleChat() {
        if chatMovement.target ?? chatOpen { hideChat() }
        else if panelExtension != nil { moveChat(open: true) }
    }

    /// Hide Chat, its key and the menu's: the column away, whatever it
    /// shows. An extension's panel in it is closed too, once the column
    /// has gone, so it slides out with the panel in it, not the chat.
    func hideChat() {
        guard chatOpen else {
            // The model can already be closed while its presentation remains.
            // Keep that attempted close in the same trace as the × button.
            moveChat(open: false)
            return
        }
        let panel = panelExtension.map { ($0, panelTabID, panelContextID) }
        moveChat(open: false)
        guard let (id, tabID, contextID) = panel else { return }
        let generation = chatMovement.generation
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self, !self.chatOpen, self.chatMovement.generation == generation else { return }
            for owner in Extensions.all where owner.panelPages(in: self).contains(where: { $0.contextID == contextID }) {
                owner.closePanel(id, in: self, tabID: tabID, contextID: contextID)
            }
            ChromiumSidePanel.shared.closePanel(contextID: contextID)
        }
    }

    /// As ⌘S moves the tabs' column: the page held first, in a pass of
    /// its own, the column built there, unseen; then the window laid out
    /// once, where everything ends up, with no animation round it, and the
    /// page's outline and the column drawn there from where they were by
    /// Core Animation on one curve (Reshape, ChatColumnView); WebKit follows
    /// the width shown along the way and is let go after they arrive.
    /// Open requests reach this coordinator even while a queued close
    /// still has the model open; it owns the latest intent, not that frame.
    func moveChat(open: Bool) {
        if !open { FeedbackDiagnostics.shared.chatClose(.intent, open: chatOpen, moving: chatMoving) }
        let move: Int
        switch chatMovement.request(open: open, current: chatOpen, moving: chatMoving) {
        case .unchanged:
            if !open { chatColumnView?.slide(shown: false) }
            if !open, !chatOpen, chatRestoration != nil { restoreAfterChat() }
            if !open { FeedbackDiagnostics.shared.chatClose(.skipped, open: chatOpen, moving: chatMoving) }
            return
        case .cancelled:
            chatColumnView?.slide(shown: open)
            chatMoving = false
            if open {
                // The superseded opening completion can no longer give
                // the field its keys. Finish that handoff on the reversal.
                chatFocus += 1
            } else {
                chatRestoration = nil
            }
            Reshape.pace = .reshape
            if !open { FeedbackDiagnostics.shared.chatClose(.completed, open: chatOpen, moving: chatMoving) }
            return
        case .move(let generation):
            move = generation
        }
        if open, chatRestoration == nil {
            chatRestoration = ChatRestoration(in: chatColumnView?.window ?? BrowserWindows.shared.window(for: self),
                                              page: chatPage?.id, field: fieldShowing)
        }
        let pace: Reshape.Pace = open ? .arrive : .depart
        chatMoving = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60) { [self] in
            guard chatMovement.isCurrent(move) else { return }
            Reshape.pace = pace
            let asked = CACurrentMediaTime()
            StageView.mark("chat-change", ["open": open])
            // Like Split's model writes, this must reach Observation
            // outside an explicit transaction. SwiftUI can lay out from
            // willSet inside one, reading the old chatOpen and retaining
            // its old page width while the native host slides to the new
            // state. Core Animation owns the motion, not this write.
            chatOpen = open
            chatColumnView?.slide(shown: open)
            if !open { FeedbackDiagnostics.shared.chatClose(.applied, open: chatOpen, moving: chatMoving) }
            // Counted from when Core Animation was handed the curves, in
            // the pass this lays out, not from now: on a busy Mac, or with
            // the window's glass, that pass came a fifth of a second later,
            // past the curve's own length, and the page was let go before
            // it, at its new width in one frame (feedback #89). So until
            // that pass has come it is waited for (Reshape.landed).
            DispatchQueue.main.async { [self] in
                guard chatMovement.isCurrent(move) else { return }
                if !open { restoreAfterChat() }
                Reshape.landed(after: asked, pace: pace) { [self] in
                    guard chatMovement.isCurrent(move), chatMoving else {
                        if !open { FeedbackDiagnostics.shared.chatClose(.superseded, open: chatOpen, moving: chatMoving) }
                        return
                    }
                    StageView.mark("chat-arrived")
                    chatMovement.complete(move)
                    chatMoving = false
                    if !open { FeedbackDiagnostics.shared.chatClose(.completed, open: chatOpen, moving: chatMoving) }
                    Reshape.pace = .reshape
                    // Out: the cursor in its field, to say something at once.
                    if open { chatFocus += 1 }
                }
            }
        }
    }

    private func restoreAfterChat() {
        let saved = chatRestoration
        let borrowed = saved != nil
        chatRestoration = nil
        guard borrowed else { return }
        let window = chatColumnView?.window ?? BrowserWindows.shared.window(for: self)
        if let current = window?.firstResponder as? NSView, let column = chatColumnView {
            let control = (current as? NSTextView).flatMap { $0.isFieldEditor ? $0.delegate as? NSView : nil } ?? current
            if control.window === window, !control.isDescendant(of: column) { return }
        }
        if saved?.restore(in: window, page: chatPage?.id, field: fieldShowing) == true { return }
        if fieldShowing { askFocus() }
        else if editingTab == nil, !finding, let page = chatPage?.builtPage, let window = page.window {
            window.makeFirstResponder(page)
        }
    }
}
/// is (ColumnView). Faded and slid by SwiftUI, every frame of the motion
/// laid the window out again on the main thread, the page's room with it,
/// 4 to 7 ms a frame on a 120 Hz screen, and any frame's commit could wait
/// on the window server. Now the motion is one commit, and the render
/// server draws it.
///
/// Wider than the column by the air on its left, where its edge is
/// dragged (ChatEdge).
struct ChatColumnHost: NSViewRepresentable {
    let browser: Browser
    /// Out, or on its way away: see `ChatColumnView.slide`.
    let shown: Bool
    let corner: CGFloat
    let width: CGFloat
    /// On the window's left (Browser.chatLeads). Read off the browser in
    /// update, a change of side alone left the column dressed for the old
    /// one, its air on the wrong side, as nothing told SwiftUI to update it.
    let leading: Bool

    func makeNSView(context: Context) -> ChatColumnView {
        ChatColumnView(browser: browser, corner: corner, width: width)
    }

    /// As big as it is placed: asked of AppKit, the hosting view inside
    /// would measure the whole column in every pass of the window's.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ChatColumnView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }

    func updateNSView(_ view: ChatColumnView, context: Context) {
        view.dress(corner: corner, width: width, leading: leading)
        // An update queued before a close must not reopen the native host.
        view.slide(shown: browser.chatOpen)
    }

    static func dismantleNSView(_ view: ChatColumnView, coordinator: ()) {
        if view.browser?.chatColumnView === view { view.browser?.chatColumnView = nil }
        // Let go of a turn later: its hosting view's teardown, in the pass
        // that also gives the page its new width, made one long one.
        DispatchQueue.main.async { withExtendedLifetime(view) {} }
    }
}

/// What the column's own hosting view is told by the window's.
@MainActor
final class ChatColumnLook: ObservableObject {
    @Published var corner: CGFloat
    @Published var width: CGFloat
    /// On the window's left (Browser.chatLeads).
    @Published var leading: Bool

    init(corner: CGFloat, width: CGFloat, leading: Bool) {
        self.corner = corner
        self.width = width
        self.leading = leading
    }
}

private struct ChatColumnRoot: View {
    let browser: Browser
    @ObservedObject var look: ChatColumnLook
    @ObservedObject private var here = ExtensionsHere.shared
    @ObservedObject private var chromiumPanels = ChromiumSidePanel.shared

    var body: some View {
        ZStack {
            // Every sign-in's panels in this window: one stays open as the
            // window goes to a space of another (ExtensionSignIns).
            ForEach(Extensions.all.flatMap { $0.panelPages(in: browser) }, id: \.contextID) { page in
                ExtensionSidePanelColumn(browser: browser, page: page, corner: look.corner, width: look.width)
                    .opacity(browser.panelExtension == page.id && browser.panelContextID == page.contextID ? 1 : 0)
                    .allowsHitTesting(browser.panelExtension == page.id && browser.panelContextID == page.contextID)
            }
            if #available(macOS 15.4, *) {
                ForEach(chromiumPanels.panels(in: browser)) { panel in
                    ChromiumSidePanelColumn(browser: browser, panel: panel, width: look.width)
                        .opacity(browser.panelExtension == panel.extensionID && browser.panelContextID == panel.contextID ? 1 : 0)
                        .allowsHitTesting(browser.panelExtension == panel.extensionID && browser.panelContextID == panel.contextID)
                }
            }
        }
            .padding(look.leading ? .trailing : .leading, Backdrop.inset)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: look.leading ? .leading : .trailing)
            // A hosting view of its own is told the title bar's height as
            // safe area: with the tabs in the sidebar the column's top is
            // under the title bar, and it came down from the page's top.
            .ignoresSafeArea()
    }
}

final class ChatColumnView: NSView {
    weak var browser: Browser?
    private let look: ChatColumnLook
    private let host: Host
    /// For `bench pace`: how often the column's hosting view was laid
    /// out, and how long its first layout, the column built, took.
    static var layouts = 0
    static var built: Double = 0

    private final class Host: NSHostingView<ChatColumnRoot> {
        private var first = true
        override func layout() {
            ChatColumnView.layouts += 1
            guard first, window != nil else { return super.layout() }
            first = false
            let start = CACurrentMediaTime()
            super.layout()
            ChatColumnView.built = (CACurrentMediaTime() - start) * 1000
        }
    }
    /// Out, as last told; nil before the first telling.
    private var out: Bool?

    /// The native host can still be drawn while the model says closed.
    var shown: Bool {
        out == true || (host.layer?.presentation()?.opacity ?? host.layer?.opacity ?? 0) > 0
    }

    init(browser: Browser, corner: CGFloat, width: CGFloat) {
        self.browser = browser
        look = ChatColumnLook(corner: corner, width: width, leading: browser.chatLeads)
        host = Host(rootView: ChatColumnRoot(browser: browser, look: look))
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        host.wantsLayer = true
        host.layer?.masksToBounds = false
        host.autoresizingMask = [.width, .height]
        // Its size is the one it is given, never one it works out.
        host.sizingOptions = []
        addSubview(host)
        browser.chatColumnView = self
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        host.frame = bounds
    }

    /// Only while it is out: on its way away the page's clicks go through.
    /// Slid with the page under the band with the lights (Reshape.slide).
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil { Reshape.carriers.add(self) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        out == true ? super.hitTest(point) : nil
    }

    func dress(corner: CGFloat, width: CGFloat, leading: Bool) {
        if look.corner != corner { look.corner = corner }
        if look.width != width { look.width = width }
        if look.leading != leading { look.leading = leading }
    }

    /// In from past the window's edge and away past it again, as the tabs'
    /// column comes and goes (ColumnView.slide), on the page's arriving
    /// curve and the leaving one. Faded in from nothing, a little way, it
    /// came too suddenly. The model is where it ends up; the first telling
    /// stands as told. Told again on the way, it turns back from wherever
    /// it has got to.
    func slide(shown now: Bool) {
        guard let layer = host.layer else { return }
        guard now != out else {
            // A closed column must stay closed if the render server drops
            // its animations on wake or when this host is reattached.
            if !now {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                layer.opacity = 0
                CATransaction.commit()
            }
            return
        }
        let was = out
        out = now
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        let seen = layer.presentation()
        let fromOpacity = seen?.opacity ?? layer.opacity
        let moving = layer.animation(forKey: "chat.slide") != nil
        StageView.mark("chat-slide", ["out": now, "was": was.map { $0 ? 1 : 0 } ?? -1])
        let fromX = (seen?.value(forKeyPath: "transform.translation.x") as? CGFloat) ?? 0
        let travel = (look.width + Backdrop.inset + ChatColumnView.beyond) * (look.leading ? -1 : 1)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.removeAnimation(forKey: "chat.slide")
        layer.removeAnimation(forKey: "chat.fade")
        // Hidden in the model when closed. A departing column stays drawn
        // only for its curve, never by a retained animation alone: losing
        // that animation used to reveal an inert column (705, 710).
        layer.opacity = now ? 1 : 0
        CATransaction.commit()
        guard let was else { return }
        let pace: Reshape.Pace = now ? .arrive : .depart
        guard !still else {
            // With less motion it fades, where it is.
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = fromOpacity
            fade.toValue = now ? 1 : 0
            fade.duration = pace.duration
            fade.timingFunction = pace.timing
            layer.add(fade, forKey: "chat.fade")
            return
        }
        if !now {
            let visible = CABasicAnimation(keyPath: "opacity")
            visible.fromValue = fromOpacity
            visible.toValue = fromOpacity
            visible.duration = pace.duration
            layer.add(visible, forKey: "chat.fade")
        }
        // Added to wherever AppKit puts it, so it holds however the pass
        // lays the column out; away, it stays where the motion leaves it
        // until it is taken out.
        let move = CABasicAnimation(keyPath: "transform.translation.x")
        move.isAdditive = true
        // Not yet out, nor on its way: it comes from past the edge.
        move.fromValue = now && !was && !moving ? travel : fromX
        move.toValue = now ? 0 : travel
        move.duration = pace.duration
        move.timingFunction = pace.timing
        if !now {
            move.fillMode = .forwards
            move.isRemovedOnCompletion = false
        }
        layer.add(move, forKey: "chat.slide")
    }

    /// How far past the window's edge it starts and ends, its shadow too.
    static let beyond: CGFloat = 40
}

// MARK: - what it shows

/// The chat in the column, kept current: a live session looked at ten
/// times a second while it works (its words come a token at a time, and
/// nothing redraws for each), a kept one as the store has it. Published
