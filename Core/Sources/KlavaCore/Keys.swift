import Foundation

/// Касание в долях клавиатуры: x 0…1 по ширине, y в рядах (0…3).
public struct Tap: Equatable, Sendable { public var x, y: Float
    public init(x: Float, y: Float) { self.x = x; self.y = y } }

public enum Keys {
    public static func rows(_ l: Lang) -> [[Character]] {
        l == .ru ? ["йцукенгшщзх", "фывапролджэ", "ячсмитьбю"].map(Array.init) : ["qwertyuiop", "asdfghjkl", "zxcvbnm"].map(Array.init)
    }
    /// Центры букв; ширина буквы = 1/число букв верхнего ряда, ряды по центру.
    public static let centers: [Lang: [Character: Tap]] = {
        var r: [Lang: [Character: Tap]] = [:]
        for l in Lang.allCases {
            let rs = rows(l), w = 1 / Float(rs[0].count); var m: [Character: Tap] = [:]
            for (y, row) in rs.enumerated() {
                let x0 = (1 - Float(row.count) * w) / 2
                for (i, c) in row.enumerated() { m[c] = Tap(x: x0 + (Float(i) + 0.5) * w, y: Float(y) + 0.5) }
            }
            if l == .ru { m["ъ"] = m["ь"]; m["ё"] = m["е"] }
            r[l] = m
        }
        return r
    }()
    static let rowAspect: Float = 1.4 / 11   // высота ряда относительно ширины клавиатуры
    static func distance(_ a: Tap, _ b: Tap, _ l: Lang) -> Float {
        let w = 1 / Float(l == .ru ? 11 : 10)
        let dx = (a.x - b.x) / w, dy = (a.y - b.y) * rowAspect / w
        return (dx * dx + dy * dy).squareRoot()
    }
    public static func nearest(_ t: Tap, _ l: Lang) -> Character {
        let row = rows(l)[max(0, min(2, Int(t.y)))]
        return row.min { abs(centers[l]![$0]!.x - t.x) < abs(centers[l]![$1]!.x - t.x) }!
    }

    // MARK: раскладка ПК
    static let pcEn = Array("qwertyuiop[]asdfghjkl;'zxcvbnm,.`"), pcRu = Array("йцукенгшщзхъфывапролджэячсмитьбюё")
    static let enToRu = Dictionary(uniqueKeysWithValues: zip(pcEn, pcRu)), ruToEn = Dictionary(uniqueKeysWithValues: zip(pcRu, pcEn))
    public static func convert(_ s: String, to l: Lang) -> String? {
        let m = l == .ru ? enToRu : ruToEn; var r = ""
        for ch in s {
            let low = Character(ch.lowercased())
            guard let x = m[low] else { if ch == "-" { r.append(ch); continue }; return nil }
            r += ch.isUppercase ? x.uppercased() : String(x)
        }
        return r
    }
}

/// Цены опечаток: сосед по клавиатуре дёшев, дальняя клавиша дорога; созвучные буквы тоже дёшевы.
struct KeyCosts {
    let lang: Lang
    let transposition: Float = 0.5
    private let table: [Float], sound: [Float]          // sound: только созвучия, соседей оценивает место касания
    private var spatial: [Float]?
    private static let N = Lexicon.alphabetSize
    static let base: Float = 0.05, slope: Float = 0.75, edge: Float = 1.15
    private static var cache: [Lang: ([Float], [Float])] = [:]
    private static let lock = NSLock()

