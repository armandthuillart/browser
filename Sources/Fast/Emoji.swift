import AppKit
import Combine
import SwiftUI

/// Every emoji this Mac draws, found by its name and CLDR's English words
/// for it, and by what it means (EmojiMeaning.swift). Made once, the first
/// time the field asks.
enum Emoji {
    struct One: Hashable {
        let glyph: String
        let name: String
        /// Every word it is found by, lower case.
        let words: [String]
        /// The part of the grid it is listed in.
        var section = ""
    }

    /// The Unicode blocks the grid lists, in order, each under its heading.
    static let blocks: [(String, ClosedRange<UInt32>)] = [
        ("Smileys & Emotion", 0x1F600...0x1F64F),
        ("People & Fantasy", 0x1F90C...0x1F9FF),
        ("Nature, Food & Things", 0x1F300...0x1F5FF),
        ("Travel & Places", 0x1F680...0x1F6FF),
        ("Objects", 0x1FA70...0x1FAFF),
        ("Symbols", 0x2600...0x27BF),
    ]

    static let all: [One] = {
        var out: [One] = []
        var seen: Set<String> = []
        func one(_ glyph: String, name: String) -> One {
            let bare = bare(glyph)
            let english = [name] + (cldr[bare] ?? [])
            let words = english.flatMap { $0.lowercased().split(separator: " ").map(String.init) }
            // Its part: the block its first scalar is in, the people's for
            // one joined of several with none of its own.
            let first = glyph.unicodeScalars.first?.value ?? 0
            let section = blocks.first { $0.1.contains(first) }?.0 ?? "People & Fantasy"
            return One(glyph: glyph, name: cldr[bare]?.first ?? name, words: Array(NSOrderedSet(array: words)) as! [String], section: section)
        }
        for (_, range) in blocks {
            for code in range {
                guard let scalar = Unicode.Scalar(code), scalar.properties.isEmoji,
                      let name = scalar.properties.name?.lowercased() else { continue }
                // Regional letters are halves of flags, not emoji to pick.
                if (0x1F1E6...0x1F1FF).contains(code) { continue }
                let glyph = scalar.properties.isEmojiPresentation ? String(scalar) : String(scalar) + "\u{FE0F}"
                guard !seen.contains(glyph) else { continue }
                seen.insert(glyph)
                out.append(one(glyph, name: name))
            }
        }
        // The joined ones CLDR names, 🧑‍💻 ❤️‍🔥, where this Mac knows each part.
        for (glyph, words) in cldrInOrder where glyph.unicodeScalars.contains("\u{200D}") {
            guard glyph.unicodeScalars.allSatisfy({ $0.properties.isEmoji || $0 == "\u{200D}" }) else { continue }
            var shown = ""
            for scalar in glyph.unicodeScalars {
                shown.unicodeScalars.append(scalar)
                if scalar != "\u{200D}", !scalar.properties.isEmojiPresentation, !scalar.properties.isEmojiModifier {
                    shown.unicodeScalars.append("\u{FE0F}")
                }
            }
            guard !seen.contains(shown) else { continue }
            seen.insert(shown)
            out.append(one(shown, name: words.first ?? glyph))
        }
        return out
    }()

    /// The emoji the words find, by name or by meaning, best first; with
    /// none typed, the recent ones, then all.
    @MainActor
    static func find(_ words: String) -> [One] {
        let needles = words.lowercased().split(separator: " ").map(String.init)
        // Pinned, yours, then the ones most people reach for: what a
        // search puts first among what it finds.
        let pinned = self.pinned
        let recent = pinned + (self.recent + popular.filter { !self.recent.contains($0) }).filter { !pinned.contains($0) }
        let key = needles.joined(separator: " ") + "\t" + recent.joined()
        if let found, found.key == key { return found.list }
        let list: [One]
        if needles.isEmpty {
            let first = recent.compactMap { glyph in all.first { $0.glyph == glyph } }
            list = first + all.filter { !recent.contains($0.glyph) }
        } else {
            list = search(words, first: recent)
        }
        found = (key, list)
        return list
    }

    /// What the words find, by name or by meaning, best first, the ones in
    /// `first` a little ahead of their like: the field's Emoji place and a
    /// space's icon picker look the same way. No words find nothing.
    @MainActor
    static func search(_ words: String, first: [String] = []) -> [One] {
        let needles = words.lowercased().split(separator: " ").map(String.init)
        return needles.isEmpty ? [] : rank(needles, recent: first)
    }

    /// The emoji typed among the words, ":) 🚀 x" its 🚀: what a picker
    /// takes as picked rather than looked for. Digits and # are emoji only
    /// with the keycap after them, so plain ones are not.
    static func typed(in words: String) -> String? {
        words.first { char in
            guard let scalar = char.unicodeScalars.first, scalar.properties.isEmoji else { return false }
            return scalar.properties.isEmojiPresentation || char.unicodeScalars.count > 1
        }.map { one(for: String($0))?.glyph ?? String($0) }
    }

