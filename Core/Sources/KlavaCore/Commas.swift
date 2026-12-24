import Foundation

/// Модель запятых: логистическая регрессия на признаках промежутка между словами, обучена `tools/train_commas.cpp` на русском корпусе.
/// Признаки обязаны совпадать с обучением байт в байт. Файл отображается в память, как и словари.
public final class Commas {
    struct Word { var hash: UInt32 = 0, tail: UInt32 = 0, kind: UInt32 = 0; var text: Substring = "" }   // kind: 1 сказуемое, 2 инфинитив
    struct Token { var word: Word, gap: UInt32 }                                                            // gap перед словом: 0 пробел, 1 запятая, 2 граница
    private let data: NSData, scale: Float, mask: UInt32, size: Int
    private let weights: UnsafePointer<Int8>

    public init?(path: String) {
        guard let d = try? NSData(contentsOfFile: path, options: .alwaysMapped), d.length > 16, d.bytes.load(as: UInt32.self) == 0x314D4F43 else { return nil }
        let bits = d.bytes.load(fromByteOffset: 4, as: UInt32.self); size = 1 << Int(bits)
        guard bits < 24, d.length >= 16 + 2 * size else { return nil }
        data = d; mask = UInt32(size - 1); scale = d.bytes.load(fromByteOffset: 8, as: Float.self); weights = (d.bytes + 16).assumingMemoryBound(to: Int8.self)
    }

    func touch() { var x: Int = 0; for i in stride(from: 0, to: size * 2, by: 4096) { x &+= Int(weights[i]) }; Commas.sink = x }
    private static var sink = 0

    private static func fnv<S: Sequence>(_ s: S) -> UInt32 where S.Element == UInt32 { s.reduce(2166136261) { ($0 ^ $1) &* 16777619 } }
    private func mix(_ t: UInt32, _ a: UInt32, _ b: UInt32 = 0, _ c: UInt32 = 0) -> Int {
        var h = t &* 0x9E3779B1
        for x in [a, b, c] { h ^= x; h = h &* 0x85EBCA6B; h ^= h >> 15 }
        h = h &* 0xC2B2AE35; h ^= h >> 16
        return Int(h & mask)
    }

    /// Хвост текста по словам, не дальше границы предложения.
    static func tokens(_ text: String, _ kind: (String) -> UInt32) -> [Token] {
        var out: [Token] = [], gap: UInt32 = 2, start: String.Index?, other = false
        let t = text.suffix(260)
        func close(_ end: String.Index) {
            guard let s = start else { return }
            var w = t[s..<end]; if !other { while w.last == "-" { w.removeLast() } }
            if other { out.append(Token(word: Word(hash: 1, tail: 1, kind: 0, text: w), gap: gap)) } else if !w.isEmpty {
                let u = w.lowercased().unicodeScalars.map { $0.value == 0x451 ? 0x435 : $0.value }
                out.append(Token(word: Word(hash: fnv(u), tail: fnv(u.suffix(3)), kind: kind(String(w)), text: w), gap: gap))
            }
            gap = 0; start = nil; other = false
        }
        for i in t.indices {
            let c = t[i], v = c.unicodeScalars.first!.value
            if (0x410...0x44F).contains(v) || v == 0x401 || v == 0x451 || (c == "-" && start != nil) { if start == nil { start = i } }
            else if c.isLetter || c.isNumber { if start == nil { start = i }; other = true }
            else { close(i); if c == " " || c == "\u{a0}" {} else if c == "," { gap = max(gap, 1) } else { gap = 2 } }
        }
        close(t.endIndex)
        return out
    }

    /// Для модели «тся/ться» (Resources/tsya.bin): больше нуля, если слову `i` нужно «ться». `base` — то же слово с «тся».
    func infinitive(_ tokens: [Token], _ i: Int, base: String, look: Bool) -> Float {
        guard tokens.indices.contains(i) else { return 0 }
        var t = tokens; t[i].word = Word(hash: Commas.fnv(base.unicodeScalars.map { $0.value == 0x451 ? 0x435 : $0.value }), tail: Commas.fnv("тся".unicodeScalars.map(\.value)), kind: t[i].gap)
        let z = score(t, i, look: look); return z < -90 ? 0 : z
    }
    /// Уверенность, что перед словом `i` нужна запятая. `look`: следующее слово уже известно.
    func score(_ t: [Token], _ i: Int, look: Bool) -> Float {
        let a = i - 1; guard a >= 0, t[i].gap != 2, t[i].word.hash != 1, t[a].word.hash != 1 else { return -99 }
        let r = t[i].word, l1 = t[a].word; var l2 = Word(), l3 = Word(), b2: UInt32 = 2, b3: UInt32 = 2
        if t[a].gap != 2, a > 0 { l2 = t[a - 1].word; b2 = t[a].gap; if t[a - 1].gap != 2, a > 1 { l3 = t[a - 2].word; b3 = t[a - 1].gap } }
        var st = a, v: UInt32 = l1.kind == 1 ? 1 : 0, inf: UInt32 = l1.kind == 2 ? 1 : 0
        while t[st].gap == 0, st > 0, i - st < 24 { st -= 1; if t[st].word.kind == 1 { v += 1 } else if t[st].word.kind == 2 { inf += 1 } }
        let V = min(v, 2) * 3 + min(inf, 2), S = t[st].word.hash, B = t[st].gap, d = UInt32(min(i - st, 9)), C = l1.kind * 3 + r.kind
        var z = 0; let w = weights + (look ? size : 0)
        func add(_ k: Int) { z += Int(w[k]) }
        add(mix(1, 0)); add(mix(2, r.hash)); add(mix(3, l1.hash)); add(mix(4, l1.hash, r.hash)); add(mix(5, l2.hash, l1.hash, b2)); add(mix(6, l2.hash, l1.hash, r.hash)); add(mix(7, l2.hash, r.hash, b2))
        add(mix(8, l1.tail, r.tail)); add(mix(9, l1.tail, r.hash)); add(mix(10, l1.hash, r.tail)); add(mix(11, V, r.hash, B)); add(mix(12, V, C, B * 16 + d)); add(mix(13, S, r.hash)); add(mix(14, S, V, B * 16 + r.kind))
        add(mix(15, S, d, r.kind)); add(mix(16, d, r.hash)); add(mix(17, l2.tail, l1.tail, r.tail)); add(mix(18, l3.hash, l2.hash &* 31 &+ l1.hash, b3)); add(mix(19, V, r.tail, l1.tail)); add(mix(20, V, l1.hash, r.kind))
        if look {
            let n = i + 1 >= t.count || t[i + 1].gap == 2 ? Word() : t[i + 1].word
            add(mix(21, r.hash, n.hash)); add(mix(22, l1.hash, r.hash, n.hash)); add(mix(23, V * 4 + n.kind, r.hash, B)); add(mix(24, l1.tail, r.tail, n.tail)); add(mix(25, V, C * 3 + n.kind, l1.tail)); add(mix(26, l1.hash, n.hash)); add(mix(27, r.tail, n.tail, V)); add(mix(28, l1.tail, r.hash, n.tail))
        }
        return Float(z) * scale
    }
}
