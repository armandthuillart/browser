import AppKit

// Every row of Settings by name, so the search at the top of the sidebar
// finds the switch itself and not only the page it is on, the way a launcher's
// does. A result is the page, and under it the rows on it that answered;
// choosing a row opens its page and brings the row into view.

/// One row somewhere in Settings: what it is called there, the other words
/// someone might look for it by, and the page it lives on. Its `id` is what
/// the row wears on the page, so the page can scroll to it.
struct SettingsItem: Identifiable, Hashable {
    let id: String
    let page: SettingsPage
    let title: String
    var words = ""
    /// Audited ownership, when known. Kept separate from the display title,
    /// persisted values and IDs; unreviewed settings do not default to global.
    var scope: SettingsScope? { SettingsScope.of(anchor: id) }
    /// The row some settings only show under another one: grain only with a
    /// color behind the page. While it isn't there, the row it waits
    /// beneath is the one brought into view.
    var within: String?
    var shown: @MainActor (Preferences) -> Bool = { _ in true }

    static func == (a: SettingsItem, b: SettingsItem) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }

    /// Where the page should scroll to find it as things are set now.
    @MainActor
    func anchor(_ prefs: Preferences) -> String {
        shown(prefs) ? id : within ?? id
    }

    func score(_ query: String, bundle: Bundle = .main) -> Double? {
        SettingsMatch.score(query, title: SettingsWords.text(title, bundle: bundle), words: words + " " + title + " " + page.englishTitle + " " + SettingsWords.text(page.englishTitle, bundle: bundle))
    }

    /// Every row, the shortcuts with the keys they have now, so ⌥⌘Y finds
    /// History once it has been given it.
    @MainActor
    static var all: [SettingsItem] {
        fixed.filter { $0.id != "engine-default" || EngineRules.available }
            + Keymap.shared.index
    }


    private static let fixed: [SettingsItem] = [
        SettingsItem(id: "shield-lists", page: .privacy, title: "Filter lists", words: "ad blocker easylist privacy custom subscription update"),
        SettingsItem(id: "agents-row", page: .agents, title: "Group agent tabs",
                     words: "agents agent tabs routine routines terminal claude code codex hide sidebar row foot distracting quiet"),
        // General
        SettingsItem(id: "default-browser", page: .general, title: "Default browser",
                     words: "make default links open from other apps mail slack",
                     within: "updates", shown: { _ in !Links.isDefault }),
        SettingsItem(id: "search-engine", page: .search, title: "Search with",
                     words: "search engine google duckduckgo ddg bing ecosia startpage kagi brave qwant custom default"),
        SettingsItem(id: "search-suggest", page: .search, title: "Suggest searches from your search engine",
                     words: "autocomplete suggestions google duckduckgo bing ecosia startpage kagi brave qwant",
                     within: "search-engine", shown: { $0.engine != .custom }),
        SettingsItem(id: "site-search", page: .search, title: "Sites",
                     words: "tab site search youtube github wikipedia chatgpt keyword alias shortcut opensearch arc scope add"),
        SettingsItem(id: "site-search-space", page: .search, title: "Keyboard shortcut",
                     words: "space or tab site search alias keyword shortcut start activate trigger chrome search engines"),
        SettingsItem(id: "quick-action:new-document", page: .search, title: "New document",
                     words: "quick action alias doc notion google docs create page shortcut"),
        SettingsItem(id: "quick-action:new-meeting", page: .search, title: "New meeting",
                     words: "quick action alias meet google meet create call shortcut"),
        SettingsItem(id: "warn-quit", page: .general, title: "Warn Before Quitting",
                     words: "warn confirm ask quit quitting close closing cmd q ⌘q accidentally"),
        SettingsItem(id: "bring-in", page: .general, title: "Bring in from another browser",
                     words: "import move switch chrome arc dia brave edge tabs passwords extensions"),

        // Small Window

        // General, in builds with Chromium (`all`)
        SettingsItem(id: "engine-default", page: .general, title: "Default engine",
                     words: "engine chromium webkit chrome safari blink auto default new tabs memory general"),

        // General › Bring In
        SettingsItem(id: "bring-tabs", page: .bringIn, title: "Bring tabs in",
                     words: "import tabs pinned from another browser chrome arc dia brave edge profile"),
        SettingsItem(id: "import-passwords", page: .bringIn, title: "Bring passwords in",
                     words: "import passwords from another browser chrome arc dia brave edge"),
        SettingsItem(id: "import-cards", page: .bringIn, title: "Bring cards and addresses in",
                     words: "import cards credit card addresses autofill wallet from another browser chrome arc dia brave edge safari contacts"),
        SettingsItem(id: "import-firefox", page: .bringIn, title: "Bring in from Zen or Firefox",
                     words: "import zen firefox mozilla bookmarks history places profile passwords logins csv export"),
        SettingsItem(id: "import-bookmarks-file", page: .bringIn, title: "Bring bookmarks in from a file",
                     words: "import bookmarks html file export safari firefox netscape"),
        SettingsItem(id: "import-history-file", page: .bringIn, title: "Bring history in from a file",
                     words: "import history csv json file export safari visits"),
        SettingsItem(id: "other-history", page: .bringIn, title: "History from other browsers",
                     words: "history other browsers chrome arc dia brave edge read privacy suggestions habits usual tab agents stop"),
        SettingsItem(id: "import-extensions", page: .bringIn, title: "Bring extensions in",
                     words: "import extensions from another browser chrome arc dia brave edge"),

        // While You Browse

        // Agents
        SettingsItem(id: "bench", page: .agents, title: "Let agents use Arc",
                     words: "bench script socket automation testing developer drive"),
        SettingsItem(id: "agents-messages", page: .agents, title: "Messages",
                     words: "sms text chats send one-time code two-factor 2fa verification imessage"),
        SettingsItem(id: "agents-elsewhere", page: .agents, title: "Ask on my other devices",
                     words: "iphone phone approve approval yes pay send handoff other mac sync face id touch id remote confirm"),
        SettingsItem(id: "agents-sites", page: .agents, title: "Sites",
                     words: "always never allow deny exceptions site rules post send upload without asking"),
        SettingsItem(id: "agents-ask-sound", page: .agents, title: "Sound for questions",
                     words: "sound chime ding mute quiet silent alert notification question needs you"),
        SettingsItem(id: "agents-asking", page: .agents, title: "Agents ask first",
                     words: "ask auto bypass permission mode confirm approve send pay delete upload sign in my tabs allow full access mac files terminal sandbox shell browser only"),
        SettingsItem(id: "dev-agents-allowed", page: .developers, title: "Let agents use Arc",
                     words: "outside agents claude code codex cli mcp arc command drive arc agents use arc bench"),
        SettingsItem(id: "agents-details", page: .agents, title: "How to Ask",
                     words: "disconnect remove how to ask connection details"),

        // Developers
        SettingsItem(id: "dev-offer", page: .developers, title: "Offer Developer Mode on local pages",
                     words: "developer mode localhost 127.0.0.1 test server port ask offer"),
        SettingsItem(id: "dev-side", page: .developers, title: "Developer Tools open",
                     words: "devtools inspector console dock bottom right left side"),
        SettingsItem(id: "dev-measure", page: .developers, title: "Measure in",
                     words: "rulers measure pixels rems units"),
        SettingsItem(id: "dev-json", page: .developers, title: "Show JSON as",
                     words: "json tree pretty print formatter viewer text as sent api response"),
        SettingsItem(id: "dev-servers", page: .developers, title: "Servers",
                     words: "developer mode localhost servers ports forget", shown: { _ in !DevSites.servers.isEmpty }),
        SettingsItem(id: "dev-command", page: .developers, title: "The arc command",
                     words: "arc cli command line terminal shell path install zshrc"),
        SettingsItem(id: "dev-claude", page: .developers, title: "Claude Code",
                     words: "skill mcp tools install add update remove claude code"),
        SettingsItem(id: "dev-codex", page: .developers, title: "Codex",
                     words: "skill mcp tools install add update remove codex openai"),
        SettingsItem(id: "dev-mcp", page: .developers, title: "Other MCP clients",
                     words: "mcp config json cursor zed windsurf vscode copy"),
        SettingsItem(id: "agents-skills", page: .ai, title: "Skills",
                     words: "skills sites actions command j"),

        // AI › Models

        // Agents › Skills
        SettingsItem(id: "skills-new", page: .agentSkills, title: "New Skill",
                     words: "skill skills new create make add write site"),
        SettingsItem(id: "skills-yours", page: .agentSkills, title: "Your skills",
                     words: "skills skill mine own edit change folder",
                     within: "skills-new", shown: { _ in !SkillShelf.shared.yours.isEmpty }),
        SettingsItem(id: "skills-built-in", page: .agentSkills, title: "Built-in skills",
                     words: "skills skill built in duplicate copy edit github gmail notion slack linear youtube"),

        // Appearance
        SettingsItem(id: "theme", page: .appearance, title: "Theme",
                     words: "appearance look light dark system mode night follow"),
        SettingsItem(id: "address-bar", page: .appearance, title: "Address bar",
                     words: "url bar toolbar top bar location site domain link copy back forward reload show hide hidden chrome safari"),
        SettingsItem(id: "field-size", page: .appearance, title: "Field",
                     words: "compact small little omnibox command bar address field search box size cmd-l cmd-t spotlight dropdown"),
        // A choice in Address bar's menu and two in the Fonts sheet: found,
        // they bring the row they live in into view.
        SettingsItem(id: "full-url", page: .appearance, title: "Full URL",
                     words: "show full url complete address path protocol toolbar location",
                     within: "address-bar", shown: { _ in false }),
        SettingsItem(id: "page-zoom", page: .websites, title: "Page size",
                     words: "default page zoom scale size larger smaller websites accessibility magnify aa"),
        SettingsItem(id: "page-font-size", page: .websites, title: "Font size",
                     words: "text size type typography webpage",
                     within: "page-fonts", shown: { _ in false }),
        SettingsItem(id: "page-fonts", page: .websites, title: "Fonts",
                     words: "customize standard serif sans fixed width monospace typeface typography restore defaults"),
        SettingsItem(id: "dark-pages", page: .websites, title: "Dark pages",
                     words: "dark night theme reader invert black dark reader mode websites brightness contrast warmth kept light"),
        SettingsItem(id: "reading-mode", page: .websites, title: "Reading mode",
                     words: "reading reader article themes"),
        SettingsItem(id: "site-notifications", page: .websites, title: "Notifications",
                     words: "site website notifications permission permissions allow deny block push remove reset"),
        SettingsItem(id: "reader-theme", page: .reading, title: "Reading mode theme",
                     words: "reading appearance reader themes original quiet paper bold calm focus colors sepia article"),
        SettingsItem(id: "reader-light", page: .reading, title: "Reading mode appearance",
                     words: "reading reader light dark match mac night"),
        SettingsItem(id: "reader-size", page: .reading, title: "Reading text size",
                     words: "reading mode reader text size font size larger smaller points aa"),
        SettingsItem(id: "reader-wide", page: .reading, title: "Wide page",
                     words: "reading mode reader wide page column width"),
        SettingsItem(id: "reader-font", page: .reading, title: "Reading font",
                     words: "reading mode reader font face typeface new york charter iowan palatino athelas georgia sf pro"),
        SettingsItem(id: "reader-customize", page: .reading, title: "Customize reading theme",
                     words: "reading mode reader customize bold text line spacing character word margins justify reset"),
        SettingsItem(id: "reader-colors", page: .reading, title: "Custom colors",
                     words: "reading mode reader custom colors background text theme"),
        SettingsItem(id: "page-minimum-font", page: .websites, title: "Minimum font size",
                     words: "small text accessibility readable websites",
                     within: "page-fonts", shown: { _ in false }),
        SettingsItem(id: "bookmarks-bar", page: .appearance, title: "Bookmarks bar",
                     words: "bookmarks bar favorites toolbar row top show hide new tab always never"),
        SettingsItem(id: "bookmarks-style", page: .appearance, title: "Bookmarks show",
                     words: "bookmarks bar icons only names folders favicons compact titles labels style",
                     shown: { $0.bookmarkBar == .always }),

        // Tabs
        SettingsItem(id: "tidy", page: .tabs, title: "Close tabs you haven't opened in",
                     words: "archive auto close tidy clean up old stale arc"),
        SettingsItem(id: "agents-cleanup", page: .tabs, title: "Close agent tabs",
                     words: "agent ai clean up automatic cleanup temporary task tabs fifteen 15 minutes hour never unread keep"),
        SettingsItem(id: "switcher-reach", page: .tabs, title: "Recent tabs come from",
                     words: "ctrl tab control tab recent tabs switcher every all spaces this space workspace arc dia cycle",
                     shown: { $0.usesSpaces }),
        SettingsItem(id: "awake-sites", page: .tabs, title: "Always keep these sites awake",
                     words: "keep active never sleep suspend hibernate exceptions whatsapp slack discord gmail spotify memory saver reload discard ram"),
        // Chrome's Settings › Performance › Energy Saver (EnergySaver).
        SettingsItem(id: "energy-saver", page: .tabs, title: "Energy Saver",
                     words: "battery saver power saving low power mode energy battery life unplugged 20% frame rate fps smooth scrolling video performance chrome"),
        SettingsItem(id: "page-kept", page: .search, title: "On a Page",
                     words: "this page over a page field keep kept remove copy URL markdown link duplicate tab always actions float video translate reading mode mute actual size PDF fill sign tracking extensions buttons commands userscripts developer errors inspect element reload cache localhost developer mode hidden show add row priority order reorder"),
        SettingsItem(id: "field-fallbacks", page: .search, title: "While You Type",
                     words: "fallback commands below results raycast matches open tabs history bookmarks settings return"),
        SettingsItem(id: "field-sections", page: .search, title: "Before You Type",
                     words: "field new tab empty cmd t sections blocks hide customize order reorder now favorites recent tabs frequent quick actions reading mode"),
        SettingsItem(id: "suggestions", page: .search, title: "Suggestions",
                     words: "suggestions hints new tab empty field copied link meeting calendar habit usually now raycast"),
        SettingsItem(id: "pin-recent-hover", page: .tabs, title: "Show recent pages on pin hover",
                     words: "Recent here favorite hover pin previews favorite previews recent pages enable disable"),
        SettingsItem(id: "boosts", page: .boosts, title: "Boosts",
                     words: "boosts userscripts user.js tampermonkey greasemonkey styles site changes customize site store claude agent"),
        SettingsItem(id: "boost-list", page: .boosts, title: "Turn boosts on or off",
                     words: "boosts userscripts list select delete turn on off enable disable order reorder drag history restore compare"),
        SettingsItem(id: "boosts-sign-ins", page: .boosts, title: "Boosts for each sign-in",
                     words: "boosts sign ins spaces separate profiles userscripts", within: "boosts",
                     shown: { _ in BrowserWindows.shared.activeBrowser.map { SignIns.split($0) } ?? false }),
        SettingsItem(id: "link-folders", page: .tabs, title: "⌘-clicking links makes folders",
                     words: "auto groups tab groups dia command click cmd middle click links folder group together opened from page"),
        SettingsItem(id: "folder-emoji", page: .tabs, title: "Add emoji to new folders",
                     words: "emoji icon folder tab groups dia mark sites ai name"),
        SettingsItem(id: "opt-shift-folders", page: .tabs, title: "⌥⇧-clicking a tab makes a folder",
                     words: "option shift alt click tab group dia folder together opens tab in group"),
        SettingsItem(id: "today-every-window", page: .tabs, title: "Today's tabs in every window",
                     words: "windows same tabs shared every window new window arc dia unpinned today consistent sync across windows"),
        SettingsItem(id: "meeting-folders", page: .tabs, title: "Group tabs for meetings",
                     words: "meeting call join calendar folder group tabs dia automatically time left zoom meet"),
        SettingsItem(id: "float-leave", page: .tabs, title: "Picture in Picture automatically",
                     words: "floating video call meet zoom teams pip picture in picture youtube netflix switch tabs leave another app background arc disable off"),
        SettingsItem(id: "float-snap", page: .tabs, title: "Snap Picture in Picture to edges",
                     words: "pip picture in picture video float window snap snapping edges corners free position placement magnet magnetic прилипание края углы пип"),
        SettingsItem(id: "player", page: .tabs, title: "Show media player",
                     words: "media player now playing music audio playback controls sidebar spaces hide hidden show off"),
        SettingsItem(id: "meetings", page: .tabs, title: "Your next meeting on a pinned calendar",
                     words: "meeting calendar google meet zoom teams join countdown event arc live calendar control command j"),

        // Extensions
        SettingsItem(id: "add-extension", page: .extensions, title: "Add an extension",
                     words: "install chrome web store link id paste url crx import bring from another browser chrome arc dia brave edge unpacked folder manifest developer local"),
        SettingsItem(id: "extensions-private", page: .extensions, title: "Allow in private tabs",
                     words: "extensions incognito private tabs shy allow run"),

        // Passwords
        SettingsItem(id: "connect-password-manager", page: .passwords, title: "Connect Password Manager",
                     words: "password manager connect 1password apple passwords icloud extension unlock master password agents sign in"),
        SettingsItem(id: "codes-mail", page: .autofill, title: "One-time codes from your mail",
                     words: "one time code otp verification 2fa email mail gmail sign in"),
        SettingsItem(id: "codes-texts", page: .autofill, title: "One-time codes from Messages",
                     words: "one time code otp verification 2fa sms text messages imessage sign in"),
        SettingsItem(id: "never", page: .passwords, title: "Sites you turned down",
                     words: "never save refused blocked forget exceptions",
                     shown: { _ in !Vault.never.isEmpty }),
        SettingsItem(id: "bring-cards", page: .autofill, title: "Bring cards and addresses in",
                     words: "import cards credit card addresses from another browser chrome arc dia brave edge safari contacts"),

        // Downloads, in General
        SettingsItem(id: "save-to", page: .general, title: "Save downloads to",
                     words: "downloads folder location where directory change"),
        SettingsItem(id: "ask-where", page: .general, title: "Ask where to save each file",
                     words: "downloads prompt choose location every file"),
        SettingsItem(id: "upload-finder", page: .general, title: "Choose files to upload in Finder",
                     words: "upload attach file picker open panel finder recent system dialog"),

        // Sync, while it is on

        // Privacy
        SettingsItem(id: "crashes", page: .privacy, title: "Automatically send crash reports",
                     words: "crash crashes quit unexpectedly diagnostics report sent to arc telemetry"),
        SettingsItem(id: "activity", page: .privacy, title: "Count me in anonymous usage stats",
                     words: "daily activity usage statistics analytics telemetry anonymous count active days sent to arc"),
        SettingsItem(id: "cache", page: .privacy, title: "Clear cache",
                     words: "cache data storage clear"),
        SettingsItem(id: "cookies", page: .privacy, title: "Cookies and sign-ins",
                     words: "cookies sign out log out website data clear"),
        SettingsItem(id: "shield", page: .privacy, title: "Block ads and trackers",
                     words: "ad blocker adblock ublock content blocking tracking shield"),
        SettingsItem(id: "safe-browsing", page: .privacy, title: "Warn before phishing sites",
                     words: "phishing safe browsing malware deceptive fake scam list warn"),

        // Privacy › History
        SettingsItem(id: "your-history-open", page: .history, title: "Your history",
                     words: "history visited pages see show open browse"),
        SettingsItem(id: "diary-text", page: .history, title: "Remember what pages say",
                     words: "history search text content index semantic remember"),
        SettingsItem(id: "history", page: .history, title: "Clear history",
                     words: "history visited addresses forget erase clear"),
        SettingsItem(id: "capture", page: .privacy, title: "Camera and microphone",
                     words: "permissions mic webcam video forget allowed refused"),

        // About
        SettingsItem(id: "updates", page: .general, title: "Check for updates",
                     words: "update version new release download restart relaunch"),
    ]
}

