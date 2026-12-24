import Foundation

public enum Fix: String, Codable, Sendable { case shortcut, layout, typo, split, join, twoCaps, names, sentence, commas, endings, yo, doubles, myWord, previous }

/// Правка хвоста текста: стереть `delete` символов и вставить `insert`.
public struct Edit: Equatable, Sendable {
    public var delete: Int, insert: String
    public var removed: String            // что было стёрто: нужно для отмены
    public var fixes: [Fix]
    public var shown: String              // слово для анимации
    public var original: String           // исходное слово
    public var keys: [String]             // ключи для «больше так не исправляй»
    public var switchTo: Lang?
}

public struct Suggestions: Equatable, Sendable {
    public struct Item: Equatable, Sendable { public var text: String; public var fix: Bool }
    public var typed = "", items: [Item] = []
    /// Недописанный хвост слова, когда продолжение почти очевидно.
    public var ghost: String?
    public init() {}
}

public final class Corrector {
    public let ru: Lexicon, en: Lexicon, commas: Commas?
    public var settings: Settings { didSet { refresh() } }
    public var memory = Memory()
    private var expand: [String: String] = [:], mine: [String: String] = [:], black: Set<String> = []

    public init(ru: Lexicon, en: Lexicon, commas: Commas? = nil, settings: Settings = Settings()) { self.ru = ru; self.en = en; self.commas = commas; self.settings = settings; refresh() }
    /// Прочитать модели заранее, чтобы первое слово не ждало диск. Безопасно в фоне.
    public func warm() { _ = KeyCosts(ru); _ = KeyCosts(en); commas?.touch() }
    private func refresh() {
        expand = [:]
        if settings.readyShortcuts { for s in Settings.ready { expand[s.short] = s.full } }
        for s in settings.shortcuts { expand[s.short.lowercased()] = s.full }
        mine = Dictionary(settings.myWords.map { ($0.lowercased(), $0) }, uniquingKeysWith: { $1 })
        black = Set(settings.blacklist.map { $0.lowercased() })
    }

    // MARK: разбор
    struct Word { var text: String; var before: String }   // before: что стоит между предыдущим словом и этим
    static func isWordChar(_ c: Character) -> Bool { c.isLetter || c == "-" || c == "'" || c == "’" }
    public static func script(_ s: String) -> Lang? {
        var r = false, e = false
        for u in s.unicodeScalars { if (0x410...0x44F).contains(u.value) || u.value == 0x401 || u.value == 0x451 { r = true } else if (65...90).contains(u.value) || (97...122).contains(u.value) { e = true } }
        return r == e ? nil : r ? .ru : .en
    }
    public func lexicon(_ l: Lang) -> Lexicon { l == .ru ? ru : en }

    /// Последние слова перед курсором, от ближнего к дальнему.
    static func context(_ head: String, _ n: Int = 3) -> [(word: String, after: String)] {
        var out: [(String, String)] = [], word = "", sep = ""
        for c in head.reversed() {
            if isWordChar(c) { word.append(c); continue }
            if !word.isEmpty {
                if word.contains(where: \.isLetter) { out.append((String(word.reversed()), String(sep.reversed()))); sep = ""; if out.count == n { return out } } else { sep += word }
                word = ""
            }
            if c == "\n" { return out }
            sep.append(c)
        }
        if word.contains(where: \.isLetter) { out.append((String(word.reversed()), String(sep.reversed()))) }
        return out
    }
    public static func startsSentence(_ head: String) -> Bool {
        let quotes: Set<Character> = ["«", "\"", "(", "“", "„", "—", "-"]
        var h = Substring(head); var spaced = false
        while let c = h.last, c == " " || c == "\u{a0}" || quotes.contains(c) { h.removeLast(); if c == " " || c == "\u{a0}" { spaced = true } }
        guard let c = h.last else { return true }
        if c.isNewline { return true }
        guard spaced, ".!?…".contains(c) else { return false }
        if c == "." {
            h.removeLast()
            if h.last == "." { return true }
            let w = h.reversed().prefix { $0.isLetter }.reversed().map(String.init).joined().lowercased()
            if Rules.abbreviations.contains(w) || w.count == 1 { return false }
        }
        return true
    }

