import AppKit
import WebKit

// Bench.agentCommand's verbs (AgentBench). Rows put on the new tab, and
// task folders.

extension Bench {
    static let routinesVerbs: [String: AgentHandler] = [
        "agent-suggest": { $0.handleAgentSuggest($1) },
        "agent-row-check": { $0.handleAgentRowCheck($1) },
        "agent-row-watch": { $0.handleAgentRowWatch($1) },
        "agent-folder": { $0.handleAgentFolder($1) },
    ]

    func handleAgentSuggest(_ c: AgentCall) {
        let request = c.request
        let answer = c.answer
        let session = c.session
        let items = request["items"] as? [[String: Any]] ?? []
        let resolved = request["resolved"] as? [String] ?? []
        // Where the person has been, read off the main thread: a row may
        // lead only there.
        DispatchQueue.global(qos: .userInitiated).async {
            let known = AgentHistory.knownHosts()
            DispatchQueue.main.async {
                let glance = c.agents.session(session)?.name == "Glancing"
                if let trouble = Hints.shared.keep(items, resolved: resolved, known: known, by: nil, look: !glance) { answer(["error": trouble]); return }
                answer(["ok": true, "kept": min(items.count, 4)])
            }
        }
    }

    func handleAgentRowCheck(_ c: AgentCall) {
        let request = c.request
        let browser = c.browser
        let answer = c.answer
        let agents = c.agents
        let session = c.session
        // Observe the same benchOpen + ownership assignment as `open`,
        // before its asynchronous list watcher can repair placement.
        // Interleaved user tabs also exercise gather's synchronous pass.
        guard Store.testing else { answer(["error": "agent-row-check only works on a --test run"]); return }
        guard let owner = agents.session(session),
              let url = (request["url"] as? String).flatMap(Address.url(from:)) else {
            answer(["error": "agent-row-check needs a session and URL"]); return
        }
        let tab = browser.benchOpen(url)
        tab.agent = owner.id
        let root = agents.root(of: owner.id)
        let members = browser.tabs.filter { $0.agent != nil && agents.root(of: $0.agent) == root }
        answer(["id": Bench.short(tab), "members": members.map(Bench.short),
                "loose": members.filter { Folders.shared.place(of: $0) == nil }.map(Bench.short)])
    }

    func handleAgentRowWatch(_ c: AgentCall) {
        let request = c.request
        let browser = c.browser
        let answer = c.answer
        // Every turn, just before it is drawn: an agent's tab that belongs
        // in its task's folder but has no place there, a loose row for
        // that frame. "start", then "stop" for what was seen. --test only.
        guard Store.testing else { answer(["error": "agent-row-watch only works on a --test run"]); return }
        if request["action"] as? String == "stop" {
            RowWatch.stop()
            answer(["turns": RowWatch.turns, "loose": RowWatch.loose])
        } else {
            RowWatch.start(browser)
            answer(["ok": true])
        }
    }

    func handleAgentFolder(_ c: AgentCall) {
        let request = c.request
        let browser = c.browser
        let answer = c.answer
        // A task's folder opened or shut, or one of its tabs kept,
        // without a hand, a --test run only; "tap": clicked, as its row
        // or pill is (a sealed one's shows its chat).
        guard Store.testing else { answer(["error": "agent-folder only works on a --test run"]); return }
        let folders = Folders.shared
        if let tab = find(request, in: browser), request["keep"] as? Bool == true {
            folders.keep(tab)
            answer(["ok": true])
            return
        }
        guard let folder = folders.folders.first(where: { $0.id == (request["folder"] as? String ?? $0.id) }) else { answer(["error": "no folder"]); return }
        // "read": only whether it is open, nothing touched.
        if request["read"] as? Bool == true {
            answer(["folder": folder.id, "open": folders.isOpen(folder.id), "tabs": folder.members.count])
            return
        }
        if request["tap"] as? Bool == true { Folders.tapped(folder, in: browser) } else { folders.toggle(folder.id) }
        // Read once the turn has landed: the folder opens on its clock,
        // and asked at once it still said it was shut.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            answer(["folder": folder.id, "open": folders.isOpen(folder.id), "tabs": folder.members.count, "sealed": folder.sealed,
                    "title": Folders.title(folder.id), "chat": browser.chatOpen ? browser.chatShown ?? "" : ""])
        }
    }
}