/// One line of the sidebar while it is searched: a page, or a row on one.
enum SettingsResult: Hashable {
    case page(SettingsPage)
    case item(SettingsItem)

    var page: SettingsPage {
        switch self {
        case .page(let page): return page
        case .item(let item): return item.page
        }
    }

    /// The pages that answered, best first, each followed by its rows that
    /// did, and which of all of them answered best, for Return to take.
    @MainActor
    static func search(_ query: String, bundle: Bundle = .main) -> (rows: [SettingsResult], best: SettingsResult?) {
        let query = query.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return (SettingsPage.sidebar.map(SettingsResult.page), nil) }

        var groups: [(page: SettingsPage, score: Double, own: Double?, items: [(SettingsItem, Double)])] = []
        let all = SettingsItem.all
        for page in SettingsPage.allCases where page.available {
            let own = page.found(query, bundle: bundle)
            let items = all
                .filter { $0.page == page }
                .compactMap { item in item.score(query, bundle: bundle).map { (item, $0) } }
                .sorted { $0.1 > $1.1 }
            guard own != nil || !items.isEmpty else { continue }
            let score = max(own ?? 0, items.first?.1 ?? 0)
            groups.append((page, score, own, items))
        }
        // Stable for a tie, so the sidebar keeps its own order.
        groups = groups.enumerated()
            .sorted { $0.element.score != $1.element.score ? $0.element.score > $1.element.score : $0.offset < $1.offset }
            .map(\.element)

