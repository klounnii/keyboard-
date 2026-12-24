import Foundation

/// Какие слова стоят перед курсором: `b` ближнее, `a` перед ним. Номер `lex.start` означает начало фразы.
public struct Near: Equatable, Sendable {
    public var b: Int?, a: Int?
    public init(_ b: Int? = nil, _ a: Int? = nil) { self.b = b; self.a = a }
}

/// Пары и тройки слов из живых диалогов (tools/train_lm.cpp). Файл отображается в память, читаются только нужные строки.
public final class Grams {
    private let data: NSData
    private let pairOff, pairs, ctxOff, ctx, triOff, triples: UnsafePointer<UInt32>
    private let pairLam: UnsafePointer<UInt8>
    public let words: Int

    public init?(path: String, words n: Int) {
        guard let d = try? NSData(contentsOfFile: path, options: .alwaysMapped), d.length > 44 else { return nil }
        let p = d.bytes
        guard memcmp(p, "KLM1", 4) == 0 else { return nil }
        func u32(_ i: Int) -> Int { Int(p.load(fromByteOffset: i, as: UInt32.self)) }
        let s = (0..<6).map { u32(20 + 4 * $0) }, contexts = u32(12), tripleCount = u32(16), triplesAt = s[5] + (contexts + 1) * 4
        guard u32(4) == n, d.length == triplesAt + tripleCount * 4 else { return nil }   // словарь и модель собраны не вместе
        func at(_ i: Int) -> UnsafePointer<UInt32> { (p + i).assumingMemoryBound(to: UInt32.self) }
        data = d; words = n
        pairOff = at(s[0]); pairLam = (p + s[1]).assumingMemoryBound(to: UInt8.self); pairs = at(s[2]); ctxOff = at(s[3]); ctx = at(s[4]); triOff = at(s[5]); triples = at(triplesAt)
    }

    @inline(__always) private func find(_ v: UnsafePointer<UInt32>, _ from: Int, _ to: Int, _ id: Int) -> Int? {
        var lo = from, hi = to
        while lo < hi { let m = (lo + hi) / 2; if Int(v[m] >> 8) < id { lo = m + 1 } else { hi = m } }
        return lo < to && Int(v[lo] >> 8) == id ? lo : nil
    }
    @inline(__always) private func row(_ b: Int) -> (Int, Int) { (Int(pairOff[b]), Int(pairOff[b + 1])) }
    private func context(_ b: Int, _ a: Int) -> Int? { find(ctx, Int(ctxOff[b]), Int(ctxOff[b + 1]), a) }

    func pair(_ b: Int, _ w: Int) -> Double? { let r = row(b); return find(pairs, r.0, r.1, w).map { Lexicon.bpow[Int(pairs[$0] & 255)] } }
    /// Вероятность слова `w` с частотой `base` после `near`.
    func probability(_ w: Int, _ near: Near, base: Double) -> Double {
        guard let b = near.b else { return base }
        var p = Double(pairLam[b]) / 255 * base + (pair(b, w) ?? 0)
        if let a = near.a, let c = context(b, a) { p = Double(ctx[c] & 255) / 255 * p + (find(triples, Int(triOff[c]), Int(triOff[c + 1]), w).map { Lexicon.bpow[Int(triples[$0] & 255)] } ?? 0) }
        return p
    }
    /// Доля, которая достаётся словам без учёта контекста.
    func rest(_ near: Near) -> Double {
        guard let b = near.b else { return 1 }
        var p = Double(pairLam[b]) / 255; if let a = near.a, let c = context(b, a) { p *= Double(ctx[c] & 255) / 255 }
        return p
    }
    /// Продолжения, которые встречались после `near`. Одно слово может прийти дважды: из пар и из троек.
    func each(_ near: Near, in r: Range<Int>? = nil, _ f: (Int, Double) -> Void) {
        guard let b = near.b else { return }
        func scan(_ v: UnsafePointer<UInt32>, _ from: Int, _ to: Int, _ k: Double) {
            var lo = from
            if let r { var hi = to; while lo < hi { let m = (lo + hi) / 2; if Int(v[m] >> 8) < r.lowerBound { lo = m + 1 } else { hi = m } } }
            while lo < to { let id = Int(v[lo] >> 8); if let r, id >= r.upperBound { return }; f(id, k * Lexicon.bpow[Int(v[lo] & 255)]); lo += 1 }
        }
        let c = near.a.flatMap { context(b, $0) }, p = row(b)
        if let c { scan(triples, Int(triOff[c]), Int(triOff[c + 1]), 1) }
        scan(pairs, p.0, p.1, c.map { Double(ctx[$0] & 255) / 255 } ?? 1)
    }
}