    private enum Case { case lower, cap, upper, twoCaps, mixed }
    private func caseOf(_ w: String) -> Case {
        let l = w.filter(\.isLetter); guard let f = l.first else { return .lower }
        let rest = l.dropFirst()
        if !l.contains(where: \.isUppercase) { return .lower }
        if f.isUppercase, !rest.contains(where: \.isUppercase) { return .cap }
        if l.count > 1, l.allSatisfy(\.isUppercase) { return .upper }
        if l.count > 2, f.isUppercase, rest.first!.isUppercase, !rest.dropFirst().contains(where: \.isUppercase) { return .twoCaps }
        return .mixed
    }
    public static func capitalized(_ s: String) -> String { s.prefix(1).uppercased() + s.dropFirst() }
    private func apply(_ c: Case, _ s: String) -> String {
        switch c { case .upper: return s.uppercased(); case .cap, .twoCaps: return Corrector.capitalized(s); default: return s }
    }
    private func rejected(_ k: String) -> Bool { memory.rejected[k] != nil }

    public func isKnown(_ w: String, _ l: Lang) -> Bool {
        let low = w.lowercased()
        if mine[low] != nil || (memory.words[low] ?? 0) >= 3 { return true }
        guard let c = lexicon(l).encode(low) else { return false }
        if lexicon(l).isValid(c) { return true }
        if low.contains("-") { let p = low.split(separator: "-"); return p.count > 1 && p.allSatisfy { isKnown(String($0), l) } }
        return false
    }
    private func pretty(_ i: Int, _ lex: Lexicon) -> String { lex.word(i, yo: true) }

    // MARK: слово закончено
    /// Вызывается перед вставкой пробела или знака. `before` — текст до курсора.
    public func commit(_ before: String, taps: [Tap]? = nil, keepLower: Bool = false) -> Edit? {
        guard !settings.paused else { return nil }
        let run = String(before.reversed().prefix { !$0.isWhitespace }.reversed())
        guard !run.isEmpty, run.count <= 40 else { return nil }
        let base = String(before.dropLast(run.count))
        guard !run.contains(where: { $0.isNumber || "@/_\\#$%&*+=<>|~^".contains($0) }) else { return nil }

        var fixes: [Fix] = [], keys: [String] = [], head = base, switchTo: Lang?
        let lead = String(run.prefix { !Corrector.isWordChar($0) })
        var core = String(run.dropFirst(lead.count))
        let original = core
        let ctx = Corrector.context(base)
        let glued = lead.isEmpty   // между словом и предыдущим только то, что в base

        // слово целиком в чёрном списке или недавно отменено
        let low0 = core.lowercased()
        let untouchable = black.contains(low0) || rejected(low0)

        if !untouchable, let full = expand[low0] {
            core = caseOf(core) == .cap ? Corrector.capitalized(full) : full; fixes.append(.shortcut); keys.append(low0)
        } else if !untouchable, let w = mine[low0] {
            if w != core, caseOf(core) == .lower { core = w; fixes.append(.myWord); keys.append(low0) }
        } else if !untouchable {
            if settings.layout, !Rules.chat.contains(low0), let (w, l) = fixLayout(core, ctx, taps) {
                core = w; switchTo = l; fixes.append(.layout); keys.append(low0)
            }
            guard core.allSatisfy(Corrector.isWordChar), core.first?.isLetter == true, core.last?.isLetter == true else { return nil }
            guard let l = Corrector.script(core) else { return nil }
            let lex = lexicon(l), c = caseOf(core)
            if c == .mixed { return nil }
            let acronym = l == .ru && Rules.acronyms.contains(core.lowercased())
            let prev = glued ? ctx.first.flatMap { $0.after == " " || $0.after.hasSuffix(", ") ? lex.find($0.word) : nil } : nil

            if acronym {
                if settings.names, c != .upper { core = core.uppercased(); fixes.append(.names); keys.append(low0) }
            } else {
                if fixes.isEmpty, c != .upper || core.count > 5 {
                    let foreign = c == .cap && settings.level != .bold && !Corrector.startsSentence(base + lead)   // незнакомое имя
                    if let (w, f) = foreign ? nil : fixSpelling(core, lex, prev: prev, taps: taps) { core = apply(c, w); fixes.append(f); keys.append(low0) }
                    else if settings.join, let (h, w) = fixJoin(base, core, ctx, lex), glued { head = h; core = w; fixes.append(.join); keys.append(low0) }
                }
                if c == .twoCaps, settings.twoCaps, isKnown(core, l) || !fixes.isEmpty { core = Corrector.capitalized(core.lowercased()); fixes.append(.twoCaps); keys.append(low0) }
                if settings.endings, l == .ru, glued, let w = fixEnding(core, Corrector.context(head), lex) { core = apply(c, w); fixes.append(.endings); keys.append(low0) }
                if settings.yo, l == .ru, !core.lowercased().contains("ё"), let i = lex.find(core), let p = lex.yoPosition(i), core.count > p {
                    var a = Array(core); a[p] = a[p].isUppercase ? "Ё" : "ё"; core = String(a); fixes.append(.yo); keys.append(low0)
                }
                if settings.names, core == core.lowercased(), let i = lex.find(core), lex.flags(i).contains(.proper), (memory.words[low0] ?? 0) < 6 {
                    core = Corrector.capitalized(core); fixes.append(.names); keys.append(low0)
                }
            }
        }

        // начало предложения
        if settings.sentence, !keepLower, core == core.lowercased(), Corrector.startsSentence(head + lead), !rejected("^" + low0), !untouchable, expand[low0] == nil || fixes.contains(.shortcut) {
            core = Corrector.capitalized(core); if core != original { fixes.append(.sentence); keys.append("^" + low0) }
        }
        let now = Corrector.context(head)
        // слово дважды
        if settings.doubles, glued, let p = now.first, p.after == " ", p.word.lowercased() == core.lowercased(), Rules.noRepeat.contains(core.lowercased()), !rejected("2" + low0) {
            core = p.word; head = String(head.dropLast(p.word.count + 1)); fixes.append(.doubles); keys.append("2" + low0)
        } else if glued {
            // предыдущее слово осталось с опечаткой: теперь известен контекст с обеих сторон
            if settings.typos, let p = now.first, p.after == " ", let w = fixPrevious(p.word, now.count > 1 && now[1].after == " " ? now[1].word : nil, core) {
                head = String(head.dropLast(p.word.count + 1)) + w + " "; fixes.append(.previous); keys.append(p.word.lowercased())
            }
            if settings.commas, let (h, k) = fixCommas(head, core.split(separator: " ").first.map(String.init) ?? core) { head = h; fixes.append(.commas); keys += k }
        }

        guard !fixes.isEmpty else { return nil }
        let after = head + lead + core
        guard after != before else { return nil }
        let a = Array(before), b = Array(after); var k = 0
        while k < min(a.count, b.count), a[k] == b[k] { k += 1 }
        return Edit(delete: a.count - k, insert: String(b[k...]), removed: String(a[k...]), fixes: fixes, shown: core, original: original, keys: keys, switchTo: switchTo)
    }

