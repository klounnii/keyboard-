import Foundation

/// Слипшиеся слова, в том числе с опечатками и с буквой вместо пробела: «какдела», «понялчтткриво», «какмдела».
/// Ищем самое вероятное разбиение: частоты и сочетания слов против цены опечаток и пропущенных пробелов. Всё в десятичных логарифмах.
/// Числа подобраны на живых фразах: склеенных точно, с дрожью пальца и с буквой вместо пробела, и на чужих словах, которые резать нельзя.
enum Glue {
    static let miss = 2.0          // пробел не нажался
    static let slip = 1.6          // вместо пробела попали в букву над ним
    static let typo = 0.9          // опечатка внутри слипшихся слов подозрительнее обычной
    static let floor = -9.4, perLetter = 1.1, free = 6.0, long = 0.7   // чем длиннее незнакомое слово, тем охотнее его делим
    static let one = 0.6, two = 0.3, tail = 0.8            // короткие слова легко мерещатся в чужом, особенно на конце
    static let odd = 1.2, known2 = 5.0, known3 = 4.0       // «стр», «ул», «оп»
    static let width = 6, each = 6
    /// Последнее слово без пробела: с какой длины, какое слово ещё может дописываться, насколько конец должен быть похож на конец.
    static let least = 3, rare = 2.2, end = 0.5
}

extension Lexicon {
    /// Все слова, на которые похоже начало набранного: номер слова, сколько букв оно заняло и во что обошлись опечатки.
    func parts(_ typed: [UInt8], maxCost: Float, costs: KeyCosts, _ found: (Int, Int, Float) -> Void) {
        let n = typed.count; guard n > 0, n <= 28 else { return }
        var rows = [Float](repeating: 0, count: 34 * (n + 1)), path = [UInt8](repeating: 0, count: 34); let w = n + 1
        for j in 1...n { rows[j] = rows[j - 1] + costs.extra(typed, j - 1) }
        func rec(_ depth: Int, _ from: Int, _ hi: Int) {
            var lo = from
            if depth > 0, len(lo) == depth { for j in 1...n where rows[depth * w + j] <= maxCost { found(lo, j, rows[depth * w + j]) }; lo += 1 }
            guard depth < 28 else { return }
            while lo < hi {
                let start = lo, c = char(start, depth); var probe = start, step = 1
                while probe + step < hi, char(probe + step, depth) == c { probe += step; step *= 2 }
                var a = probe + 1, b = min(probe + step, hi); while a < b { let m = (a + b) / 2; if char(m, depth) == c { a = m + 1 } else { b = m } }
                lo = a; path[depth] = c
                let prev = depth > 0 ? path[depth - 1] : 0, om = costs.omission(c, after: prev, first: depth == 0), r = depth * w, q = r + w
                var best = rows[r] + om; rows[q] = best
                for j in 1...n {
                    var v = min(rows[r + j - 1] + costs.sub(typed, j - 1, c), rows[r + j] + om, rows[q + j - 1] + costs.extra(typed, j - 1))
                    if j > 1, depth > 0, c == typed[j - 2], prev == typed[j - 1], c != prev { v = min(v, rows[r - w + j - 2] + costs.transposition) }
                    rows[q + j] = v; if v < best { best = v }
                }
                if best <= maxCost { rec(depth + 1, start, a) }
            }
        }
        rec(0, 0, count)
    }
}

