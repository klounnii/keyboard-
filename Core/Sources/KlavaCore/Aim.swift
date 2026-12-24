import Foundation

/// Какая буква вероятна следующей. Как у родной клавиатуры: зона нажатия вероятной буквы незаметно шире, маловероятной уже.
public struct NextLetters: Equatable, Sendable {
    var p: [Character: Float] = [:], end: Float = 0   // end: слово закончено, следующий пробел
    public init() {}
    public var isEmpty: Bool { p.isEmpty }
    public subscript(_ c: Character) -> Float { p[c] ?? 0 }
}

extension Corrector {
    /// Разброс пальца в ширинах и высотах клавиши и вес словаря против места касания.
    struct Aim { static var x: Float = 0.27, y: Float = 0.23, weight: Float = 0.5, floor: Float = 0.02, core: Float = 0.24, coreY: Float = 0.27 }

    public func nextLetters(_ before: String, lang l: Lang) -> NextLetters {
        var out = NextLetters(); let lex = lexicon(l)
        let typed = String(before.reversed().prefix(while: Corrector.isWordChar).reversed())
        guard typed.count <= 28, typed.isEmpty || Corrector.script(typed) == l else { return out }
        let head = String(before.dropLast(typed.count)), near = Corrector.near(head, Corrector.context(head, 2), lex)
        let code = typed.isEmpty ? [] : lex.encode(typed) ?? []
        guard typed.isEmpty || !code.isEmpty else { return out }
        let n = code.count, r = n == 0 ? 0..<lex.count : lex.prefixRange(code)
        guard !r.isEmpty else { return out }
        var m = letterMass(lex, code, r); let rest = lex.rest(near); for i in m.indices { m[i] *= rest }
        lex.eachNext(near, in: r) { i, q in guard i < lex.count else { return }; m[lex.len(i) == n ? 0 : Int(lex.char(i, n))] += q }
        // слова самого человека
        let low = typed.lowercased().replacingOccurrences(of: "ё", with: "е")
        if n > 0 { for (w, k) in memory.words where k > 1 && w.count > n && w.hasPrefix(low) { if let c = lex.encode(w), c.count > n { m[Int(c[n])] += Double(k) * 2e-5 } } }
        let sum = m.reduce(0, +); guard sum > 0 else { return out }
        for c in Keys.centers[l]!.keys { if let i = lex.encode(String(c))?.first { out.p[c] = Float(m[Int(i)] / sum) } }
        if l == .ru { out.p["ь"]! += out.p["ъ"]!; out.p["ъ"] = nil; out.p["ё"] = nil }   // на одной клавише
        out.end = n == 0 ? 0 : Float(m[0] / sum); return out
    }
    /// Сколько слов продолжается каждой буквой, без учёта соседних слов. Начало слова считаем один раз: там весь словарь.
    private func letterMass(_ lex: Lexicon, _ code: [UInt8], _ r: Range<Int>) -> [Double] {
        let key = code.count < 2 ? (lex.lang == .ru ? 0 : 100) + Int(code.first ?? 0) : -1
        if key >= 0, let m = Corrector.masses.get(key) { return m }
        var m = [Double](repeating: 0, count: Lexicon.alphabetSize + 1); let n = code.count
        for i in r { m[lex.len(i) == n ? 0 : Int(lex.char(i, n))] += Lexicon.pow[Int(lex.rawFreq(i))] }
        if key >= 0 { Corrector.masses.set(key, m) }
        return m
    }
    /// Весь словарь по первым буквам: посчитать заранее, чтобы первое касание не ждало.
    func warmLetters() { for l in [ru, en] { _ = letterMass(l, [], 0..<l.count); for c in 1..<UInt8(Lexicon.alphabetSize) { let r = l.prefixRange([c]); if !r.isEmpty { _ = letterMass(l, [c], r) } } } }
    final class Masses: @unchecked Sendable {
        private var d: [Int: [Double]] = [:]; private let lock = NSLock()
        func get(_ k: Int) -> [Double]? { lock.lock(); defer { lock.unlock() }; return d[k] }
        func set(_ k: Int, _ v: [Double]) { lock.lock(); d[k] = v; lock.unlock() }
    }
    static let masses = Masses()

    /// Буква, в которую целился палец. " " — пробел. space: где он по ширине.
    /// Касание у середины клавиши всегда даёт её саму, поэтому любое незнакомое слово можно набрать как обычно.
    public func pick(_ raw: Tap, _ l: Lang, next: NextLetters, space: ClosedRange<Float>? = nil) -> Character? {
        let w: Float = l == .ru ? 11 : 10, all = Keys.centers[l]!
        func off(_ t: Tap, _ c: Character) -> (Float, Float) { let m = all[c]!; return ((t.x - m.x) * w, t.y - m.y) }
        if raw.y < 3 { let c = Keys.nearest(raw, l), d = off(raw, c); if abs(d.0) < Aim.core, abs(d.1) < Aim.coreY { return c } }
        else if raw.y > 3.12 { return nil }   // видимая часть пробела — всегда пробел
        let t = memory.straighten([raw], l)[0]; var best: (Character, Float)?
        func chance(_ p: Float) -> Float { next.isEmpty ? 0 : Aim.weight * log(max(0, p) * (1 - Aim.floor) + Aim.floor / 33) }
        for c in all.keys where c != "ъ" && c != "ё" {
            let d = off(t, c); guard abs(d.0) < 1.05, abs(d.1) < 1 else { continue }
            let s = -d.0 * d.0 / (2 * Aim.x * Aim.x) - d.1 * d.1 / (2 * Aim.y * Aim.y) + chance(next[c])
            if best == nil || s > best!.1 { best = (c, s) }
        }
        if let space, space.contains(raw.x), raw.y > 2.8 {
            let d = t.y - 3.5, s = -0.5 - d * d / (2 * Aim.y * Aim.y) + chance(next.end); if best == nil || s > best!.1 { return " " }
        }
        return best?.0
    }
}