    // MARK: раскладка
    private func fixLayout(_ w: String, _ ctx: [(word: String, after: String)], _ taps: [Tap]?) -> (String, Lang)? {
        let letters = w.filter(\.isLetter)
        guard let from = Corrector.script(letters) else { return nil }
        let to = from.other, src = lexicon(from), dst = lexicon(to)
        let bare = w.trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!?"))
        if from == .en, bare.count > 1, bare == bare.uppercased() { return nil }
        var variants: [String] = []
        if let v = Keys.convert(w, to: to) { variants.append(v) }
        if bare != w, let v = Keys.convert(bare, to: to) { variants.append(v + w.dropFirst(bare.count)) }
        if let taps, taps.count == w.count, w == letters {
            let v = String(zip(taps, w).map { t, c in let k = Keys.nearest(t, to); return c.isUppercase ? Character(k.uppercased()) : k })
            if !variants.contains(v) { variants.append(v) }
        }
        let own: Double = {
            guard w == letters || w.contains("-") || w.contains("'") else { return isKnown(bare, from) ? (src.find(bare).map(src.zipf) ?? 2) : 0 }
            if mine[w.lowercased()] != nil || (memory.words[w.lowercased()] ?? 0) >= 3 { return 9 }
            return src.find(w).map(src.zipf) ?? ((src.encode(w).map(src.isValid) ?? false) ? 1.5 : 0)
        }()
        let near = ctx.first.flatMap { Corrector.script($0.word) }
        if letters.count == 1 {
            // одиночная буква: только если вокруг другой язык
            guard near == to, let v = variants.first(where: { $0.count == 1 }), let i = dst.find(v), dst.zipf(i) > 5.4, own < 5.4 else { return nil }
            return (v, to)
        }
        var best: (String, Double)?
        for v in variants {
            let body = v.trimmingCharacters(in: CharacterSet(charactersIn: ",.;:!?"))
            guard let i = dst.find(body) else { continue }
            let z = dst.zipf(i) + (near == to ? 0.8 : near == from ? -0.6 : 0)
            if z > best?.1 ?? 0 { best = (v, z) }
        }
        guard let (v, z) = best else { return nil }
        let short = letters.count <= 3
        let need = own == 0 ? (short ? 4.2 : 2.6) : max(short ? 5 : 4, own + (short ? 2.6 : 2.2))
        return z >= need ? (v, to) : nil
    }

