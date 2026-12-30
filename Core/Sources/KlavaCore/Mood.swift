import Foundation

/// Маленькая обученная модель «фраза → эмодзи»: средний вектор слов и один слой. Работает на телефоне, текст никуда не уходит.
/// Файл собирают tools/emoji_phrases.py и tools/train_emoji.cpp, его строение описано там же.
public final class Mood: @unchecked Sendable {
    public struct Guess: Equatable, Sendable { public var emoji: String, p: Float }
    private let d: Data, n: Int, size: Int, labels: [String], w: [Float], b: [Float], hashes = 20, scales: Int, rows: Int
    public init?(path: String) {
        guard let d = try? Data(contentsOf: URL(fileURLWithPath: path), options: .alwaysMapped), d.count > 20, d.prefix(4).elementsEqual("KEM1".utf8) else { return nil }
        let h = d.withUnsafeBytes { b in (1...4).map { Int(UInt32(littleEndian: b.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self))) } }
        let n = h[0], size = h[1], l = h[2], scales = 20 + 4 * n, rows = scales + 4 * n, net = (rows + n * size + 3) / 4 * 4, tail = net + 4 * l * size + 4 * l
        guard n > 0, size > 0, l > 1, d.count == tail + h[3] else { return nil }
        func floats(_ at: Int, _ k: Int) -> [Float] { d.withUnsafeBytes { b in (0..<k).map { b.loadUnaligned(fromByteOffset: at + $0 * 4, as: Float.self) } } }
        labels = String(decoding: d[(d.startIndex + tail)...], as: UTF8.self).components(separatedBy: "\n"); guard labels.count == l else { return nil }
        w = floats(net, l * size); b = floats(net + 4 * l * size, l); self.d = d; self.n = n; self.size = size; self.scales = scales; self.rows = rows
    }
    /// Слова последней фразы: до точки, переноса строки или эмодзи.
    static func words(_ before: String) -> [String] {
        var r: [String] = [], cur = "", inside = false
        for c in before.suffix(240).lowercased().reversed() {
            if ("а"..."я").contains(c) || ("a"..."z").contains(c) { cur.append(c); inside = true } else if c == "ё" { cur.append("е"); inside = true } else {
                if !cur.isEmpty { r.append(String(cur.reversed())); cur = ""; if r.count == 16 { break } }
                if inside, c == "." || c == "!" || c == "?" || c == "…" || c == "\n" || c.unicodeScalars.first!.value > 0x2100 { break }
            }
        }
        if !cur.isEmpty, r.count < 16 { r.append(String(cur.reversed())) }
        return r
    }
    /// Самые подходящие эмодзи. Пусто, если фраза обычная и ничего не просит.
    public func guess(_ before: String, over least: Float = 0.5) -> [Guess] {
        var x = [Float](repeating: 0, count: size), m: Float = 0
        d.withUnsafeBytes { raw in
            func add<S: Sequence>(_ s: S) where S.Element == UInt8 {
                var h: UInt32 = 2166136261; for c in s { h = (h ^ UInt32(c)) &* 16777619 }
                var lo = 0, hi = n; while lo < hi { let k = (lo + hi) / 2; if UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: hashes + 4 * k, as: UInt32.self)) < h { lo = k + 1 } else { hi = k } }
                guard lo < n, UInt32(littleEndian: raw.loadUnaligned(fromByteOffset: hashes + 4 * lo, as: UInt32.self)) == h else { return }
                let k = raw.loadUnaligned(fromByteOffset: scales + 4 * lo, as: Float.self), at = rows + lo * size; m += 1
                for i in 0..<size { x[i] += k * Float(Int8(bitPattern: raw[at + i])) }
            }
            for t in Mood.words(before) { add(t.utf8); if t.count > 5 { add((t.prefix(5) + "*").utf8) } }
        }
        guard m > 0 else { return [] }
        var z = b; for l in 0..<labels.count { var s: Float = 0; for i in 0..<size { s += w[l * size + i] * x[i] }; z[l] += s / m }
        let top = z.max()!; var sum: Float = 0; for l in z.indices { z[l] = Foundation.exp(z[l] - top); sum += z[l] }
        let best = z.indices.filter { z[$0] / sum > least * 0.5 }.sorted { z[$0] > z[$1] }
        guard let f = best.first, labels[f] != "none", z[f] / sum > least else { return [] }
        return best.filter { labels[$0] != "none" && z[$0] > z[f] * 0.5 }.map { Guess(emoji: labels[$0], p: z[$0] / sum) }
    }
}
