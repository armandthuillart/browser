import Foundation

/// Capability replies contain live permissions, not a time-to-live guess.
/// Compare their small value inputs on every read; a changed grant, session,
/// preference or background metadata result cannot reuse an old answer.
@MainActor
final class AgentCapabilityCache {
    struct State: Equatable {
        var folder: Bool
        var boost: Bool
        var messages: Bool
        var mail: Bool
        var mailbox: Bool
        var mailAgents: Bool
        var recall: Bool
        var asking: String
        var knowing: Bool

        @MainActor var answer: [String: Any] {
            ["folder": folder, "boost": boost, "messages": messages, "mail": mail,
             "mailbox": mailbox, "mailAgents": mailAgents, "recall": recall,
             "asking": asking, "knowing": knowing,
             "assistant": NSNull()]
        }
    }

    private var entries: [String: (State, [String: Any])] = [:]
    private(set) var builds = 0

    func answer(session: String?, state: State) -> [String: Any] {
        let key = session ?? ""
        if let (before, answer) = entries[key], before == state { return answer }
        // Unknown caller IDs must not grow this cache for the life of Arc.
        if entries.count >= 512 { entries.removeAll(keepingCapacity: true) }
        let answer = state.answer
        entries[key] = (state, answer)
        builds += 1
        return answer
    }
}

/// This is display metadata, never the authority for accepting an approval.
/// Journal.record waits on the journal's serial queue: a Sync reconcile can
/// hold it for seconds. Capability polling must never join that queue on main.
@MainActor
final class AssistantAnswererNames {
    private(set) var names: [String] = []
    private var generation = 0

    func refresh(read: @escaping @Sendable () -> [String]) {
        generation &+= 1
        let asked = generation
        names = []
        Task { [weak self] in
            let names = await Task.detached(priority: .utility, operation: read).value
            guard let self, self.generation == asked else { return }
            self.names = names
        }
    }
}

/// Session fields are reference values also used by provider readers. Their
/// change hook only bumps a locked token; the cached list is read on main.
final class AgentCapabilityRevision: @unchecked Sendable {
    private let lock = NSLock()
    private var revision = 0
    var value: Int { lock.lock(); defer { lock.unlock() }; return revision }
    func invalidate() { lock.lock(); revision &+= 1; lock.unlock() }
}