    /// The last words' emoji: the grid, its foot and ⌘K each ask.
    @MainActor static var found: (key: String, list: [One])?

    @MainActor static var recent: [String] {
        Store.settings.stringArray(forKey: "emoji.recent") ?? []
    }

    /// Kept at the head of the grid and of what words find, till unpinned.
    @MainActor static var pinned: [String] {
        Store.settings.stringArray(forKey: "emoji.pinned") ?? []
    }

    /// The ones most people reach for, filling Frequently Used until your
    /// own sixteen have.
    static let popular = ["👍", "❤️", "😂", "🔥", "🙏", "😊", "🎉", "✅", "👀", "😍", "🥲", "🤔", "👏", "💯", "🚀", "😅"]

    /// The grid, a part a heading: with no words, the pinned ones,
    /// Frequently Used (yours first, then the popular ones) and then every
    /// block; with words, what they find, the pinned and frequent first.
    @MainActor
    static func sections(_ words: String) -> [(title: String, list: [One])] {
        grid(words).sections
    }

    /// The grid as `sections` makes it and its emoji in one run. With no
    /// words it is every emoji there is, and the grid, its foot and the
    /// actions each ask for it many times a pass: made once for the pinned
    /// and recent ones it was made with.
    @MainActor
    static func grid(_ words: String) -> (sections: [(title: String, list: [One])], flat: [One]) {
        // Words are found again each time: what they find changes as the
        // meaning comes (`found`, which keeps their last answer).
        guard words.trimmingCharacters(in: .whitespaces).isEmpty else {
            let sections = made(words)
            return (sections, sections.first?.list ?? [])
        }
        let key = pinned.joined(separator: " ") + "\t" + recent.joined(separator: " ")
        if let shown, shown.key == key { return (shown.sections, shown.flat) }
        let sections = made(words)
        let flat = sections.flatMap(\.list)
        shown = (key, sections, flat)
        return (sections, flat)
    }

    /// The grid with no words, for the pinned and recent ones in its key.
    @MainActor static var shown: (key: String, sections: [(title: String, list: [One])], flat: [One])?

    /// Each part's emoji, in the order of `all`.
    static let bySection: [String: [One]] = Dictionary(grouping: all, by: \.section)

    /// Where each glyph first is in `all`.
    static let places: [String: Int] = {
        var out: [String: Int] = [:]
        for (index, one) in all.enumerated() where out[one.glyph] == nil { out[one.glyph] = index }
        return out
    }()

    @MainActor
    private static func made(_ words: String) -> [(title: String, list: [One])] {
        let pinned = self.pinned
        let frequent = (recent + popular.filter { !recent.contains($0) }).filter { !pinned.contains($0) }.prefix(16)
            .compactMap(one(for:))
        if words.trimmingCharacters(in: .whitespaces).isEmpty {
            let pins = pinned.compactMap(one(for:))
            var out: [(String, [One])] = pins.isEmpty ? [] : [("Pinned", pins)]
            out.append(("Frequently Used", frequent))
            for (section, _) in blocks {
                let list = bySection[section] ?? []
                if !list.isEmpty { out.append((section, list)) }
            }
            return out
        }
        let found = find(words)
        return found.isEmpty ? [] : [("Results", found)]
    }

    /// One by its glyph, with or without the variation selector.
    static func one(for glyph: String) -> One? {
        // The first of the three ways it can be written, as the search
        // through `all` finds it.
        var bare: String?
        if glyph.unicodeScalars.last == "\u{FE0F}" {
            bare = String(String.UnicodeScalarView(glyph.unicodeScalars.dropLast()))
        }
        let at = [places[glyph], places[glyph + "\u{FE0F}"], bare.flatMap { places[$0] }].compactMap { $0 }.min()
        return at.map { all[$0] }
    }

    @MainActor static func used(_ glyph: String) {
        var list = recent.filter { $0 != glyph }
        list.insert(glyph, at: 0)
        Store.settings.set(Array(list.prefix(16)), forKey: "emoji.recent")
    }

    /// Pinned at the end of the pinned ones, or unpinned.
    @MainActor static func pin(_ glyph: String) {
        let list = pinned
        Store.settings.set(list.contains(glyph) ? list.filter { $0 != glyph } : list + [glyph], forKey: "emoji.pinned")
    }

    /// Out of Frequently Used, as though it had never been picked.
    @MainActor static func forget(_ glyph: String) {
        Store.settings.set(recent.filter { $0 != glyph }, forKey: "emoji.recent")
    }

    /// Its code points as Unicode writes them: U+1F525, U+2764 U+FE0F.
    static func unicode(_ glyph: String) -> String {
        glyph.unicodeScalars.map { String(format: "U+%04X", $0.value) }.joined(separator: " ")
    }
}
