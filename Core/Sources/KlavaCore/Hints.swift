import Foundation

/// Эмодзи к слову: «кинжал» → 🗡️. Строки файла лежат по порядку байтов, ищем делением пополам и ничего не разбираем заранее.
public final class Hints: @unchecked Sendable {
    private let d: Data
    public init?(path: String) { guard let x = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped), !x.isEmpty else { return nil }; d = x }
    public func find(_ word: String) -> [String] {
        let q = Array(word.lowercased().replacingOccurrences(of: "ё", with: "е").utf8); guard q.count > 1, q.count < 80 else { return [] }
        return d.withUnsafeBytes { b in
            var lo = 0, hi = b.count
            while lo < hi {
                var s = (lo + hi) / 2; while s > lo, b[s - 1] != 10 { s -= 1 }
                var t = s; while t < b.count, b[t] != 9, b[t] != 10 { t += 1 }
                var e = t; while e < b.count, b[e] != 10 { e += 1 }
                let w = b[s..<t]
                if w.elementsEqual(q) { return t < e ? String(decoding: b[(t + 1)..<e], as: UTF8.self).split(separator: " ").map(String.init) : [] }
                if w.lexicographicallyPrecedes(q) { lo = min(e + 1, hi) } else { hi = s }
            }
            return []
        }
    }
    /// Что предложить к концу строки. drop — сколько букв заменит касание; после пробела слово уже дописано, и эмодзи встаёт за ним.
    public func suggest(_ before: String, fixed: String? = nil) -> (emoji: [String], drop: Int)? {
        let spaced = before.last == " ", body = spaced ? before.dropLast() : before[...]
        let word = String(body.reversed().prefix { $0.isLetter || $0 == "-" }.reversed()); guard !word.isEmpty else { return nil }
        let head = body.dropLast(word.count)
        if head.last == " " {   // «доброе утро», «божья коровка»
            let prev = String(head.dropLast().reversed().prefix { $0.isLetter }.reversed()), r = prev.isEmpty ? [] : find(prev + "-" + (fixed ?? word))
            if !r.isEmpty { return (r, spaced ? 0 : prev.count + 1 + word.count) }
        }
        let r = find(fixed ?? word); return r.isEmpty ? nil : (r, spaced ? 0 : word.count)
    }
}
