import AppKit
import SwiftUI

// Cards and addresses at the moment you use them: the kept ones hanging from
// the box the caret is in, the way sign-in accounts do (Accounts.swift), and
// a new one offered a place in the keychain once the page shows it went
// through, the way a password is (Keep.swift): one card over the page, Save
// or Not now, and put off, a card on the tab until you come back to it.
//
// A form's new answers are never asked about: they are kept on their own
// (FormAnswers), and the morning look goes over them.
//
// Saving says nothing when it works: the card going away is the answer.

/// A number of yours for a phone box on its own: from your card in
/// Contacts, then the Wallet's addresses, one row a number.
struct KnownPhone: Equatable, Identifiable {
    /// As it is kept, "+1 (415) 555-0100".
    let number: String
    /// Where it is kept: "Contact card · mobile", "Serena K., 221 Mission St".
    let from: String
    var id: String { KnownPhone.key(number) }

    /// The last ten digits: "+1 415 555 0100" and "(415) 555-0100" are one.
    static func key(_ number: String) -> String { String(number.filter(\.isNumber).suffix(10)) }

    /// Every number known, read off the main thread, heard on it.
    static func all(_ done: @escaping @MainActor ([KnownPhone]) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let card = MeCard.phones().map { KnownPhone(number: $0.number, from: ["Contact card", $0.label].filter { !$0.isEmpty }.joined(separator: " · ")) }
            var seen = Set<String>()
            let phones = card.filter { $0.id.count >= 7 && seen.insert($0.id).inserted }
            DispatchQueue.main.async { MainActor.assumeIsolated { done(Array(phones.prefix(5))) } }
        }
    }
}

extension Browser {
    struct WalletChoices: Equatable {
        let tab: Tab.ID
        var spot: CGRect
        let group: WalletField.Group
        /// The page the list was made for: a pick fills only that one.
        let origin: String
        /// "Fill the form" on top, when the form holds enough (FormFill).
        var form: FormOffer? = nil
        /// The page dark under the box, so the list is too.
        var dark: Bool? = nil
        /// "Fill your profile first" under it: the profile is empty and an
        /// agent could get to know you (docs/forms.md).
        var knowMe = false
        /// Your numbers, for a phone box on its own.
        var phones: [KnownPhone] = []
        /// What the box asks (`WalletField.box`): a name box's rows say
        /// the name, an email box's the email, the street under it.
        var box = ""
        var count: Int { first + (group == .phone ? phones.count : 0) }
        /// All Cards or All Addresses as the last row; a phone's list is
        /// only its numbers.
        var all: Bool { false }
        /// The row a card or an address is on, past the form's rows.
        var first: Int { (form == nil ? 0 : 1) + (knowMe ? 1 : 0) }
    }

    // MARK: - the list under a box