/// Чего в русском языке не бывает, хотя по частотам похоже на два слова: приставка — не предлог, суффикс — не союз.
struct Seams {
    let lex: Lexicon, preps: Set<Int>, negs: Set<Int>, me: Int?, or: Int?, no: Int?
    init(_ lex: Lexicon) {
        self.lex = lex; func ids(_ s: String) -> Set<Int> { Set(s.split(separator: " ").compactMap { lex.find(String($0)) }) }
        preps = lex.lang == .ru ? ids("по за на с со от до из в во о об у к под при про без над") : []; negs = lex.lang == .ru ? ids("не ни") : []; me = lex.lang == .ru ? lex.find("я") : lex.find("i"); or = lex.lang == .ru ? lex.find("или") : nil; no = lex.lang == .ru ? lex.find("нет") : nil
    }
    /// Может ли `b` стоять сразу после `a`. last — `b` последнее, слип между ними был буквой вместо пробела.
    func fits(_ a: Int, _ b: Int, last: Bool, slip: Bool) -> Bool {
        let la = lex.len(a), lb = lex.len(b)
        if slip, la == 1 && a != me || lb == 1 && b != me { return false }   // «виновый» — не «в новый», «плюсик» — не «плюс к»
        if last, lb == 1, b != me { return false }
        if last, lb < 4, !seen(a, b) { return false }  // «хардкорно» — не «хардкор но», «бомбанет» — не «бомба нет»
        if last, b == or { return false }              // «зашкварили» — не «зашквар или»
        if preps.contains(a) { return seen(a, b) || !isVerb(b) }        // «задонатить» — не «за донатить»
        if negs.contains(a) { return seen(a, b) || isVerb(b) }          // «неадекватов» — не «не адекватов»
        if a == no { return seen(a, b) || !isVerb(b) }        // «нетработает» — «не работает»
        return true
    }
    /// Встречались ли эти слова рядом чаще, чем по опечатке.
    func seen(_ a: Int, _ b: Int) -> Bool { (lex.pairProbability(a, b) ?? 0) > Seams.rare }
    static let rare = 1e-4
    func isVerb(_ i: Int) -> Bool {
        var w = lex.word(i).replacingOccurrences(of: "ё", with: "е"); guard lex.lang == .ru, w.count > 3 else { return false }
        if w.hasSuffix("ся") || w.hasSuffix("сь") { w = String(w.dropLast(2)); if w.hasSuffix("т") || w.hasSuffix("ь") || w.hasSuffix("л") { return true } }
        func has(_ drop: Int, _ add: String...) -> Bool { add.contains { lex.find(String(w.dropLast(drop)) + $0) != nil } }
        for e in ["ешь", "ишь"] where w.hasSuffix(e) { return true }
        if w.hasSuffix("ть") || w.hasSuffix("чь") { return w.count > 4 && (has(2, "л", "г", "ла") || w.hasSuffix("ить") || w.hasSuffix("овать")) }
        for e in ["ла", "ло", "ли"] where w.hasSuffix(e) { return has(2, "ть") }
        if w.hasSuffix("л") { return has(1, "ть") }
        for (e, inf) in [("ует", "овать"), ("уют", "овать"), ("ую", "овать"), ("уй", "овать"), ("уйте", "овать"), ("ает", "ать"), ("ают", "ать"), ("аю", "ать"), ("ай", "ать"), ("айте", "ать"), ("яет", "ять"), ("яют", "ять"), ("яю", "ять"), ("яй", "ять"), ("еет", "еть"), ("еют", "еть"), ("ею", "еть"), ("ит", "ить"), ("ят", "ить"), ("ет", "ешь"), ("ут", "ешь"), ("ют", "ешь"), ("ем", "ешь"), ("ете", "ешь"), ("им", "ишь"), ("ите", "ить")] where w.hasSuffix(e) && has(e.count, inf) { return true }
        return false
    }
}

