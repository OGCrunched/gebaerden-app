import Foundation

struct Clip: Identifiable, Equatable {
    let id = UUID()
    let sign: String?   // Video-ID, nil = Textkarte
    let label: String
    let note: String
}

struct Entry {
    let text: String
    let desc: String
    let credit: Int
    let href: String
}

struct Credit: Identifiable {
    let id: Int
    let holder: String
    let license: String
}

struct Chip: Hashable {
    let label: String
    let say: String
}

struct Category {
    let title: String
    let chips: [Chip]
}

final class Lexicon {
    private(set) var entries: [String: Entry] = [:]
    private(set) var credits: [Credit] = []
    private(set) var categories: [Category] = []
    private var forms: [String: String] = [:]
    private var phrases: [String: String] = [:]
    private var letters: [String: String] = [:]
    private var nouns: [String: String] = [:]
    private var phrasePrefixes = Set<String>()
    private var maxPhrase = 1

    // Wörter ohne eigene Gebärde, die beim Übertragen wegfallen.
    static let stop: Set<String> = Set(("der die das den dem des ein eine einen einem einer eines ist sind bin bist seid war waren wäre sei es zu da also halt mal doch eben denn so dann äh ähm " +
        "auf für an am aus nach über um gegen ab seit zwischen wegen als dass ob sich man wird werden wurde wurden würde würden worden werde wirst zum zur sowie sondern")
        .split(separator: " ").map(String.init))
    private static let articles: Set<String> = ["der", "den", "dem", "des", "ein", "einen", "einem", "mein", "meinen", "meinem", "dein", "deinen", "sein", "seinen", "ihr", "ihren",
                                                "linken", "rechten", "linker", "rechter", "am", "im", "vom", "beim", "jeden", "diesen", "heute", "morgen", "gestern"]

    init() {
        guard let url = Bundle.main.url(forResource: "signs", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        for (id, v) in root["e"] as? [String: [Any]] ?? [:] where v.count >= 4 {
            entries[id] = Entry(text: v[0] as? String ?? "", desc: v[1] as? String ?? "", credit: v[2] as? Int ?? 0, href: v[3] as? String ?? "")
        }
        credits = (root["c"] as? [[String]] ?? []).enumerated().compactMap { i, c in
            c.count >= 2 ? Credit(id: i, holder: c[0], license: c[1]) : nil
        }
        forms = root["f"] as? [String: String] ?? [:]
        phrases = root["p"] as? [String: String] ?? [:]
        letters = root["l"] as? [String: String] ?? [:]
        nouns = (root["nouns"] as? [String: Any] ?? [:]).compactMapValues { $0 as? String }
        for c in root["chips"] as? [[String: Any]] ?? [] {
            let chips: [Chip] = (c["c"] as? [Any] ?? []).compactMap {
                if let s = $0 as? String { return Chip(label: s, say: s) }
                if let a = $0 as? [String], a.count == 2 { return Chip(label: a[0], say: a[1]) }
                return nil
            }
            categories.append(Category(title: c["t"] as? String ?? "", chips: chips))
        }
        for p in phrases.keys {
            let w = p.split(separator: " ").map(String.init)
            maxPhrase = max(maxPhrase, w.count)
            for k in 1..<max(w.count, 1) { phrasePrefixes.insert(w[0..<k].joined(separator: " ")) }
        }
    }

    var signCount: Int { entries.count }

    static func tokens(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        for ch in s where !"'’`´".contains(ch) {
            if ch.isLetter || ch.isNumber { cur.append(ch) } else if !cur.isEmpty { out.append(cur); cur = "" }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// Wie viele Wörter am Ende noch zurückgehalten werden, weil sie Anfang einer Wendung sind
    /// oder das nächste Wort für die Bedeutung brauchen.
    func holdCount(_ words: [String]) -> Int {
        let lower = words.map { $0.lowercased() }
        var k = min(maxPhrase - 1, lower.count)
        while k >= 1 {
            if phrasePrefixes.contains(lower.suffix(k).joined(separator: " ")) { return k }
            k -= 1
        }
        return lower.last == "sein" ? 1 : 0
    }

    func clip(_ id: String, note: String? = nil) -> Clip {
        let e = entries[id]
        let label = e?.text.split(separator: ",").first.map { String($0).trimmingCharacters(in: .whitespaces) } ?? id
        return Clip(sign: id, label: label, note: note ?? e?.desc ?? "")
    }

    func translate(_ words: [String], previous: String?, spell: Bool) -> [Clip] {
        var out: [Clip] = []
        let lower = words.map { $0.lowercased() }
        var i = 0
        while i < words.count {
            var n = min(maxPhrase, words.count - i)
            var matched = false
            while n >= 2 {
                if let id = phrases[lower[i..<(i + n)].joined(separator: " ")], entries[id] != nil {
                    out.append(clip(id)); i += n; matched = true; break
                }
                n -= 1
            }
            if matched { continue }
            let w = words[i], lw = lower[i]
            let prev = i > 0 ? lower[i - 1] : previous?.lowercased()
            let next: String? = i + 1 < words.count ? words[i + 1] : nil
            i += 1
            if let id = special(w, lw, prev: prev, next: next) {
                if !id.isEmpty { out.append(clip(id)) }
                continue
            }
            if let id = forms[lw], entries[id] != nil { out.append(clip(id)); continue }
            if Self.stop.contains(lw) { continue }
            if lw.allSatisfy(\.isNumber) {
                for d in lw { if let id = forms[String(d)] { out.append(clip(id, note: "Ziffer aus \(w)")) } }
                continue
            }
            if spell, lw.allSatisfy(\.isLetter) {
                for ch in lw { if let id = letters[String(ch)] { out.append(Clip(sign: id, label: String(ch).uppercased(), note: "Fingeralphabet: \(w)")) } }
                continue
            }
            out.append(Clip(sign: nil, label: w, note: "Keine Gebärde vorhanden"))
        }
        return out
    }

    /// Wörter mit mehreren Bedeutungen. Rückgabe: nil = normal weiter, "" = nicht gebärden, sonst Video-ID.
    private func special(_ w: String, _ lw: String, prev: String?, next: String?) -> String? {
        let capital = w.first?.isUppercase == true
        let afterArticle = prev.map { Self.articles.contains($0) } ?? false
        switch lw {
        case "sein":
            // "sein Hund" = Besitz, "gesund sein" = Hilfsverb ohne Gebärde
            if let n = next, n.first?.isUppercase == true, !Self.stop.contains(n.lowercased()) { return forms["sein"] ?? "" }
            return ""
        case "morgen":
            if capital, afterArticle, let id = nouns["morgen"] { return id }   // am Morgen = Tageszeit
            return forms["morgen"]                                            // morgen = kommender Tag
        case "arm":
            if capital, afterArticle, let id = nouns["arm"] { return id }
            return forms["arm"]
        case "weg":
            if capital, afterArticle, let id = nouns["weg"] { return id }
            return nil
        default:
            return nil
        }
    }

    func missingWords(_ text: String) -> [String] {
        translate(Self.tokens(text), previous: nil, spell: false).filter { $0.sign == nil }.map(\.label)
    }
}