    // MARK: опечатки
    struct Tuning { var lambda = 2.0, floor = 0.9, margin = 0.35, splitFloor = 3.4, swap = 1.4 }
    var tuning: Tuning {
        switch settings.level {
        case .careful: return Tuning(floor: 2.2, margin: 0.8, splitFloor: 4.2, swap: 2.2)
        case .balance: return Tuning(floor: 0.6, margin: 0.25, splitFloor: 3.4, swap: 1.3)
        case .bold: return Tuning(floor: -0.4, margin: 0.05, splitFloor: 3.0, swap: 0.8)
        }
    }
    private func maxCost(_ n: Int, _ touch: Bool) -> Float { n == 1 ? (touch ? 0.95 : 0) : n == 2 ? (touch ? 0.95 : 0) : n == 3 ? (touch ? 1.1 : 0.95) : n <= 5 ? 1.35 : n <= 8 ? 2.05 : 2.6 }

    private func candidates(_ code: [UInt8], _ lex: Lexicon, prev: Int?, taps: [Tap]?) -> [(id: Int, score: Double, cost: Float)] {
        let costs = KeyCosts(lex, taps: taps, typed: code.count), lam = tuning.lambda
        return lex.search(code, maxCost: maxCost(code.count, taps?.count == code.count), costs: costs).compactMap { m in
            let user = Double(memory.words[lex.word(m.id)] ?? 0)
            return (m.id, lex.score(m.id, after: prev) + min(0.8, user * 0.1) - Double(m.cost) * lam, m.cost)
        }.sorted { $0.1 > $1.1 }
    }

    private func fixSpelling(_ w: String, _ lex: Lexicon, prev: Int?, taps: [Tap]?) -> (String, Fix)? {
        let low = w.lowercased()
        if settings.typos {
            if lex.lang == .ru, let r = Rules.fixed[low] { return (r, r.contains(" ") ? .split : .typo) }
            if lex.lang == .en, let r = Rules.english[low] { return (r, .typo) }
        }
        guard let code = lex.encode(low) else { return nil }
        let t = tuning
        let single = code.count == 1 && lex.lang == .ru && !Rules.shortWords.contains(low)
        if isKnown(low, lex.lang) || single {
            // палец явно целился в другое, гораздо более частое слово: «ге» → «не», «вто» → «что»
            if settings.typos, let taps, taps.count == code.count, mine[low] == nil, (memory.words[low] ?? 0) < 3, !Rules.chat.contains(low) {
                let precise = zip(low, taps).allSatisfy { ch, tap in Keys.centers[lex.lang]?[ch].map { Keys.distance($0, tap, lex.lang) < 0.25 } ?? false }
                let own = single ? 1.5 : lex.find(code).map { lex.score($0, after: prev) } ?? 0.5
                if let b = candidates(code, lex, prev: prev, taps: taps).first(where: { $0.cost > 0 }), b.score > max(own, 1) + t.swap + (precise ? 1.5 : 0), code.count > 1 || Rules.shortWords.contains(lex.word(b.id)) { return (pretty(b.id, lex), .typo) }
            }
            // «Смело»: редкое слово рядом с очень частым
            guard settings.level == .bold, settings.typos, mine[low] == nil, (memory.words[low] ?? 0) < 3, code.count > 3 else { return nil }
            let own = lex.find(code).map { lex.score($0, after: prev) } ?? 0.5
            guard own < 2, let b = candidates(code, lex, prev: prev, taps: taps).first(where: { $0.cost > 0 }), b.cost <= 1, b.score > own + 1.2 else { return nil }
            return (pretty(b.id, lex), .typo)
        }
        if lex.lang == .ru, Rules.isRude(low) { return nil }
        if low.contains("-"), settings.typos {   // «по-прежнемк»: слово с дефисом ищем и целиком, и по частям
            let parts = low.split(separator: "-").map(String.init); var out: [String] = [], at = 0
            for p in parts {
                let own = taps.flatMap { $0.count == low.count ? Array($0[at..<(at + p.count)]) : nil }; at += p.count + 1
                if isKnown(p, lex.lang) { out.append(p) } else if let c = lex.encode(p), let b = candidates(c, lex, prev: nil, taps: own).first, b.score >= t.floor { out.append(pretty(b.id, lex)) } else { out = []; break }
            }
            if parts.count > 1, out.count == parts.count, out != parts { return (out.joined(separator: "-"), .typo) }
        }
        var typo: (String, Double)?
        if settings.typos {
            let cs = candidates(code, lex, prev: prev, taps: taps)
            if let b = cs.first, b.score >= t.floor {
                let second = cs.dropFirst().first?.score ?? -9
                if b.score - second >= t.margin || b.cost < 0.6 { typo = (pretty(b.id, lex), b.score) }
            }
        }
        if settings.split, let (s, v) = splitWord(code, lex, prev: prev), v > (typo?.1 ?? -9) { return (s, .split) }
        return typo.map { ($0.0, .typo) }
    }

