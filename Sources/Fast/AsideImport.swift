import Foundation
import CryptoKit
import SQLite3
import SwiftUI

/// Aside's Markdown knowledge and completed conversations are portable.
/// Account credentials, model settings and automation permissions are not
/// imported. Conversations are archived, with no resumable external id.
enum AsideImport {
    static let bundle = "at.studio.AsideBrowser"
    static var users: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".aside/u") }

    struct Note {
        let path: String
        let text: String
    }

    struct Found {
        var notes: [Note] = []
        var chats: [Chat] = []
        var skipped = 0
        var errors: [String] = []
    }

    static func fingerprint(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
    }

    static func read(in root: URL = users) -> Found {
        let fm = FileManager.default
        let accounts = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey])) ?? [])
            .filter { safe($0, directory: true) }.sorted { $0.path < $1.path }
        var found = Found()
        for account in accounts {
            let owner = fingerprint(account.lastPathComponent)
            let db = account.appendingPathComponent("state.db")
            if safe(db, directory: false) {
                do { found.chats += try conversations(in: db, owner: owner) }
                catch { found.skipped += 1; found.errors.append(error.localizedDescription) }
            }
        }
        return found
    }

    private static func safe(_ file: URL, directory: Bool) -> Bool {
        guard let values = try? file.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey]),
              values.isSymbolicLink != true else { return false }
        return directory ? values.isDirectory == true : values.isRegularFile == true
    }

    /// Memory is gone from the fork: no note is kept.
    static func take(_ notes: [Note]) -> (added: Int, skipped: Int) { (0, notes.count) }

    /// The snapshot can retain WAL mode. Its private handle must be able
    /// to create the temporary journal; the source itself stays read-only.
    static func conversations(in file: URL, owner: String) throws -> [Chat] {
        let copy = try Chromium.copyWithLog(file)
        defer { Chromium.removeWithLog(copy) }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(copy.path, &handle, SQLITE_OPEN_READWRITE, nil) == SQLITE_OK, let db = handle else {
            let error = Chromium.sqliteFailure(handle, at: "Aside snapshot open")
            if let handle { sqlite3_close(handle) }
            throw error
        }
        defer { sqlite3_close(db) }
        let sql = """
        SELECT s.id, s.title, s.created_at, s.updated_at, t.id,
               t.user_message, t.final_assistant_message, t.started_at, t.finished_at
        FROM sessions s JOIN session_turns t ON t.session_id = s.id
        WHERE COALESCE(s.incognito, 0) = 0 AND COALESCE(s.ephemeral, 0) = 0
        ORDER BY s.created_at, s.id, t.id
        """
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw Chromium.sqliteFailure(db, at: "Aside conversations query")
        }
        defer { sqlite3_finalize(statement) }
        func text(_ column: Int32) -> String { sqlite3_column_text(statement, column).map { String(cString: $0) } ?? "" }
        func date(_ column: Int32) -> Date { Date(timeIntervalSince1970: sqlite3_column_double(statement, column)) }
        var chats: [String: Chat] = [:], order: [String] = []
        while sqlite3_step(statement) == SQLITE_ROW {
            let original = text(0), id = "aside-\(owner)-\(fingerprint(original))"
            let asked = message(text(5)), answer = message(text(6))
            guard !asked.isEmpty || !answer.isEmpty else { continue }
            if chats[id] == nil {
                order.append(id)
                chats[id] = Chat(id: id, title: text(1).isEmpty ? Chat.title(from: asked) : text(1), began: .other,
                                 cli: "aside", items: [], archived: true, state: "done", answer: "", started: date(2), updated: date(3))
            }
            let turn = text(4)
            if !asked.isEmpty { chats[id]?.items.append(ChatItem(id: id + "-\(turn)-asked", kind: .asked, text: asked, state: .done, began: date(7))) }
            if !answer.isEmpty {
                chats[id]?.items.append(ChatItem(id: id + "-\(turn)-answer", kind: .message, text: answer, state: .done, ended: date(8)))
                chats[id]?.answer = answer
            }
        }
        return order.compactMap { chats[$0] }
    }

    /// Aside persists arrays of role/content messages. Only human and
    /// assistant text is carried into the transcript, never tool state.
    static func message(_ raw: String) -> String {
        guard let data = raw.data(using: .utf8), let value = try? JSONSerialization.jsonObject(with: data) else { return raw }
        func words(_ value: Any) -> String {
            if let text = value as? String { return text }
            if let array = value as? [Any] { return array.map(words).filter { !$0.isEmpty }.joined(separator: "\n\n") }
            guard let object = value as? [String: Any] else { return "" }
            if let role = object["role"] as? String, role != "user" && role != "assistant" { return "" }
            if let content = object["content"] { return words(content) }
            return object["type"] as? String == "text" ? object["text"] as? String ?? "" : ""
        }
        return words(value)
    }

    @MainActor static func keep(_ chats: [Chat]) -> Int {
        var added = 0
        for chat in chats where Chats.shared.chat(chat.id) == nil {
            // A shelf that is still loading must not overwrite a chat the
            // user has already imported and edited on disk.
            guard !FileManager.default.fileExists(atPath: Chats.folder.appendingPathComponent(chat.id + ".json").path) else { continue }
            Chats.shared.keep(chat)
            added += 1
        }
        return added
    }
}

/// The same transfer is available after onboarding, in Bring In and Memory.
struct AsideBringer: View {
    @State private var found: AsideImport.Found?
    @State private var busy = false
    @State private var said: String?

    var body: some View {
        Group {
            if let found, !found.notes.isEmpty || !found.chats.isEmpty {
                SettingsRow("Aside memory and chats", detail: said ?? "\(found.notes.count) memory notes and \(found.chats.count) chats to archive.") {
                    if busy { ProgressView().controlSize(.small) }
                    else { Button("Bring In", action: bring).settingsButton() }
                }
                .settingsAnchor("bring-aside")
            }
        }
        .task {
            guard found == nil else { return }
            let result = await Task.detached(priority: .utility) { AsideImport.read() }.value
            found = result
        }
    }

    private func bring() {
        guard !busy else { return }
        busy = true
        DispatchQueue.global(qos: .userInitiated).async {
            let found = AsideImport.read()
            let notes = AsideImport.take(found.notes)
            DispatchQueue.main.async {
                let chats = AsideImport.keep(found.chats)
                var text = "\(notes.added) new memory notes, \(chats) archived chats"
                let skipped = notes.skipped + found.skipped
                if skipped > 0 { text += "; \(skipped) items couldn't be imported" }
                said = text
                busy = false
            }
        }
    }
}