    /// The caret came into a box a card or an address goes in, or left it.
    /// The list shows while the box is empty; typing puts it away.
    func walletField(_ tab: Tab, _ field: WalletField?) {
        // An extension that took cards or addresses Chrome's way (a
        // password manager's) has those boxes: its menu alone, never Arc's
        // list beside it (docs/password-manager-fields.md).
        if let field, PasswordManagers.walletOwner(cards: field.group == .card) != nil {
            if walletList?.tab == tab.id { walletList = nil }
            return
        }
        if let field, offersAutofill(tab), walletBoxEmpty != field.empty { walletBoxEmpty = field.empty }
        if let field, field.group == .phone { return phoneField(tab, field) }
        // Escape said no on this page: none of its boxes asks again.
        if let field, field.group == .form || field.group == .address, tab.wallet.declined(on: tab.address) {
            if walletList?.tab == tab.id { walletList = nil }
            return
        }
        // A form's box, or an address's: the form's row is worked out first,
        // and the addresses, if any, join it (FormFill.offerForm).
        if let field, field.group != .card, offersAutofill(tab), !tab.shy {
            walletLowering?.cancel()
            // Typed in, as anywhere: the box is yours now, and the row
            // goes until the caret comes to an empty one.
            guard field.empty else {
                if walletList?.tab == tab.id { walletList = nil }
                return
            }
            // The same form a moment later, the box scrolled or another box
            // of it: the list only moves. The caret speaks on every frame of
            // a scroll, and working the form out again each time read every
            // box and the keychain per frame.
            if var list = walletList, list.tab == tab.id, list.group == .address, field.group == .address,
               Date().timeIntervalSince(tab.wallet.form.planned) < 5 {
                if list.spot != field.spot || list.box != field.box { list.spot = field.spot; list.box = field.box; walletList = list }
                return
            }
            // The same box of a form a moment later, scrolled: its pale
            // value is in the page already. Another box reads the form
            // again, which a step swapped in by the page needs.
            if field.group == .form {
                let key = "\(field.box)|\(field.spot.minX.rounded())|\(field.spot.width.rounded())"
                if tab.wallet.form.box == key, Date().timeIntervalSince(tab.wallet.form.planned) < 5 { return }
                tab.wallet.form.box = key
            }
            if FormFill.on {
                offerForm(tab, field)
                return
            }
            guard field.group == .address else {
                if walletList?.tab == tab.id { walletList = nil }
                return
            }
        }
        guard let field, field.empty else {
            guard walletList?.tab == tab.id else { return }
            if field != nil {
                walletList = nil
                return
            }
            walletLowering?.cancel()
            // A beat later, as with the accounts: a click on a row takes
            // the caret out of the page first.
            let work = DispatchWorkItem { [weak self] in
                guard let self, walletList?.tab == tab.id else { return }
                walletList = nil
            }
            walletLowering = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
            return
        }
        walletLowering?.cancel()
    }

    /// A phone box on its own, a sign-in by text (Partiful's): your numbers
    /// hang from it while it is empty, as the accounts do from a name box.
    private func phoneField(_ tab: Tab, _ field: WalletField) {
        walletLowering?.cancel()
        guard field.empty, prefs.fillsCards, offersAutofill(tab) else {
            if walletList?.tab == tab.id { walletList = nil }
            return
        }
        // The same box scrolled: only the list moves.
        if var list = walletList, list.tab == tab.id, list.group == .phone {
            if list.spot != field.spot { list.spot = field.spot; walletList = list }
            return
        }
        // Heard back a moment later: only while the caret is still where it was.
        let origin = Tab.originOf(tab.address), beat = tab.wallet.beat
        KnownPhone.all { [weak self, weak tab] phones in
            guard let self, let tab, tab.wallet.beat == beat, self.offersAutofill(tab), Tab.originOf(tab.address) == origin else { return }
            guard !phones.isEmpty else {
                if self.walletList?.tab == tab.id { self.walletList = nil }
                return
            }
            var list = WalletChoices(tab: tab.id, spot: field.spot, group: .phone,
                                     origin: origin, dark: field.dark)
            list.phones = phones
            if self.walletList != list { self.walletList = list }
        }
    }

    /// A row of the list, picked. A card waits for Touch ID; an address goes
    /// straight in.
    func chooseWallet(_ index: Int) {
        walletLowering?.cancel()
        guard let list = walletList, let tab = autofillTab(list.tab) else { return }
        if list.form != nil, index == 0 { return fillForm() }
        if list.knowMe, index == (list.form == nil ? 0 : 1) { return getToKnowMe() }
        let index = index - list.first
        walletList = nil
        guard Tab.originOf(tab.address) == list.origin else { return }
        let site = Browser.site(tab.address?.host() ?? "")
        switch list.group {
        case .card, .address:
            break
        case .phone:
            guard list.phones.indices.contains(index) else { return }
            tab.walletFill(["phone": list.phones[index].number], what: .phone, origin: list.origin) { _ in }
        case .form:
            break
        }
    }