    private func splitWord(_ code: [UInt8], _ lex: Lexicon, prev: Int?) -> (String, Double)? {
        guard code.count >= 4 else { return nil }
        var best: (Int, Int, Double)?
        for k in 1..<code.count {
            let l = Array(code[..<k]), r = Array(code[k...])
            guard let a = lex.find(l), let b = lex.find(r) else { continue }
            if l.count == 1, !(lex.lang == .ru ? Rules.shortWords.contains(lex.word(a)) : ["a", "i"].contains(lex.word(a))) { continue }
            if r.count == 1 { continue }
            let pair = lex.pairProbability(a, b)
            let za = lex.score(a, after: prev), zb = lex.score(b, after: a)
            guard pair != nil || (min(lex.zipf(a), lex.zipf(b)) > 4.6 && l.count > 2 && r.count > 2) else { continue }
            let s = (min(za, zb) + (za + zb) / 2) / 2 - (l.count == 1 || r.count <= 2 ? 1.0 : 0) - (pair == nil ? 0.8 : 0)
            if s > best?.2 ?? -9 { best = (a, b, s) }
        }
        guard let (a, b, s) = best, s >= tuning.splitFloor else { return nil }
        return (pretty(a, lex) + " " + pretty(b, lex), s - 2)
    }

    private func fixJoin(_ base: String, _ w: String, _ ctx: [(word: String, after: String)], _ lex: Lexicon) -> (String, String)? {
        guard let p = ctx.first, p.after == " ", Corrector.script(p.word) == lex.lang, w == w.lowercased(), let a = lex.encode(p.word), let b = lex.encode(w), a.count + b.count >= 5 else { return nil }
        guard let j = lex.find(a + b), lex.zipf(j) >= 3.3 else { return nil }
        let ia = lex.find(a), ib = lex.find(b)
        if let ia, let ib, lex.pairProbability(ia, ib) != nil { return nil }
        func odd(_ i: Int?, _ c: [UInt8]) -> Bool { i.map { lex.zipf($0) < 3 || c.count == 1 && !Rules.shortWords.contains(lex.word($0)) } ?? !lex.isValid(c) }
        guard odd(ib, b) || odd(ia, a), min(ia.map(lex.zipf) ?? 0, ib.map(lex.zipf) ?? 0) + 1 < lex.zipf(j) else { return nil }
        let s = pretty(j, lex)
        return (String(base.dropLast(p.word.count + 1)), p.word.first!.isUppercase ? Corrector.capitalized(s) : s)
    }

