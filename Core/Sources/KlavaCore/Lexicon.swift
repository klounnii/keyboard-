import Foundation

public enum Lang: String, Codable, CaseIterable, Sendable {
    case ru, en
    public var other: Lang { self == .ru ? .en : .ru }
}

/// Частотный словарь + пары слов + фильтр всех словоформ. Файл отображается в память, не загружается целиком:
/// у клавиатуры на iOS жёсткий лимит памяти.
public final class Lexicon {
    public struct Flags: OptionSet { public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let proper = Flags(rawValue: 1), infinitive = Flags(rawValue: 8), tsya = Flags(rawValue: 16), weak = Flags(rawValue: 32), predicate = Flags(rawValue: 64), rude = Flags(rawValue: 128)
    }
    public enum Past: UInt8 { case none = 0, masc, femn, plural }

    public let lang: Lang
    public let count: Int
    public let grams: Grams?
    public static let alphabetSize = 36
    private let data: NSData
    private let offs, bidx, bval: UnsafePointer<UInt32>
    private let blob, fr, fl, yo, bloom: UnsafePointer<UInt8>
    private let bloomBits: UInt64
    private let letters: [Character]
    private let codes: [Character: UInt8]
    static let pow: [Double] = (0..<256).map { Foundation.pow(10, Double($0) / 28 - 9) }
    static let bpow: [Double] = (0..<256).map { Foundation.pow(10, -Double($0) / 40) }

    public init?(path: String, lang: Lang, grams gramsPath: String? = nil) {
        guard let d = try? NSData(contentsOfFile: path, options: .alwaysMapped), d.length > 64 else { return nil }
        let p = d.bytes
        guard memcmp(p, "KLX1", 4) == 0 else { return nil }
        func u32(_ i: Int) -> Int { Int(p.load(fromByteOffset: i, as: UInt32.self)) }
        self.lang = lang; data = d; count = u32(4); grams = gramsPath.flatMap { Grams(path: $0, words: u32(4)) }; bloomBits = UInt64(u32(12))
        let s = (0..<8).map { u32(16 + 4 * $0) }
        offs = (p + s[0]).assumingMemoryBound(to: UInt32.self)
        blob = (p + s[1]).assumingMemoryBound(to: UInt8.self)
        fr = (p + s[2]).assumingMemoryBound(to: UInt8.self)
        fl = (p + s[3]).assumingMemoryBound(to: UInt8.self)
        yo = (p + s[4]).assumingMemoryBound(to: UInt8.self)
        bidx = (p + s[5]).assumingMemoryBound(to: UInt32.self)
        bval = (p + s[6]).assumingMemoryBound(to: UInt32.self)
        bloom = (p + s[7]).assumingMemoryBound(to: UInt8.self)
        letters = Array(lang == .ru ? "абвгдежзийклмнопрстуфхцчшщъыьэюя-" : "abcdefghijklmnopqrstuvwxyz'-")
        var c: [Character: UInt8] = [:]
        for (i, ch) in letters.enumerated() { c[ch] = UInt8(i + 1) }
        if lang == .ru { c["ё"] = c["е"] } else { c["’"] = c["'"] }
        codes = c
    }

    public func encode(_ w: String) -> [UInt8]? {
        var r: [UInt8] = []; r.reserveCapacity(w.count)
        for ch in w.lowercased() { guard let c = codes[ch] else { return nil }; r.append(c) }
        return r.isEmpty ? nil : r
    }
    func letter(_ c: UInt8) -> Character { letters[Int(c) - 1] }

    @inline(__always) func len(_ i: Int) -> Int { Int(offs[i + 1] - offs[i]) }
    @inline(__always) func char(_ i: Int, _ k: Int) -> UInt8 { blob[Int(offs[i]) + k] }

    private func compare(_ i: Int, _ w: [UInt8]) -> Int {
        let n = len(i), b = blob + Int(offs[i])
        for k in 0..<min(n, w.count) where b[k] != w[k] { return b[k] < w[k] ? -1 : 1 }
        return n - w.count
    }
    private func lowerBound(_ w: [UInt8]) -> Int {
        var lo = 0, hi = count
        while lo < hi { let m = (lo + hi) / 2; if compare(m, w) < 0 { lo = m + 1 } else { hi = m } }
        return lo
    }
    public func find(_ w: [UInt8]) -> Int? {
        let i = lowerBound(w)
        return i < count && compare(i, w) == 0 ? i : nil
    }
    public func find(_ w: String) -> Int? { encode(w).flatMap(find) }

    public func prefixRange(_ p: [UInt8]) -> Range<Int> {
        let lo = lowerBound(p); var a = lo, hi = count
        while a < hi {
            let m = (a + hi) / 2
            var isPrefix = len(m) >= p.count
            if isPrefix { for k in 0..<p.count where char(m, k) != p[k] { isPrefix = false; break } }
            if isPrefix { a = m + 1 } else { hi = m }
        }
        return lo..<a
    }

    /// Частота по шкале Zipf: 3 — редкое, 5 — частое, 7 — самое частое.
    public func zipf(_ i: Int) -> Double { Double(fr[i]) / 28 }
    @inline(__always) func rawFreq(_ i: Int) -> UInt8 { fr[i] }
    public func flags(_ i: Int) -> Flags { Flags(rawValue: fl[i]) }
    public func past(_ i: Int) -> Past { Past(rawValue: (fl[i] >> 1) & 3) ?? .none }
    /// Позиция ё, если слово без неё написано однозначно неверно.
    public func yoPosition(_ i: Int) -> Int? { let y = yo[i]; return y > 0 && y < 128 ? Int(y) - 1 : nil }

