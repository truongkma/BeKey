// Self-check for Engine: run via ./build.sh (fails the build on any mismatch).
import Foundation
let telex = Engine(method: .telex)
let vni = Engine(method: .vni)
var failed = 0
func check(_ e: Engine, _ input: String, _ want: String) {
    let got = e.convert(input)
    if got != want { failed += 1; print("FAIL [\(e.method)] \(input) -> \(got), want \(want)") }
}

for (i, o) in [
    ("vieejt", "việt"), ("tieengs", "tiếng"), ("nguwowif", "người"), ("dduwowngf", "đường"),
    ("hoaf", "hoà"), ("khoer", "khoẻ"), ("thuys", "thuý"), ("toans", "toán"), ("quas", "quá"),
    ("giaf", "già"), ("gif", "gì"), ("khoais", "khoái"), ("tw", "tư"), ("aw", "ă"), ("muaf", "mùa"),
    ("Vieejt", "Việt"), ("DDaay", "Đây"), ("ass", "as"), ("tesst", "test"), ("Tesst", "Test"), ("classs", "class"), ("aaa", "aa"), ("ddd", "dd"),
    ("telex", "telex"), ("thuowr", "thuở"), ("khoeo", "khoeo"), ("ddaya", "đây"), ("daua", "dâu"), ("keue", "kêu"), ("toio", "tôi"), ("hoaia", "hoaia"), ("hoawcj", "hoặc"), ("giuwowngf", "giường"), ("quoocs", "quốc"),
    ("worktree", "worktree"), ("suarw", "sửa"), ("suawr", "sửa"), ("muaw", "mưa"), ("quawn", "quăn"), ("suwar", "sửa"),
    ("hoafz", "hoa"), ("hoaz", "hoaz"), ("html", "html"), ("class", "clas"), ("nexxt", "next"), ("cars", "cá"),
] { check(telex, i, o) }

for (i, o) in [
    ("vie65t", "việt"), ("tie61ng", "tiếng"), ("ngu7o72i", "người"), ("d9u7o7ng2", "đường"),
    ("hoa2", "hoà"), ("a8", "ă"), ("a11", "a1"), ("qua1", "quá"), ("Vie65t", "Việt"),
] { check(vni, i, o) }

var classic = telex; classic.modernTone = false
check(classic, "hoaf", "hòa")

print(failed == 0 ? "engine: all tests passed" : "engine: \(failed) failed")
if failed > 0 { exit(1) }

// Round-trip every syllable of the Vietnamese hunspell dictionary (LibreOffice, new tone style):
// Engine.keys(for:) types the word into keystrokes several ways people actually type, convert back, compare.
let words = (try? String(contentsOfFile: "Tests/syllables.txt", encoding: .utf8))?.split(separator: "\n").map(String.init) ?? []
var corpusFails = 0
for word in words {
    var cases = [(telex, Engine.keys(for: word, vni: false, toneEarly: false)), (telex, Engine.keys(for: word, vni: false, toneEarly: true)),
                 (vni, Engine.keys(for: word, vni: true, toneEarly: false)), (vni, Engine.keys(for: word, vni: true, toneEarly: true))]
    if word.contains("ươ") { cases.append((telex, Engine.keys(for: word, vni: false, toneEarly: false, uoShort: true))) }
    for (e, keys) in cases {
        let got = e.convert(keys)
        if got != word { corpusFails += 1; if corpusFails <= 40 { print("CORPUS FAIL [\(e.method)] \(keys) -> \(got), want \(word)") } }
    }
    // Capitalised words must work too.
    let cap = word.prefix(1).uppercased() + word.dropFirst()
    let got = telex.convert(Engine.keys(for: cap, vni: false, toneEarly: false).replacingOccurrences(of: "DD", with: "Dd"))
    if got != cap { corpusFails += 1; if corpusFails <= 40 { print("CORPUS FAIL [cap] \(cap) -> \(got)") } }
}
print("corpus: \(words.count) syllables, \(corpusFails) failures")
if words.isEmpty || corpusFails > 0 { exit(1) }