    // MARK: окончания
    private func fixEnding(_ w: String, _ ctx: [(word: String, after: String)], _ lex: Lexicon) -> String? {
        let low = w.lowercased()
        if let r = Rules.endings[low] { return r }
        guard let i = lex.find(low), let p = ctx.first, p.after == " " else { return nil }
        let pw = p.word.lowercased()
        if lex.flags(i).contains(.tsya), Rules.wantsInfinitive.contains(pw) || (pw == "не" && ctx.count > 1 && Rules.wantsInfinitive.contains(ctx[1].word.lowercased())) {
            let v = String(low.dropLast(3)) + "ться"
            if let j = lex.find(v), lex.flags(j).contains(.infinitive) { return pretty(j, lex) }
        }
        let past = lex.past(i); guard past != .none else { return nil }
        var want = Rules.pronounGender[pw]
        if want == nil, Rules.between.contains(pw), ctx.count > 1, ctx[1].after == " " { want = Rules.pronounGender[ctx[1].word.lowercased()] }
        guard let want, want != past else { return nil }
        let refl = low.hasSuffix("ся") || low.hasSuffix("сь")
        let stem = refl ? String(low.dropLast(2)) : low
        // основа мужского рода → все формы; проверяем по словарю
        var roots: [String] = []
        switch past {
        case .masc: roots = [stem]
        case .femn, .plural:
            let s = String(stem.dropLast()); roots = [s]
            if s.hasSuffix("шл") { roots.append(String(s.dropLast(2)) + "шел") }
            if s.hasSuffix("л") { roots.append(String(s.dropLast())) }
        case .none: break
        }
        var forms: [String] = []
        for r in roots {
            switch want {
            case .masc: forms.append(r + (refl ? "ся" : ""))
            default:
                let e = want == .femn ? "а" : "и", tail = refl ? "сь" : ""
                if r.hasSuffix("шел") || r.hasSuffix("шёл") { forms.append(String(r.dropLast(3)) + "шл" + e + tail) }
                forms.append(r + e + tail); forms.append(r + "л" + e + tail)
            }
        }
        for f in forms { if let j = lex.find(f), lex.past(j) == want || (lex.past(j) == .none && lex.flags(j).contains(.predicate)) { return pretty(j, lex) } }
        return nil
    }

    /// Незнакомое слово, которое сразу исправить не решились: пробуем ещё раз, зная следующее.
    private func fixPrevious(_ w: String, _ before: String?, _ next: String) -> String? {
        let low = w.lowercased(); guard low.count > 3, let l = Corrector.script(w), l == Corrector.script(next), !black.contains(low), !rejected(low), w == low else { return nil }
        let lex = lexicon(l); guard let code = lex.encode(low), !isKnown(low, l), !(l == .ru && Rules.isRude(low)), let n = lex.find(next) else { return nil }
        let t = tuning, base = lex.score(n, after: nil)
        let cs = candidates(code, lex, prev: before.flatMap { lex.find($0) }, taps: nil).prefix(24).map { ($0.id, $0.score + (lex.pairProbability($0.id, n) == nil ? 0 : min(1.6, max(0, lex.score(n, after: $0.id) - base)))) }.sorted { $0.1 > $1.1 }
        guard let b = cs.first, b.1 >= t.floor + 0.4, b.1 - (cs.dropFirst().first?.1 ?? -9) >= t.margin else { return nil }
        return pretty(b.0, lex)
    }