extension Corrector {
    /// Самое вероятное разбиение на два слова и больше. typo — оценка лучшего одного слова: там та же вероятность плюс 9.
    func unglue(_ code: [UInt8], _ lex: Lexicon, _ near: Near, taps: [Tap]?, over typo: Double?) -> [Int]? {
        let n = code.count, g = Glue.self; guard n >= 5, n <= 26 else { return nil }
        // Хуже этого разбиение не нужно: слово либо чужое, либо в нём просто опечатка. Дальше вероятность только падает, поэтому слабые пути бросаем сразу.
        let need = max(g.floor - g.perLetter * max(0, Double(n) - g.free) - g.long * max(0, Double(n) - 10), (typo ?? -99) - 9)
        struct Way { var words: [Int], near: Near, score: Double, slip = false }; let seams = seams(lex)
        let good = taps?.count == n ? taps : nil, above = Set((lex.lang == .ru ? "чсмитьб" : "xcvbnm").compactMap { lex.encode(String($0))?.first })
        /// Цена буквы вместо пробела: чем ниже по клавише пришлось касание, тем вероятнее, что целились в пробел.
        func slip(_ j: Int) -> Double? { guard above.contains(code[j]) else { return nil }; guard let t = good?[j] else { return g.slip + 0.9 }; let d = Double(3.35 - min(3.35, t.y)) / 0.27; return g.slip + d * d / 4.6 }
        let es = lex.lang == .ru ? lex.encode("ся") : nil; var at = [[Way]](repeating: [], count: n + 1); at[0] = [Way(words: [], near: near, score: 0)]
        for i in 0..<n where !at[i].isEmpty {
            let ways = at[i].filter { $0.score > need }.sorted { $0.score > $1.score }.prefix(g.width); if ways.isEmpty { continue }; let rest = Array(code[i...]), most: Float = rest.count < 4 && i == 0 ? 0 : 1.15
            var by: [Int: [(id: Int, cost: Double, base: Double)]] = [:]
            lex.parts(rest, maxCost: most, costs: KeyCosts(lex, taps: good.map { Array($0[i...]) }, typed: rest.count)) { id, len, cost in
                let L = lex.len(id); if i == 0, len == n { return }
                if L == 1 { guard cost == 0, lex.lang == .ru ? Rules.shortWords.contains(lex.word(id)) : ["a", "i"].contains(lex.word(id)) else { return } }
                if L == 2, cost > 0.3 { return }; if L == 3, cost > 1 { return }; if cost > 0.3, lex.flags(id).contains(.rude) { return }
                let c = Double(cost) * tuning.lambda + (cost > 0.3 ? g.typo : 0) + (L == 1 ? g.one : L == 2 ? g.two : 0) + (L == 2 && lex.zipf(id) < g.known2 || L == 3 && lex.zipf(id) < g.known3 ? g.odd : 0) + (L < 3 && i + len == n ? g.tail : 0); if ways[0].score - c > need { by[len, default: []].append((id, c, lex.zipf(id) - c)) }
            }
            for (len, all) in by {
                let j = i + len, top = all.count > 40 ? Array(all.sorted { $0.base > $1.base }.prefix(40)) : all
                var next: [Way] = []
                for w in ways { for t in top { if let p = w.words.last, !seams.fits(p, t.id, last: j == n, slip: w.slip) { continue }; next.append(Way(words: w.words + [t.id], near: Near(t.id, w.near.b), score: w.score + lex.score(t.id, w.near) - 9 - t.cost)) } }
                next.sort { $0.score > $1.score }; let keep = next.prefix(g.each)
                if j == n { at[n] += keep } else {
                    at[j] += keep.map { Way(words: $0.words, near: $0.near, score: $0.score - g.miss) }
                    if j + 1 < n, !(j + 2 == n && es.map { $0[...] == code[j...] } == true), let s = slip(j) { let sure = good.map { $0[j].y > 2.75 } ?? false;  at[j + 1] += keep.map { Way(words: $0.words, near: $0.near, score: $0.score - s, slip: !sure) } }
                }
            }
        }
        return at[n].filter { $0.words.count > 1 && $0.score > need }.max { $0.score < $1.score }?.words
    }
}

