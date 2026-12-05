import Foundation

@MainActor
extension Browser {
    /// A local agent's tab signed in as a space's own sign-ins has that
    /// space for its home: it, and the task's folder it is in, show only
    /// there, never in a space signed in as someone else (feedback #448).
    /// One with the shared sign-ins still follows you.
    func placeAssistantTab(_ tab: Tab) {
        guard tab.bench else { return }
        let home: Space?
        if tab.agent != nil, tab.agent != Agents.script {
            home = Spaces.ownSpace(of: tab.store).flatMap { id in spaces.first { Spaces.signIn(of: $0.id) == id && $0.ownSignIns } }
        } else {
            home = nil
        }
        guard let home else {
            tab.assistantSpace = nil
            return
        }
        tab.assistantSpace = home.id
        guard home.id != spaceID, let index = tabs.firstIndex(where: { $0 === tab }) else { return }
        var row = parked[home.id] ?? loadRow(home.id)
        var remaining = tabs
        remaining.remove(at: index)
        lay(remaining)
        row.tabs.append(tab)
        parked[home.id] = row
    }
}
