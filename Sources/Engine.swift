import Foundation

enum TypingMethod: String { case telex, vni }

enum Mod { case none, circ, breve, horn, stroke }

struct Letter {
    var ch: Character          // lowercase base letter (or a literal digit)
    var mod: Mod = .none
    var upper = false
}

private let vowels: Set<Character> = ["a", "e", "i", "o", "u", "y"]
// sắc, huyền, hỏi, ngã, nặng
private let toneMarks: [Character] = ["\u{301}", "\u{300}", "\u{309}", "\u{303}", "\u{323}"]
private let finals: Set<String> = ["", "c", "ch", "m", "n", "ng", "nh", "p", "t"]
private let telexTones: [Character: Int] = ["z": 0, "s": 1, "f": 2, "r": 3, "x": 4, "j": 5]
private let vniTones: [Character: Int] = ["0": 0, "1": 1, "2": 2, "3": 3, "4": 4, "5": 5]

/// Stateless: rebuilds the whole word from its raw keystrokes every time,
/// so there is no hidden state that can get out of sync with the screen.
struct Engine {
    var method: TypingMethod = .telex
    var modernTone = true   // true: hoà, khoẻ, thuý — false: hòa, khỏe, thúy

    func convert(_ keys: String) -> String {
        var w: [Letter] = []
        var tone = 0
        var raw: [Character] = []   // keys as typed, minus modifier keys that were undone
        for k in keys {
            let c = Character(k.lowercased())
            let before = (tone, w.map(\.mod))
            if !apply(c, &w, &tone) {
                // Pressed twice in a row to undo ("tesst", "aaa"): the first press must not survive in raw either.
                // Only when adjacent: in "worktree" the 2nd r cancels the tone but both r's are real letters.
                if before.0 != tone || before.1 != w.map(\.mod),
                   let p = raw.last, Character(p.lowercased()) == c {
                    raw.removeLast()
                }
                w.append(Letter(ch: c, upper: k.isUppercase))
            }
            raw.append(k)
        }
        // Not one Vietnamese syllable (e.g. "telex", "html") -> keep the raw keys.
        return vowelGroups(w) > 1 || !hasValidFinal(w) ? String(raw) : render(w, tone)
    }

    /// Returns true if key `c` was consumed as a transform, false if it should be appended literally.
    private func apply(_ c: Character, _ w: inout [Letter], _ tone: inout Int) -> Bool {
        let tones = method == .telex ? telexTones : vniTones
        if let t = tones[c] { return setTone(t, w, &tone) }
        switch (method, c) {
        case (.telex, "a"), (.telex, "e"), (.telex, "o"):
            // The last vowel, or one followed by a vowel that makes a real rhyme ("ddaya" -> "đây",
            // âu/êu/ôi); never across other vowels: "khoeo" stays "khoeo", "hoaia" is no "hoâi".
            guard let i = w.lastIndex(where: { $0.ch == c }) else { return false }
            let after = w[(i + 1)...].filter { vowels.contains($0.ch) }.map(\.ch)
            guard after.isEmpty || (after.count == 1 && ["a": "uy", "e": "u", "o": "i"][c]!.contains(after[0]))
            else { return false }
            return toggle(&w, .circ) { $0 == c }
        case (.vni, "6"):
            return toggle(&w, .circ) { "aeo".contains($0) }
        case (.telex, "w"):
            if hornUO(&w) { return true }
            // w modifies the last of a/o/u: "hoaw" -> "hoă", "thow" -> "thơ"
            if var i = w.lastIndex(where: { "aou".contains($0.ch) }) {
                // "ua" + w is "ưa" (suarw -> sửa); "uă" only exists after q (quăn)
                if w[i].ch == "a", i > 0, w[i - 1].ch == "u", w[i - 1].mod == .none, !(i > 1 && w[i - 2].ch == "q") { i -= 1 }
                let mod: Mod = w[i].ch == "a" ? .breve : .horn
                if w[i].mod == mod { w[i].mod = .none; return false }
                w[i].mod = mod
                return true
            }
            if w.contains(where: { vowels.contains($0.ch) }) { return false }
            w.append(Letter(ch: "u", mod: .horn))   // standalone w -> ư
            return true
        case (.vni, "7"):
            return hornUO(&w) || toggle(&w, .horn) { "ou".contains($0) }
        case (.vni, "8"):
            return toggle(&w, .breve) { $0 == "a" }
        case (.telex, "d"), (.vni, "9"):
            return toggle(&w, .stroke) { $0 == "d" }
        default:
            return false
        }
    }

    private func setTone(_ t: Int, _ w: [Letter], _ tone: inout Int) -> Bool {
        guard w.contains(where: { vowels.contains($0.ch) }) else { return false }
        if t == 0 { defer { tone = 0 }; return tone != 0 }
        if tone == t { tone = 0; return false }   // pressed twice -> undo + literal
        tone = t
        return true
    }

    /// Sets `mod` on the last matching letter; pressing again reverts it (returns false -> literal).
    private func toggle(_ w: inout [Letter], _ mod: Mod, _ match: (Character) -> Bool) -> Bool {
        guard let i = w.lastIndex(where: { match($0.ch) }) else { return false }
        if w[i].mod == mod { w[i].mod = .none; return false }
        w[i].mod = mod
        return true
    }