    // MARK: запятые
    private func kind(_ w: String) -> UInt32 { guard let i = ru.find(w) else { return 0 }; let f = ru.flags(i); return f.contains(.infinitive) ? 2 : f.contains(.predicate) || ru.past(i) != .none ? 1 : 0 }
    /// Запятая перед текущим словом, а если стало понятно только сейчас, то и перед предыдущим.
    private func fixCommas(_ head: String, _ word: String) -> (String, [String])? {
        guard head.hasSuffix(" "), Corrector.script(word) == .ru else { return nil }
        var h = head, keys: [String] = []
        func put(_ back: Int, _ a: Substring, _ b: Substring) {
            let k = "," + a.lowercased() + " " + b.lowercased(); guard !rejected(k) else { return }
            let i = h.index(h.endIndex, offsetBy: -back); guard i > h.startIndex, h[i] == " ", h[h.index(before: i)].isLetter else { return }
            h = h[..<i] + "," + h[i...]; keys.append(k)
        }
        /// «ну ты даёшь», «ты где»: модель тут ставит лишнее
        func allowed(_ t: [Commas.Token], _ i: Int) -> Bool {
            let a = t[i - 1].word.text.lowercased(), b = t[i].word.text.lowercased()
            return !(a == "ну" || (t[i - 1].gap == 2 && ["ты", "вы", "он", "она", "они", "я", "мы", "а", "и", "но"].contains(a) && Rules.questions.contains(b)))
        }
        if let commas {
            let t = Commas.tokens(head + word, kind), n = t.count - 1, lim: Float = settings.level == .careful ? 1.6 : settings.level == .balance ? 0.7 : 0.2
            if n >= 1, t[n].gap == 0 {
                if n >= 2, t[n - 1].gap == 0, commas.score(t, n - 1, look: true) > lim, allowed(t, n - 1) { put(t[n - 1].word.text.count + 2, t[n - 2].word.text, t[n - 1].word.text) }
                let u = keys.isEmpty ? t : Commas.tokens(h + word, kind)
                if commas.score(u, u.count - 1, look: false) > lim, allowed(u, u.count - 1) { put(1, u[u.count - 2].word.text, u[u.count - 1].word.text) }
            }
        }
        if keys.isEmpty, let p = Corrector.context(head).first, !rejected("," + p.word.lowercased() + " " + word.lowercased()), let r = fixComma(head, word.lowercased(), Corrector.context(head)) { h = r; keys.append("," + p.word.lowercased() + " " + word.lowercased()) }
        return keys.isEmpty ? nil : (h, keys)
    }
    private func fixComma(_ head: String, _ w: String, _ ctx: [(word: String, after: String)]) -> String? {
        guard let p = ctx.first, p.after == " ", head.hasSuffix(" ") else { return nil }
        let pw = p.word.lowercased().replacingOccurrences(of: "ё", with: "е")
        let t = Commas.tokens(head + w, kind), n = t.count - 1
        func insert(_ back: Int) -> String {   // запятая перед последними back символами
            let i = head.index(head.endIndex, offsetBy: -back); return head[..<i] + "," + head[i...]
        }
        if n == 1, t[1].gap == 0, let no = Rules.opener[pw], !no.contains(w) { return insert(1) }                                            // «слушай, ты где»
        if n == 1, t[1].gap == 0, ["нет", "извини", "прости", "привет"].contains(pw), ["я", "ты", "мы", "он", "она", "они", "это", "не"].contains(w) { return insert(1) }
        if n >= 2, Rules.calm.contains(pw), Rules.persons.contains(w) { return insert(1) }                                                     // «не переживай, всё получится»
        if n >= 2, t[n].gap == 0, t[n].word.kind == 1, t[n - 1].word.kind == 1, !Rules.auxiliary.contains(w), !Rules.auxiliary.contains(pw) {   // «если хочешь, приходи»
            var s = n - 1; while s > 0, t[s].gap == 0 { s -= 1 }
            let first = t[s].word.text.lowercased(), second = s + 1 < n ? t[s + 1].word.text.lowercased() : ""
            if ["если", "когда", "пока", "раз", "как"].contains(["и", "а", "но", "ну"].contains(first) ? second : first), n - s >= 2 { return insert(1) }
        }
        if w == "что" || w == "чтобы" {
            if w == "что", pw == "потому" {
                guard ctx.count > 1, ctx[1].after == " ", !Rules.noCommaBeforeBecause.contains(ctx[1].word.lowercased()) else { return nil }
                return insert(p.word.count + 2)
            }
            guard pw != "не", Rules.commaBeforeThat.contains(pw) || (ru.find(pw).map { ru.flags($0).contains(.predicate) } ?? false) else { return nil }
            if w == "чтобы", pw == "того" { return nil }
            return insert(1)
        }
        if Rules.which.contains(w) {
            if Rules.prepositions.contains(pw) {
                guard pw != "из", ctx.count > 1, ctx[1].after == " ", !["и", "а", "но", "или", "не"].contains(ctx[1].word.lowercased()) else { return nil }
                return insert(p.word.count + 2)
            }
            return ["и", "а", "но", "или", "не", "из"].contains(pw) ? nil : insert(1)
        }
        if let no = Rules.noCommaBefore[w] { return no.contains(pw) || Corrector.script(pw) != .ru ? nil : insert(1) }
        return nil
    }