        var rows: [SettingsResult] = []
        var best: (SettingsResult, Double)?
        for group in groups {
            rows.append(.page(group.page))
            if let own = group.own, best == nil || own > best!.1 { best = (.page(group.page), own) }
            for (item, score) in group.items {
                rows.append(.item(item))
                // A row has to beat its page outright: "tabs" is the page.
                if best == nil || score > best!.1 { best = (.item(item), score) }
            }
        }
        return (rows, best?.0)
    }
}

/// How well some typed words name a thing, the way a launcher reads them:
/// each word has to begin a word of the title, or of the other words it
/// answers to, or at least run through the title in order, "apper" is
/// still Appearance. Nil when any word finds nothing.
enum SettingsMatch {
    static func score(_ query: String, title: String, words: String) -> Double? {
        Prepared(title: title, words: words).score(query)
    }

    /// A title and its words folded and split once, for a thing scored
    /// at every key (SettingsPage in the field).
    struct Prepared {
        let name: String
        let named: [String]
        let other: [String]
        let listed: [Substring]

        init(title: String, words: String) {
            name = SettingsMatch.fold(title)
            named = Wording.split(name).map(String.init)
            other = Wording.split(SettingsMatch.fold(words)).map(String.init)
            listed = words.lowercased().split(separator: " ")
        }