    /// The page went: a new document, or an app's next step at a new
    /// address. Its lists go with it, and the form read off it, so nothing
    /// of the last step hangs over the next one.
    func walletPageLeft(_ tab: Tab) {
        tab.wallet.beat += 1
        tab.wallet.form.plan = nil
        tab.wallet.form.planned = .distantPast
        if walletList?.tab == tab.id { walletLowering?.cancel(); walletList = nil }
        if codeList?.tab == tab.id { codeList = nil }
        if codeWatch.tab == tab.id { codeWatch.stop() }
    }

    /// An address without its #section.
    static func unhashed(_ url: URL?) -> String? {
        guard let url else { return nil }
        var parts = URLComponents(url: url, resolvingAgainstBaseURL: false)
        parts?.fragment = nil
        return parts?.string ?? url.absoluteString
    }

    /// Escape, or the tab gone. On a form's or an address's box it is a no
    /// for the page: its next box doesn't ask again, and ⌥↩ still fills.
    func dropWallet() {
        if let list = walletList, list.group == .form || list.group == .address, let tab = autofillTab(list.tab) {
            tab.wallet.declined = WalletWatch.page(tab.address)
        }
        walletList = nil
    }

    /// ↑ and ↓, round the ends; All Cards or All Addresses is the last row.
    func moveWallet(_ by: Int) {
        guard let list = walletList else { return }
        let count = list.count + (list.all ? 1 : 0)
        walletLit = walletShown.map { ($0 + by + count) % count } ?? (by > 0 ? 0 : count - 1)
        walletChosen = true
    }

    /// The pointer on a row lights it, as the arrows do.
    func pointWallet(_ at: Int) {
        walletLit = at
        walletChosen = true
    }

    /// The row lit now: the first while the box is empty, one the arrows or
    /// the pointer came to at any time. With words typed into the box and
    /// no row chosen, none is, and Return sends the form as it would.
    var walletShown: Int? { walletChosen || walletBoxEmpty ? walletLit : nil }

    /// Return on a lit row; false when none is lit, so the key is the page's.
    func chooseWalletLit() -> Bool {
        guard let walletLit = walletShown, let list = walletList else { return false }
        let count = list.count
        if walletLit == count, list.all {
            openAll(.autofill)
            return true
        }
        guard walletLit < count else { return false }
        chooseWallet(walletLit)
        return true
    }

    /// The tab went somewhere else.
    func payMoved(_ tab: Tab, to url: URL) {
        if fileWaiting(for: tab) { cancelFileAnswer() }
        tab.wallet.form.guided = nil
        // Answers sent: kept once the new page is there.
        if let at = tab.wallet.answered?.at {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak tab] in
                guard let tab, tab.wallet.answered?.at == at else { return }
                tab.answersSettle()
            }
        }
    }
}

// MARK: - the list

/// The cards or addresses kept, hanging from the box the caret is in, drawn
/// as the sign-in accounts are.
struct WalletList: View {
    @ObservedObject var browser: Browser
    let list: Browser.WalletChoices

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let offer = list.form {
                FormFillRow(offer: offer, lit: browser.walletShown == 0, point: { browser.pointWallet(0) }) { browser.chooseWallet(0) }
            }
            if list.knowMe {
                let at = list.form == nil ? 0 : 1
                KnowMeRow(lit: browser.walletShown == at, point: { browser.pointWallet(at) }) { browser.chooseWallet(at) }
            }
            switch list.group {
            case .card, .address:
                EmptyView()
            case .phone:
                ForEach(Array(list.phones.enumerated()), id: \.element.id) { index, phone in
                    FieldListRow(title: phone.number, detail: phone.from, used: nil,
                                 lit: browser.walletShown == index + list.first,
                                 point: { browser.pointWallet(index + list.first) },
                                 pick: { browser.chooseWallet(index + list.first) }) {
                        FieldListWell(glyph: "phone")
                    }
                }
            case .form:
                EmptyView()
            }
        }
        .dropFrame(width: max(280, min(360, list.spot.width)))
        .pageScheme(dark: list.dark)
        .offset(x: list.spot.minX, y: list.spot.maxY + 6)
    }

}