    // MARK: подсказки
    public func suggest(_ before: String, lang: Lang, taps: [Tap]? = nil, keepLower: Bool = false, limit: Int = 3) -> Suggestions {
        var out = Suggestions()
        let typed = String(before.reversed().prefix(while: Corrector.isWordChar).reversed())
        out.typed = typed
        let head = String(before.dropLast(typed.count)), ctx = Corrector.context(head, 1)
        let l = Corrector.script(typed) ?? lang, lex = lexicon(l)
        let start = Corrector.startsSentence(head) && settings.sentence && !keepLower
        let prevWord = ctx.first.flatMap { ["", " ", ", "].contains($0.after) ? $0.word.lowercased() : nil }
        let prev = prevWord.flatMap(lex.find)
        func show(_ s: String, _ i: Int?) -> String {
            let proper = i.map { lex.flags($0).contains(.proper) } ?? false
            if typed.count > 1, typed == typed.uppercased(), typed != typed.lowercased() { return s.uppercased() }
            return typed.first?.isUppercase == true || (typed.isEmpty && start) || (proper && settings.names) ? Corrector.capitalized(s) : s
        }
        if typed.isEmpty {
            guard let prevWord else {
                if Corrector.startsSentence(head), before.isEmpty || before.last?.isWhitespace == true { out.items = (l == .ru ? ["привет", "я", "да"] : ["I", "the", "hello"]).map { .init(text: show($0, nil), fix: false) } }
                return out
            }
            guard before.last?.isWhitespace == true else { return out }
            var s: [(String, Double)] = []
            for (k, n) in memory.pairs where k.hasPrefix(prevWord + " ") && n > 1 { s.append((String(k.dropFirst(prevWord.count + 1)), 1 + Double(n))) }
            if let prev { var top: [(Int, Double)] = []
                lex.forEachPair(prev) { i, p in if top.count < 8 || p > top.last!.1 { top.append((i, p)); top.sort { $0.1 > $1.1 }; if top.count > 8 { top.removeLast() } } }
                s += top.map { (lex.word($0.0, yo: true), $0.1) } }
            var seen = Set<String>()
            for (w, _) in s.sorted(by: { $0.1 > $1.1 }) where seen.insert(w).inserted && out.items.count < limit { out.items.append(.init(text: show(w, lex.find(w)), fix: false)) }
            return out
        }
        guard typed.count <= 28 else { return out }
        // что произойдёт по пробелу
        if let e = commit(before, taps: taps, keepLower: keepLower), !e.fixes.allSatisfy({ [.commas, .doubles, .previous].contains($0) }), e.shown != typed { out.items.append(.init(text: e.shown, fix: true)) }
        guard let code = lex.encode(typed) else { return out }
        let r = lex.prefixRange(code)
        var pool: [Int: Double] = [:], mass = 0.0
        if !r.isEmpty {
            var top: [Int] = [], floor: UInt8 = 0
            for i in r {
                let f = lex.rawFreq(i); mass += Lexicon.pow[Int(f)]
                if top.count < 12 || f > floor { top.append(i); top.sort { lex.rawFreq($0) > lex.rawFreq($1) }; if top.count > 12 { top.removeLast() }; floor = lex.rawFreq(top.last!) }
            }
            if prev != nil { mass *= 1 - Lexicon.pairWeight }
            for i in top { pool[i] = lex.probability(i, after: prev) }
            if let prev { lex.forEachPair(prev, in: r) { i, p in mass += Lexicon.pairWeight * p; pool[i] = lex.probability(i, after: prev) } }
        }
        let low = typed.lowercased().replacingOccurrences(of: "ё", with: "е")
        var list = pool.map { (word: lex.word($0.key, yo: true), id: Optional($0.key), p: $0.value) }
        for (w, n) in memory.words where n > 1 && w.count > low.count && w.hasPrefix(low) {
            let boost = Double(n + 3 * (prevWord.flatMap { memory.pairs[$0 + " " + w] } ?? 0)) * 2e-5
            if let k = list.firstIndex(where: { $0.word == w }) { list[k].p += boost } else { list.append((w, lex.find(w), boost)) }
            mass += boost
        }
        for w in mine.values where w.count > low.count && w.lowercased().hasPrefix(low) { list.append((w, nil, 1e-4)); mass += 1e-4 }
        list.sort { $0.p > $1.p }
        if settings.hints, let b = list.first(where: { $0.word.count > low.count }), b.word.count - low.count >= 2, mass > 0, b.p / mass > (low.count == 1 ? 0.45 : 0.4), b.p > 3e-7 {
            out.ghost = String(show(b.word, b.id).dropFirst(low.count))
        }
        for c in list where out.items.count < limit {
            let s = show(c.word, c.id)
            if s != typed, !out.items.contains(where: { $0.text == s }), c.word.count > low.count { out.items.append(.init(text: s, fix: false)) }
        }
        return out
    }
}