        func score(_ query: String) -> Double? {
            let query = SettingsMatch.fold(query)
            let tokens = query.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !tokens.isEmpty else { return nil }

            // Keys, "⌥⌘Y" or "cmd y", are matched whole against the keys a row
            // lists, since the letters alone would find every Y there is.
            if let keys = Hotkey.typed(query) {
                // A key named is that keystroke and no other; modifiers alone,
                // "⌥⌘", are every keystroke that holds them.
                let keys = keys.lowercased()
                if Hotkey.isWhole(keys) { return listed.contains { $0 == keys } ? 5 : nil }
                return listed.contains { $0.contains(keys) } ? 3 : nil
            }
            var total = 0.0
            for token in tokens {
                if named.contains(where: { $0.hasPrefix(token) }) {
                    total += 3
                } else if token.count < 2 {
                    // One letter is only ever the start of a word in the name.
                    return nil
                } else if other.contains(where: { $0.hasPrefix(token) }) {
                    total += 2
                } else if token.count >= 3, name.contains(token) {
                    total += 1.5
                } else if token.count >= 3, SettingsMatch.runs(token, through: named) {
                    total += 1
                } else {
                    return nil
                }
            }
            var score = total / Double(tokens.count)
            // The title said from its start, "dark th" before "the dark one".
            if name.hasPrefix(query) { score += 2 }
            return score
        }
    }

    /// Lowercased, without accents, for "color" and "Color" and "cölor".
    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }

    /// The letters in order through one word of the title, from its first
    /// letter: "apper" in Appearance, "dwnld" in Downloads. Not across
    /// words, where almost anything would run through a long title.
    fileprivate static func runs(_ token: String, through words: [String]) -> Bool {
        words.contains { word in
            guard word.first == token.first else { return false }
            var rest = Substring(token)
            for ch in word where ch == rest.first {
                rest = rest.dropFirst()
                if rest.isEmpty { return true }
            }
            return false
        }
    }
}
