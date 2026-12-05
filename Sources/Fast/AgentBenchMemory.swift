import AppKit
import WebKit

// Bench.agentCommand's verbs (AgentBench). Memory, the profile for forms,
// form answers and what getting to know the person keeps.

extension Bench {
    static let memoryVerbs: [String: AgentHandler] = [
        "agent-profile": { $0.handleAgentProfile($1) },
        "agent-form-answers": { $0.handleAgentFormAnswers($1) },
    ]

    func handleAgentProfile(_ c: AgentCall) {
        let request = c.request
        let browser = c.browser
        let answer = c.answer
        let agents = c.agents
        let session = c.session
        // The profile forms are filled from (Profile): read, or written
        // key by key from the user's own pages.
        // What the person wrote themselves stays theirs.
        if let set = request["set"] as? [String: Any], !set.isEmpty {
            guard browser.prefs.agentsRemember else { answer(["error": "the user has asked agents not to remember"]); return }
            // Written by getting to know the person, arc's own quiet passes
            // (memory, the weekly look), the person's own agent in a
            // terminal, or a task the person asked about their profile:
            // not by any task a page could talk into it.
            let known = agents.session(session)
            let may = known.map { $0.knowing || $0.quiet || $0.cli == "external" || $0.prompt.lowercased().contains("profile") } ?? true
            guard may else {
                answer(["error": "the profile is written while getting to know the user, or when they ask for it: say in your answer what you would change"])
                return
            }
            let unknown = set.keys.filter { !Profile.keys.contains($0) }
            guard unknown.isEmpty else { answer(["error": "no such keys: \(unknown.sorted().joined(separator: ", ")); the keys are \(Profile.keys.joined(separator: ", "))"]); return }
            var profile = Profile.load()
            let given = set.compactMapValues { $0 as? String }
            let from = (request["source"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "agent"
            guard let known, known.state.live, ContextPrivacy.shared.current(known.memoryEpoch) else { answer(["error": "This task can no longer keep context."]); return }
            let result: (changed: [String], kept: [String])
            if known.knowing {
                guard let grant = known.contextGrant, let kept = ContextPrivacy.shared.profilePatch(given, source: from, grant: grant) else { answer(["error": "This context permission expired."]); return }
                result = kept
                profile = Profile.load()
            } else {
                result = ContextPrivacy.shared.transaction {
                    var latest = Profile.load()
                    let result = latest.merge(given, source: from)
                    if !result.changed.isEmpty { _ = Profile.save(latest) }
                    return result
                }
                profile = Profile.load()
            }
            agents.touch(session, "profile")
            answer(["profile": profile.said, "changed": result.changed, "kept": result.kept])
            return
        }
        answer(["profile": Profile.load().said])
    }

    func handleAgentFormAnswers(_ c: AgentCall) {
        let request = c.request
        let answer = c.answer
        let agents = c.agents
        let session = c.session
        // Answers forms kept on their own (FormAnswers): read by any
        // agent, as the profile is; looked over only by arc's own quiet
        // passes (the morning look) or the person's own agent.
        let drop = Set(request["drop"] as? [String] ?? []), keep = Set(request["keep"] as? [String] ?? [])
        if !drop.isEmpty || !keep.isEmpty {
            let known = agents.session(session)
            guard known.map({ $0.quiet || $0.cli == "external" }) ?? true else {
                answer(["error": "saved answers are looked over by arc's own morning look: say in your answer what you would drop"])
                return
            }
            let result = FormAnswers.review(drop: drop, keep: keep)
            agents.touch(session, "form_answers")
            answer(["dropped": result.dropped, "kept": result.kept, "left": FormAnswers.unchecked().count])
            return
        }
        answer(["answers": FormAnswers.unchecked().map { ["id": $0.id, "site": $0.site, "question": $0.question, "answer": $0.answer] }])
    }

}