    init(_ lex: Lexicon, taps: [Tap]? = nil, typed: Int = 0) {
        lang = lex.lang
        KeyCosts.lock.lock(); defer { KeyCosts.lock.unlock() }
        if let t = KeyCosts.cache[lex.lang] { (table, sound) = t } else { table = KeyCosts.build(lex, near: true); sound = KeyCosts.build(lex, near: false); KeyCosts.cache[lex.lang] = (table, sound) }
        if let taps, taps.count == typed, typed > 0 {
            var s = [Float](repeating: 9, count: typed * KeyCosts.N)
            let near = taps.map { t in Keys.centers[lex.lang]!.values.map { Keys.distance(t, $0, lex.lang) }.min() ?? 0 }
            for (ch, c) in Keys.centers[lex.lang]! {
                guard let code = lex.encode(String(ch))?.first else { continue }
                for (j, t) in taps.enumerated() {
                    // насколько вероятнее палец целился в набранную клавишу, чем в эту
                    let d = Keys.distance(t, c, lex.lang), own = near[j]
                    s[j * KeyCosts.N + Int(code)] = min(s[j * KeyCosts.N + Int(code)], d < 1.8 ? KeyCosts.base + KeyCosts.slope * max(0, d * d - own * own) : 9)
                }
            }
            spatial = s
        }
    }
    private static func build(_ lex: Lexicon, near: Bool) -> [Float] {
        var t = [Float](repeating: 1.3, count: N * N)
        let cs = Keys.centers[lex.lang]!
        for (a, pa) in cs { for (b, pb) in cs {
            guard let i = lex.encode(String(a))?.first, let j = lex.encode(String(b))?.first else { continue }
            let d = Keys.distance(pa, pb, lex.lang)
            let v: Float = !near ? 1.3 : d < 1.15 ? 0.75 : d < 1.75 ? 0.95 : 1.3
            t[Int(i) * N + Int(j)] = min(t[Int(i) * N + Int(j)], v)
        } }
        let sound = lex.lang == .ru ? ["оа", "еи", "ий", "ыи", "зс", "дт", "бп", "гк", "вф", "жш", "шщ", "ьъ", "еэ", "цс", "яе", "чш", "яи"]
            : ["ei", "ai", "ea", "ou", "sc", "sz", "ck", "iy", "gj", "ao"]
        for p in sound { let c = lex.encode(p)!.map(Int.init)
            for (i, j) in [(c[0], c[1]), (c[1], c[0])] { t[i * N + j] = min(t[i * N + j], 0.75) } }
        for i in 0..<N { t[i * N + i] = 0 }
        return t
    }
    @inline(__always) func sub(_ typed: [UInt8], _ j: Int, _ c: UInt8) -> Float {
        let a = typed[j]; if a == c { return 0 }
        let v: Float
        if let s = spatial { v = min(s[j * KeyCosts.N + Int(c)], sound[Int(a) * KeyCosts.N + Int(c)]) } else { v = table[Int(a) * KeyCosts.N + Int(c)] }
        return j == 0 ? v + (spatial == nil ? 0.25 : 0) : v
    }
    /// Цена превратить набранное в слово; nil, если дороже предела. Таблица одним куском: перестановку трёх строк кортежем оптимизатор Swift портил, и слово отличалось само от себя.
    func distance(_ typed: [UInt8], _ word: [UInt8], most: Float) -> Float? {
        let n = typed.count, w = n + 1; guard n > 0, !word.isEmpty else { return nil }; var t = [Float](repeating: 0, count: w * (word.count + 1))
        for j in 1...n { t[j] = t[j - 1] + extra(typed, j - 1) }
        for i in 1...word.count {
            let c = word[i - 1], p = i > 1 ? word[i - 2] : 0, om = omission(c, after: p, first: i == 1), q = i * w, r = q - w; t[q] = t[r] + om; var best = t[q]
            for j in 1...n {
                var v = min(t[r + j - 1] + sub(typed, j - 1, c), t[r + j] + om, t[q + j - 1] + extra(typed, j - 1))
                if j > 1, i > 1, c == typed[j - 2], p == typed[j - 1], c != p { v = min(v, t[r - w + j - 2] + transposition) }
                t[q + j] = v; best = min(best, v)
            }
            if best > most { return nil }
        }
        let v = t[word.count * w + n]; return v <= most ? v : nil
    }
    @inline(__always) func omission(_ c: UInt8, after p: UInt8, first: Bool) -> Float { c == p ? 0.5 : first ? KeyCosts.edge : 1 }
    @inline(__always) func extra(_ typed: [UInt8], _ j: Int) -> Float { j > 0 && typed[j] == typed[j - 1] ? 0.4 : j == 0 ? KeyCosts.edge : 1 }
}