    /// "uo" -> "ươ" (but not after q: "quo" -> "quơ" is handled by the plain o rule).
    private func hornUO(_ w: inout [Letter]) -> Bool {
        guard let i = w.lastIndex(where: { $0.ch == "o" }), i > 0, w[i - 1].ch == "u",
              !(i > 1 && w[i - 2].ch == "q"), w[i].mod != .horn else { return false }
        w[i - 1].mod = .horn
        w[i].mod = .horn
        return true
    }

    private func hasValidFinal(_ w: [Letter]) -> Bool {
        guard let last = w.lastIndex(where: { vowels.contains($0.ch) }) else { return true }
        return finals.contains(String(w[(last + 1)...].map(\.ch)))
    }

    private func vowelGroups(_ w: [Letter]) -> Int {
        var groups = 0, inGroup = false
        for l in w {
            let v = vowels.contains(l.ch)
            if v && !inGroup { groups += 1 }
            inGroup = v
        }
        return groups
    }

    func tonePosition(_ w: [Letter]) -> Int? {
        var idx = w.indices.filter { vowels.contains(w[$0].ch) }
        guard !idx.isEmpty else { return nil }
        // "qu" and "gi" behave as consonants when another vowel follows: quá, già
        if idx.count > 1, idx[0] == 1,
           (w[0].ch == "q" && w[1].ch == "u") || (w[0].ch == "g" && w[1].ch == "i") {
            idx.removeFirst()
        }
        // A marked vowel always takes the tone; in "ươ" it goes on ơ.
        if let i = idx.last(where: { w[$0].ch == "o" && w[$0].mod == .horn }) ?? idx.last(where: { w[$0].mod != .none }) {
            return i
        }
        if idx.last! < w.count - 1 { return idx.last! }   // has final consonant: toán, tiến
        switch idx.count {
        case 1: return idx[0]
        case 2:
            let pair = String(idx.map { w[$0].ch })
            return modernTone && ["oa", "oe", "uy"].contains(pair) ? idx[1] : idx[0]
        default: return idx[1]                            // khoái, người
        }
    }

    private func render(_ w: [Letter], _ tone: Int) -> String {
        var w = w
        // No syllable ends in "ươ": at the end it's "uơ" (huơ, thuở). Typing on ("ng", "i") restores ươ.
        if w.count >= 2, w[w.count - 1].ch == "o", w[w.count - 1].mod == .horn, w[w.count - 2].ch == "u" {
            w[w.count - 2].mod = .none
        }
        let tp = tone > 0 ? tonePosition(w) : nil
        var out = ""
        for (i, l) in w.enumerated() {
            var s = String(l.ch)
            switch l.mod {
            case .circ: s += "\u{302}"
            case .breve: s += "\u{306}"
            case .horn: s += "\u{31B}"
            case .stroke: s = "đ"
            case .none: break
            }
            if i == tp { s.append(toneMarks[tone - 1]) }
            out += l.upper ? s.uppercased() : s
        }
        return out.precomposedStringWithCanonicalMapping   // NFC: a + ̂ + ́ -> ấ
    }
}

private let toneKeys: [Character: (telex: Character, vni: Character)] =
    ["\u{301}": ("s", "1"), "\u{300}": ("f", "2"), "\u{309}": ("r", "3"), "\u{303}": ("x", "4"), "\u{323}": ("j", "5")]

extension Engine {
    /// Keystrokes for `text` after a Backspace. Not the typed keys minus the last one: that drops the tone
    /// typed last ("tiếng" -> "tiên", "người" -> "nguơ"). A shorter run of the typed keys if it gives `text`
    /// (keeps raw words like "worktre" as typed), else `text` typed afresh; nil if neither gives it back.
    func keys(for text: String, typed: String) -> String? {
        var k = typed
        while !k.isEmpty {
            k.removeLast()
            if (k.isEmpty ? "" : convert(k)) == text { return k }
        }
        let fresh = Engine.keys(for: text, vni: method == .vni, toneEarly: false)
        return convert(fresh) == text ? fresh : nil
    }

    /// The keystrokes that type `word`. toneEarly: the tone key right after its vowel, not at the word's end.
    static func keys(for word: String, vni: Bool, toneEarly: Bool, uoShort: Bool = false) -> String {
        var out = "", tone = ""
        for ch in word {
            if ch == "đ" || ch == "Đ" { let d = ch == "Đ" ? "D" : "d"; out += d + (vni ? "9" : d); continue }
            let scalars = Array(String(ch).decomposedStringWithCanonicalMapping.unicodeScalars)
            let base = Character(scalars[0])
            var keys = String(base), t = ""
            for m in scalars.dropFirst() {
                switch m {
                case "\u{302}": keys += vni ? "6" : String(base)
                case "\u{306}": keys += vni ? "8" : "w"
                case "\u{31B}": keys += vni ? "7" : "w"
                default: if let k = toneKeys[Character(m)] { t = String(vni ? k.vni : k.telex) }
                }
            }
            // Telex: a 2nd plain a/e/o right after the same letter must be typed 3x ("booong" -> boong)
            if !vni, !scalars.contains("\u{302}"), "aeo".contains(base), out.last == base { keys += String(base) }
            out += keys
            if toneEarly { out += t } else if !t.isEmpty { tone = t }
        }
        if uoShort { out = out.replacingOccurrences(of: "uwow", with: "uow") }   // "nguowif" style
        return out + tone
    }
}