// MARK: последнее слово
extension Lexicon {
    /// Сколько в языке слов, начало которых похоже на набранное: вероятность, что слово ещё не дописали. По шкале Zipf.
    func open(_ typed: [UInt8], maxCost: Float, costs: KeyCosts, lambda: Double) -> Double {
        let n = typed.count; guard n > 0, n <= 28 else { return -9 }
        var rows = [Float](repeating: 0, count: 34 * (n + 1)), path = [UInt8](repeating: 0, count: 34), mass = 0.0; let w = n + 1
        for j in 1...n { rows[j] = rows[j - 1] + costs.extra(typed, j - 1) }
        func add(_ r: Range<Int>, _ cost: Float) { guard cost < 9 else { return }; var s = 0.0; for i in r { s += Lexicon.pow[Int(rawFreq(i))] }; mass += s * Foundation.pow(10, -lambda * Double(cost)) }
        /// near — во что обошлось набранное как начало этих слов.
        func rec(_ depth: Int, _ from: Int, _ hi: Int, _ near: Float) {
            var lo = from; if depth > 0, len(lo) == depth { add(lo..<(lo + 1), near); lo += 1 }
            let near = depth > 0 ? min(near, rows[depth * w + n]) : near; guard depth < 28 else { return }
            while lo < hi {
                let start = lo, c = char(start, depth); var probe = start, step = 1
                while probe + step < hi, char(probe + step, depth) == c { probe += step; step *= 2 }
                var a = probe + 1, b = min(probe + step, hi); while a < b { let m = (a + b) / 2; if char(m, depth) == c { a = m + 1 } else { b = m } }
                lo = a; path[depth] = c
                let prev = depth > 0 ? path[depth - 1] : 0, om = costs.omission(c, after: prev, first: depth == 0), r = depth * w, q = r + w
                var best = rows[r] + om; rows[q] = best
                for j in 1...n {
                    var v = min(rows[r + j - 1] + costs.sub(typed, j - 1, c), rows[r + j] + om, rows[q + j - 1] + costs.extra(typed, j - 1))
                    if j > 1, depth > 0, c == typed[j - 2], prev == typed[j - 1], c != prev { v = min(v, rows[r - w + j - 2] + costs.transposition) }
                    rows[q + j] = v; if v < best { best = v }
                }
                if best <= maxCost { rec(depth + 1, start, a, near) } else { add(start..<a, near) }
            }
        }
        rec(0, 0, count, 9); return mass > 0 ? log10(mass) + 9 : -9
    }
}

extension Corrector {
    /// Человек остановился, не поставив пробел: последнее слово перед отправкой. Исправляем, только если это точно не середина слова.
    public func finish(_ before: String, taps: [Tap]? = nil, keepLower: Bool = false) -> Edit? {
        let typed = String(before.reversed().prefix(while: Corrector.isWordChar).reversed()), low = typed.lowercased()
        guard typed.count >= Glue.least, typed.count <= 28, let l = Corrector.script(typed), !isKnown(low, l), let code = lexicon(l).encode(low) else { return nil }
        let lex = lexicon(l); guard !lex.prefixRange(code).contains(where: { lex.zipf($0) > Glue.rare }) else { return nil }
        guard let e = evaluate(before, taps: taps, keepLower: keepLower), e.switchTo == nil, e.fixes.contains(.typo) || e.fixes.contains(.split) else { return nil }
        if low.hasPrefix(e.shown.lowercased()), low.last != e.shown.lowercased().last { return nil }   // «какд» — может быть, начато «какдела»
        let whole = String(before.dropLast(e.delete)) + e.insert, next = nextLetters(whole, lang: l); guard Double(next.end) > Glue.end else { return nil }
        if e.fixes.contains(.typo), let id = lex.find(e.shown.lowercased()) {
            let own = lex.search(code, maxCost: maxCost(code.count, taps?.count == code.count), costs: KeyCosts(lex, taps: taps, typed: code.count)).first { $0.id == id }.map { lex.zipf(id) - Double($0.cost) * tuning.lambda } ?? 0
            guard own > lex.open(code, maxCost: maxCost(code.count, taps?.count == code.count), costs: KeyCosts(lex, taps: taps, typed: code.count), lambda: tuning.lambda) else { return nil }
        }
        return settle(before, e, taps)
    }
}