    public func word(_ i: Int, yo useYo: Bool = false) -> String {
        var r = ""; let y = useYo ? yoPosition(i) : nil
        for k in 0..<len(i) { r.append(k == y ? "ё" : letter(char(i, k))) }
        return r
    }

    /// Есть ли слово среди всех известных словоформ (включая редкие).
    public func isValid(_ w: [UInt8]) -> Bool { find(w) != nil || inBloom(w) }
    func inBloom(_ w: [UInt8]) -> Bool {
        func fnv(_ s: UInt32) -> UInt64 { UInt64(w.reduce(s) { ($0 ^ UInt32($1)) &* 16777619 }) }
        let a = fnv(2166136261), b = fnv(84696351) | 1
        for k in 0..<5 {
            let p = (a + UInt64(k) * b) % bloomBits
            if bloom[Int(p >> 3)] & (1 << UInt8(p & 7)) == 0 { return false }
        }
        return true
    }

    public func pairProbability(_ a: Int, _ b: Int) -> Double? {
        if let grams { return grams.pair(a, b) }
        var lo = Int(bidx[a]), hi = Int(bidx[a + 1])
        while lo < hi {
            let m = (lo + hi) / 2, id = Int(bval[m] >> 8)
            if id == b { return Lexicon.bpow[Int(bval[m] & 255)] }
            if id < b { lo = m + 1 } else { hi = m }
        }
        return nil
    }
    func forEachPair(_ a: Int, in r: Range<Int>? = nil, _ f: (Int, Double) -> Void) {
        var lo = Int(bidx[a]); let end = Int(bidx[a + 1])
        if let r { var hi = end
            while lo < hi { let m = (lo + hi) / 2; if Int(bval[m] >> 8) < r.lowerBound { lo = m + 1 } else { hi = m } }
        }
        while lo < end {
            let id = Int(bval[lo] >> 8)
            if let r, id >= r.upperBound { break }
            f(id, Lexicon.bpow[Int(bval[lo] & 255)]); lo += 1
        }
    }
    static let pairWeight = 0.65
    /// Номер «начала фразы» в модели пар и троек.
    public var start: Int { count }
    func probability(_ i: Int, _ near: Near) -> Double {
        let u = Lexicon.pow[Int(fr[i])]
        if let grams { return grams.probability(i, near, base: u) }
        guard let b = near.b, b < count else { return u }
        return Lexicon.pairWeight * (pairProbability(b, i) ?? 0) + (1 - Lexicon.pairWeight) * u
    }
    /// Частота по шкале Zipf с учётом слов перед ним.
    public func score(_ i: Int, _ near: Near) -> Double { log10(probability(i, near)) + 9 }
    func rest(_ near: Near) -> Double { grams?.rest(near) ?? (near.b.map { $0 < count } == true ? 1 - Lexicon.pairWeight : 1) }
    func eachNext(_ near: Near, in r: Range<Int>? = nil, _ f: (Int, Double) -> Void) {
        if let grams { grams.each(near, in: r, f) } else if let b = near.b, b < count { forEachPair(b, in: r) { f($0, Lexicon.pairWeight * $1) } }
    }

    // MARK: нечёткий поиск
    public struct Match { public let id: Int; public let cost: Float }

    /// Обход словаря как дерева с расстоянием Дамерау—Левенштейна, где цена замены зависит от клавиш.
    func search(_ typed: [UInt8], maxCost: Float, costs: KeyCosts) -> [Match] {
        let n = typed.count
        guard n > 0, n <= 28 else { return [] }
        var out: [Match] = []
        var rows = [[Float]](repeating: [Float](repeating: 0, count: n + 1), count: 34)
        for j in 1...n { rows[0][j] = rows[0][j - 1] + costs.extra(typed, j - 1) }
        var path = [UInt8](repeating: 0, count: 34)

        func rec(_ depth: Int, _ from: Int, _ hi: Int) {
            var lo = from
            if depth > 0, len(lo) == depth {
                if rows[depth][n] <= maxCost { out.append(Match(id: lo, cost: rows[depth][n])) }
                lo += 1
            }
            guard depth < 28 else { return }
            while lo < hi {
                let start = lo, c = char(start, depth)
                var probe = start, step = 1
                while probe + step < hi, char(probe + step, depth) == c { probe += step; step *= 2 }
                var a = probe + 1, b = min(probe + step, hi)
                while a < b { let m = (a + b) / 2; if char(m, depth) == c { a = m + 1 } else { b = m } }
                lo = a
                path[depth] = c
                let prevC = depth > 0 ? path[depth - 1] : 0
                let om = costs.omission(c, after: prevC, first: depth == 0)
                var best = rows[depth][0] + om
                rows[depth + 1][0] = best
                for j in 1...n {
                    var v = rows[depth][j - 1] + costs.sub(typed, j - 1, c)
                    v = min(v, rows[depth][j] + om, rows[depth + 1][j - 1] + costs.extra(typed, j - 1))
                    if j > 1, depth > 0, c == typed[j - 2], prevC == typed[j - 1], c != prevC {
                        v = min(v, rows[depth - 1][j - 2] + costs.transposition)
                    }
                    rows[depth + 1][j] = v
                    if v < best { best = v }
                }
                if best <= maxCost { rec(depth + 1, start, a) }
            }
        }
        rec(0, 0, count)
        return out
    }
}
