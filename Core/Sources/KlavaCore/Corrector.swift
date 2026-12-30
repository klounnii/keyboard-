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
    /// Эмодзи к слову и сколько букв он заменит.
    public var emoji: String?, drop = 0
    public init() {}
}

public final class Corrector {
    public let ru: Lexicon, en: Lexicon, commas: Commas?, tsya: Commas?, slang: Slang?
    public var settings: Settings { didSet { refresh() } }
    public var memory = Memory()
    private var expand: [String: String] = [:], mine: [String: String] = [:], black: Set<String> = []

    public init(ru: Lexicon, en: Lexicon, commas: Commas? = nil, tsya: Commas? = nil, slang: Slang? = nil, settings: Settings = Settings()) { self.slang = slang; self.ru = ru; self.en = en; self.commas = commas; self.tsya = tsya; self.settings = settings; refresh() }
    /// Прочитать модели заранее, чтобы первое слово не ждало диск. Безопасно в фоне.
    public func warm() { _ = KeyCosts(ru); _ = KeyCosts(en); commas?.touch(); tsya?.touch(); warmLetters() }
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
        if mine[low] != nil || (memory.words[low] ?? 0) >= 2 || l == .ru && slang?.contains(low) == true { return true }
        guard let c = lexicon(l).encode(low) else { return false }
        if lexicon(l).isValid(c) { return true }
        if low.contains("-") { let p = low.split(separator: "-"); return p.count > 1 && p.allSatisfy { isKnown(String($0), l) } }
        return false
    }
    private func common(_ low: String) -> Bool { Corrector.script(low).map { lexicon($0).find(low) != nil } ?? false }
    /// Слово, которое одной прошлой поправкой не заменить: обычное в языке (решает смысл фразы), редкое или другое окончание («делайлу» → «делайла»), пока поправляли мало.
    private func settled(_ low: String, _ f: (word: String, times: Int)) -> Bool {
        guard let l = Corrector.script(low), let c = lexicon(l).encode(low) else { return false }
        return lexicon(l).find(c) != nil || f.times < 2 && isKnown(low, l) || f.times < 3 && zip(low, f.word).prefix { $0 == $1 }.count >= max(low.count, f.word.count) - 2
    }
    func seams(_ lex: Lexicon) -> Seams { if let s = joints[lex.lang] { return s }; let s = Seams(lex); joints[lex.lang] = s; return s }
    private var joints: [Lang: Seams] = [:]
    private func pretty(_ i: Int, _ lex: Lexicon) -> String { lex.word(i, yo: true) }

    // MARK: слово закончено
    /// Вызывается перед вставкой пробела или знака. `before` — текст до курсора.
    public func commit(_ before: String, taps: [Tap]? = nil, keepLower: Bool = false) -> Edit? {
        settle(before, evaluate(before, taps: taps, keepLower: keepLower), taps)
    }
    /// Исправление принято: запоминаем, что понадобится, если его отменят или следующее слово изменит выбор.
    func settle(_ before: String, _ e: Edit?, _ taps: [Tap]?) -> Edit? {
        if !placing.isEmpty { placed = placing; placedNext = placingNext }
        again = again.compactMapValues { $0 > 1 ? $0 - 1 : nil }
        if !insisted.isEmpty { memory.accept(insisted); memory.reject([insisted]); again[insisted] = nil; insisted = "" }
        if let e, e.fixes.contains(where: Corrector.rewrites.contains) { changed.append((e.original.lowercased(), e.shown.lowercased())); if changed.count > 8 { changed.removeFirst() } }
        if !denied.isEmpty { memory.reject([denied]); denied = ""; doubt = nil } else if let d = doubt, !before.contains(d.head) { doubt = nil }
        glue = e.map { $0.fixes.contains(.join) && $0.shown.hasSuffix("-то") } == true ? e!.shown : ""
        trail = settings.paused ? nil : found.map { Trail(text: e.map { String(before.dropLast($0.delete)) + $0.insert } ?? before, shown: $0.shown, typed: $0.typed, near: $0.near, lang: $0.lang, items: $0.items) }
        if !settings.eco { if let taps { aim(before, e, taps) }; note(e.map { String(before.dropLast($0.delete)) + $0.insert } ?? before, typed: e?.original ?? String(before.reversed().prefix(while: Corrector.isWordChar).reversed())) }
        return e
    }
    /// Варианты только что законченного слова. Когда станет известно следующее, выбор можно пересмотреть.
    struct Trail { var text: String; var shown: String; var typed: String; var near: Near; var lang: Lang; var items: [(word: String, id: Int?, score: Double)] }
    private var trail: Trail?, found: Trail?
    /// Конец текста вместе с последней запятой, которую поставила клавиатура.
    private var placed = "", placing = "", placedNext = "", placingNext = ""
    /// Запятую от клавиатуры стёрли. Если то же слово набрали снова уже без неё, больше её между этими словами не ставим.
    private var doubt: (head: String, next: String)?, denied = ""
    // MARK: учимся на поправках
    /// Последние законченные слова: где стояло, что набрали и что получилось. stale — после этого человек начал его стирать.
    private struct Past { var head: String, typed: String, result: String, stale = false }
    private var past: [Past] = []
    private static func place(_ head: Substring) -> String { String(head.suffix(48)).lowercased().replacingOccurrences(of: ",", with: "").trimmingCharacters(in: .whitespaces) }
    /// Слово закончено, `text` — всё до курсора вместе с ним. typed — как его набрали пальцы. Если на этом месте только что стояло
    /// другое похожее слово и человек его стёр, это поправка: запоминаем её, а не опечатку.
    private func note(_ text: String, typed: String) {
        let word = String(text.reversed().prefix(while: Corrector.isWordChar).reversed()).lowercased(); guard word.count > 1 else { return }
        let head = Corrector.place(text.dropLast(word.count))
        if let i = past.lastIndex(where: { $0.stale && $0.head == head }) {
            let was = past[i].typed; past.removeSubrange(i...)
            if Corrector.alike(was, word), !word.hasPrefix(was), !was.hasPrefix(word) { memory.correct(was, to: word, real: common(was)) }   // «лол» → «лолик» — дописали, а не поправили
        }
        past.append(Past(head: head, typed: typed.lowercased(), result: word)); if past.count > 6 { past.removeFirst() }
    }
    /// Вместо набранного человек выбрал в полоске другое слово: если это не продолжение, а исправление, запоминаем.
    public func picked(_ word: String, insteadOf typed: String) {
        let a = typed.lowercased(), b = word.lowercased(); guard !settings.eco, !b.hasPrefix(a), !b.contains(" "), Corrector.alike(a, b) else { return }
        memory.correct(a, to: b, real: common(a))
    }
    /// Похожи ли слова настолько, что одно — опечатка в другом, а не другая мысль.
    static func alike(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b), n = max(x.count, y.count); guard min(x.count, y.count) > 1, abs(x.count - y.count) < 3 else { return false }
        let w = y.count + 1; var t = [Int](repeating: 0, count: w * (x.count + 1)); for j in 0...y.count { t[j] = j }
        for i in 1...x.count {
            let q = i * w, r = q - w; t[q] = i
            for j in 1...y.count {
                t[q + j] = min(t[r + j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1), t[r + j] + 1, t[q + j - 1] + 1)
                if i > 1, j > 1, x[i - 1] == y[j - 2], x[i - 2] == y[j - 1] { t[q + j] = min(t[q + j], t[r - w + j - 2] + 1) }
            }
        }
        return t[x.count * w + y.count] <= (n < 5 ? 1 : n < 9 ? 2 : 3)
    }
    /// Стёрли и слово перед запятой — значит, переписывают заново, и запятая ни при чём.
    public func erasing(_ before: String) {
        let low = before.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let i = past.lastIndex(where: { p in [p.result, p.typed].contains { low.hasSuffix($0) && Corrector.place(low.dropLast($0.count)) == p.head } }) { past[i].stale = true }
        for c in changed where low.hasSuffix(c.shown) && !(low.dropLast(c.shown.count).last?.isLetter ?? false) { again[c.typed] = 4 }
        if let d = doubt, before.hasSuffix(d.head) { doubt = nil }
        if !placed.isEmpty, before.hasSuffix(placed) { doubt = (String(placed.dropLast()), placedNext); placed = "" }
    }
    /// Последние замены слов. Если замену стёрли и набрали слово так же, как в первый раз, значит, так и надо: больше не трогаем.
    private var changed: [(typed: String, shown: String)] = [], again: [String: Int] = [:], insisted = ""
    public static let rewrites: Set<Fix> = [.typo, .split, .layout, .join, .endings, .myWord]
    /// «что-то», которое только что собрали мы сами.
    private var glue = ""

    /// Учимся, куда человек на самом деле целится: у каждого палец чуть смещён от центра клавиши.
    private func aim(_ before: String, _ e: Edit?, _ taps: [Tap]) {
        let typed = String(before.reversed().prefix(while: Corrector.isWordChar).reversed()).lowercased(), word = (e.map { $0.fixes == [.typo] || $0.fixes == [.typo, .yo] ? $0.shown : typed } ?? typed).lowercased()
        guard let l = Corrector.script(word), typed.count == taps.count, word.count == typed.count, word.count > 2, e == nil || e!.original.lowercased() == typed, isKnown(word, l) else { return }
        for (c, t) in zip(word, taps) { if let m = Keys.centers[l]?[c], Keys.distance(m, t, l) < 1.2 { memory.aimed(c, (t.x - m.x) * Float(l == .ru ? 11 : 10), t.y - m.y) } }
    }

    func evaluate(_ before: String, taps rawTaps: [Tap]?, keepLower: Bool) -> Edit? {
        found = nil; placing = ""; denied = ""; insisted = ""
        guard !settings.paused else { return nil }
        let taps = rawTaps.map { memory.straighten($0, Corrector.script(before.split(separator: " ").last.map(String.init) ?? "") ?? .ru) }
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
        if again[low0] != nil { insisted = low0 }
        let untouchable = black.contains(low0) || rejected(low0) || !insisted.isEmpty

        if !untouchable, let full = expand[low0] {
            core = caseOf(core) == .cap ? Corrector.capitalized(full) : full; fixes.append(.shortcut); keys.append(low0)
        } else if !untouchable, let w = mine[low0] {
            if w != core, caseOf(core) == .lower { core = w; fixes.append(.myWord); keys.append(low0) }
        } else if !untouchable, let f = memory.fix(low0), !settled(low0, f) {   // так человек уже поправлял сам
            core = apply(caseOf(core), f.word); fixes.append(.typo); keys.append(low0)
        } else if !untouchable {
            if settings.layout, !Rules.chat.contains(low0), let (w, l) = fixLayout(core, ctx, taps) {
                core = w; switchTo = l; fixes.append(.layout); keys.append(low0)
            }
            guard core.allSatisfy(Corrector.isWordChar), core.first?.isLetter == true, core.last?.isLetter == true else { return nil }
            guard let l = Corrector.script(core) else { return nil }
            let lex = lexicon(l), c = caseOf(core)
            if c == .mixed { return nil }
            let acronym = l == .ru && Rules.acronyms.contains(core.lowercased())
            let near = Corrector.near(base + lead, ctx, lex)

            if acronym {
                if settings.names, c != .upper { core = core.uppercased(); fixes.append(.names); keys.append(low0) }
            } else {
                if fixes.isEmpty, c != .upper || core.count > 5 {
                    let foreign = c == .cap && settings.level != .bold && !Corrector.startsSentence(base + lead)   // незнакомое имя
                    if settings.join, glued, ["небудь", "нибуть", "небуть", "нибуд", "нить"].contains(low0), let (h, w) = fixHyphen(base, "нибудь", ctx, lex) { head = h; core = w; fixes.append(.join); keys.append(low0) }
                    else if let (w, f) = foreign ? nil : fixSpelling(core, lex, near, taps: taps) { core = apply(c, w); fixes.append(f); keys.append(low0) }
                    else if settings.join, glued, let (h, w) = fixHyphen(base, core, ctx, lex) ?? fixJoin(base, core, ctx, lex) { head = h; core = w; fixes.append(.join); keys.append(low0) }
                }
                if c == .twoCaps, settings.twoCaps, isKnown(core, l) || !fixes.isEmpty { core = Corrector.capitalized(core.lowercased()); fixes.append(.twoCaps); keys.append(low0) }
                if settings.endings, l == .ru, glued, let w = fixEnding(core, Corrector.context(head), lex) ?? fixTsya(head, core, nil) { core = apply(c, w); fixes.append(.endings); keys.append(low0) }
                if settings.yo, l == .ru, !Rules.isRude(core.lowercased()), !core.lowercased().contains("ё"), let i = lex.find(core), let p = lex.yoPosition(i), core.count > p {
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
            if settings.join, let h = fixLateHyphen(head, now, core) { head = h; fixes.append(.join); keys.append((now.count > 1 ? now[1].word.lowercased() : "") + " то") }
            else if settings.join, let (h, k) = fixTogether(head, now, core) { head = h; fixes.append(.join); keys.append(k) }
            else if settings.endings, let p = now.first, p.after == " ", let w = fixTsya(String(head.dropLast(p.word.count + 1)), p.word, core) { head = String(head.dropLast(p.word.count + 1)) + apply(caseOf(p.word), w) + " "; fixes.append(.endings); keys.append(p.word.lowercased()) }
            else if settings.typos, let p = now.first, p.after == " " || p.after == ", " {
                if let t = trail, base == t.text + p.after, let w = rethink(t, core) { head = String(head.dropLast(t.shown.count + p.after.count)) + w + p.after; fixes.append(.previous); keys.append(t.typed) }
                else if p.after == " ", let w = fixPrevious(p.word, now.count > 1 && now[1].after == " " ? now[1].word : nil, core) { head = String(head.dropLast(p.word.count + 1)) + w + " "; fixes.append(.previous); keys.append(p.word.lowercased()) }
            }
            if settings.commas, let (h, k) = fixCommas(head, core.split(separator: " ").first.map(String.init) ?? core) { head = h; fixes.append(.commas); keys += k }
            if settings.commas, core.contains(" ") {   // слипшиеся слова разделили: запятая могла понадобиться и между ними
                var all = head
                for (i, w) in core.split(separator: " ").enumerated() {
                    if i > 0 { all += " "; if let (h, k) = fixCommas(all, String(w)) { all = h; keys += k; if !fixes.contains(.commas) { fixes.append(.commas) } } }
                    all += w
                }
                if !all.hasPrefix(head) { head = String(head.dropLast()) + ", " }
                core = String(all.dropFirst(head.count))
            }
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
            if mine[w.lowercased()] != nil || (memory.words[w.lowercased()] ?? 0) >= 2 { return 9 }
            return src.find(w).map(src.zipf) ?? ((src.encode(w).map(src.isValid) ?? false) ? 1.5 : from == .ru && slang?.contains(w.lowercased()) == true ? 1.5 : 0)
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
    /// Пороги подобраны klava-eval на отложенных диалогах. Всё в десятичных логарифмах вероятности.
    struct Tuning {
        var lambda = 2.7            // вес промаха пальцем против частоты слова
        var floor: Double           // насколько уверенным должно быть исправление незнакомого слова
        var margin: Double          // отрыв от второго варианта
        var splitFloor: Double
        var swap: Double            // насколько вероятнее должно быть другое слово, чтобы заменить знакомое
        var rethink: Double         // то же для пересмотра предыдущего слова по следующему
        var least = 2.0, chat = 2.0, hyphen = 0.5, long = 0.4, together = 1.2, apart = 0.7, tsya = 1.5, tsyaNext = 1.2
    }
    var tuning: Tuning {
        switch settings.level {
        case .careful: return Tuning(floor: 1, margin: 0.4, splitFloor: 3.6, swap: 2.2, rethink: 0.8)
        case .balance: return Tuning(floor: -0.2, margin: 0.1, splitFloor: 2.6, swap: 1.3, rethink: 0.1)
        case .bold: return Tuning(floor: -1, margin: 0, splitFloor: 2.2, swap: 0.9, rethink: 0.1)
        }
    }
    func maxCost(_ n: Int, _ touch: Bool) -> Float { 1.1 * (n == 1 ? (touch ? 0.95 : 0) : n == 2 ? (touch ? 0.95 : 0) : n == 3 ? (touch ? 1.1 : 0.95) : n <= 5 ? 1.35 : n <= 8 ? 2.05 : 2.6) }

    private typealias Candidate = (id: Int, score: Double, cost: Float)
    private func candidates(_ code: [UInt8], _ lex: Lexicon, _ near: Near, taps: [Tap]?) -> [Candidate] {
        let costs = KeyCosts(lex, taps: taps, typed: code.count), lam = tuning.lambda, chosen = memory.fixes.flatMap { f in f.isEmpty ? nil : f[String(code.map(lex.letter))].map { d in Dictionary(d.map { ($0.key.replacingOccurrences(of: "ё", with: "е"), $0.value) }, uniquingKeysWith: +) } }
        let trust = chosen == nil ? 0 : lex.find(code) == nil ? 0.75 : 0.3   // одно настоящее слово на другое меняем осторожно
        let before = near.b.flatMap { $0 < lex.count && !memory.pairs.isEmpty ? lex.word($0) + " " : nil }
        return lex.search(code, maxCost: maxCost(code.count, taps?.count == code.count), costs: costs).map { m -> Candidate in
            let w = memory.words.isEmpty && chosen == nil ? "" : lex.word(m.id), user = Double(memory.words[w] ?? 0), pair = before.map { Double(memory.pairs[$0 + w] ?? 0) } ?? 0
            return (m.id, lex.score(m.id, near) + Corrector.habit(user, pair) + (chosen?[w].map { min(2, Double($0)) * trust } ?? 0) - Double(m.cost) * lam, m.cost)
        }.sorted { $0.1 > $1.1 }
    }
    /// Свои слова и сочетания важнее чужих: чем чаще человек их пишет, тем охотнее к ним исправляем.
    static func habit(_ word: Double, _ pair: Double) -> Double { min(1.6, 0.75 * log10(1 + word)) + min(1.2, 0.8 * log10(1 + pair)) }
    /// Слова, которых нет в словаре, но которые человек пишет сам: имена, ники, сленг. Список собираем заново, только когда память изменилась.
    private var aliens: (key: String, words: [Lang: [(word: String, code: [UInt8])]]) = ("", [:]), codes: [String: [UInt8]] = [:]
    private func strange(_ lex: Lexicon) -> [(word: String, code: [UInt8])] {
        let key = "\(memory.words.count) \(mine.count) \(memory.recent?.last ?? "")"; if aliens.key == key { return aliens.words[lex.lang] ?? [] }
        if codes.count > 9000 { codes = [:] }; var r: [Lang: [(word: String, code: [UInt8])]] = [:]
        for w in Set(memory.words.keys).union(mine.keys) {
            guard let l = Corrector.script(w) else { continue }
            let c = codes[w] ?? { let x = w.count > 2 ? lexicon(l).encode(w) ?? [] : []; return x.isEmpty || lexicon(l).find(x) != nil ? [] : x }(); codes[w] = c
            if !c.isEmpty { r[l, default: []].append((w, c)) }
        }
        aliens = (key, r); return r[lex.lang] ?? []
    }
    /// Промах в своём слове.
    private func own(_ low: String, _ code: [UInt8], _ lex: Lexicon, _ prev: String?, taps: [Tap]?) -> (word: String, score: Double)? {
        guard code.count > 2 else { return nil }; let costs = KeyCosts(lex, taps: taps, typed: code.count), most = maxCost(code.count, taps?.count == code.count); var best: (String, Double)?
        for (w, c) in strange(lex) where abs(c.count - code.count) < 3 && c != code {
            let n = mine[w] != nil ? 20 : memory.words[w] ?? 0; guard n > 1, let cost = costs.distance(code, c, most: most) else { continue }
            let s = 2.3 + Corrector.habit(Double(n), Double(prev.flatMap { memory.pairs[$0 + " " + w] } ?? 0)) - Double(cost) * tuning.lambda
            if s > best?.1 ?? -9 { best = (w, s) }
        }
        return best.map { (mine[$0.0] ?? $0.0, $0.1) }
    }
    /// Номера двух слов перед курсором. Через точку и начало текста смотрим как на начало фразы.
    static func near(_ head: String, _ ctx: [(word: String, after: String)], _ lex: Lexicon) -> Near {
        func gap(_ s: String) -> Int { s == " " || s == ", " || s == "," ? 0 : s.contains(where: { ".!?…;:\n".contains($0) }) ? 1 : 2 }   // 0 рядом, 1 новая фраза, 2 непонятно
        guard let p = ctx.first else { return Near(head.allSatisfy { !$0.isLetter && !$0.isNumber } ? lex.start : nil) }
        switch gap(p.after) { case 1: return Near(lex.start); case 2: return Near(); default: break }
        guard let b = lex.find(p.word) else { return Near() }
        guard ctx.count > 1 else { return Near(b, ctx.count == 1 && head.filter({ $0.isLetter || $0 == "-" }).count == p.word.filter({ $0.isLetter || $0 == "-" }).count ? lex.start : nil) }
        switch gap(ctx[1].after) { case 0: return Near(b, lex.find(ctx[1].word)); case 1: return Near(b, lex.start); default: return Near(b) }
    }
    private func keep(_ low: String, _ shown: String, _ near: Near, _ lex: Lexicon, _ list: [Candidate], own: (id: Int?, score: Double)?) {
        var items = list.prefix(10).filter { !lex.flags($0.id).contains(.rude) || lex.word($0.id) == low }.map { (word: pretty($0.id, lex), id: Optional($0.id), score: $0.score) }
        if let own { items.removeAll { $0.id == own.id && own.id != nil }; items.append((low, own.id, own.score)) }
        found = Trail(text: "", shown: shown, typed: low, near: near, lang: lex.lang, items: items)
    }
    /// Следующее слово известно: не подходит ли к нему другой вариант предыдущего?
    private func rethink(_ t: Trail, _ next: String) -> String? {
        let lex = lexicon(t.lang), low = t.shown.lowercased(); guard t.lang == Corrector.script(next), let n = lex.find(next), !rejected(t.typed), !black.contains(t.typed) else { return nil }
        let l = t.items.map { ($0.word, $0.score + lex.score(n, Near($0.id, t.near.b)) ) }
        guard let b = l.max(by: { $0.1 < $1.1 }), let now = l.first(where: { $0.0 == low || $0.0.replacingOccurrences(of: "ё", with: "е") == low.replacingOccurrences(of: "ё", with: "е") }), b.0 != now.0, b.1 > now.1 + tuning.rethink else { return nil }
        return apply(caseOf(t.shown), b.0)
    }

    private func fixSpelling(_ w: String, _ lex: Lexicon, _ near: Near, taps: [Tap]?) -> (String, Fix)? {
        let low = w.lowercased()
        if settings.typos {
            if lex.lang == .ru, let r = Rules.fixed[low] { return (r, r.contains(" ") ? .split : .typo) }
            if lex.lang == .ru, let r = tsyaSpelling(low) { return (r, .endings) }
            if lex.lang == .en, let r = Rules.english[low] { return (r, .typo) }
        }
        guard let code = lex.encode(low), !Rules.isPlayful(low) else { return nil }
        /// Слипшиеся слова с опечатками. Одно слово с опечаткой выигрывает, если оно вероятнее.
        func unglued(_ typo: Double?) -> (String, Fix)? {
            guard settings.split, let u = unglue(code, lex, near, taps: taps, over: typo) else { return nil }
            if lex.lang == .ru, Rules.isRude(low), u.contains(where: { seams(lex).preps.contains($0) || seams(lex).negs.contains($0) || lex.len($0) == 1 && $0 != seams(lex).me }) { return nil }   // «заебал» — не «за ебал»
            found = nil; return (u.map { pretty($0, lex) }.joined(separator: " "), .split)
        }
        if lex.lang == .ru, Rules.isRude(low) { return isKnown(low, .ru) ? nil : unglued(nil) }   // сами ругательства не трогаем, только отделяем от соседей
        let t = tuning
        let single = code.count == 1 && lex.lang == .ru && !Rules.shortWords.contains(low)
        if isKnown(low, lex.lang) || single {
            if let i = lex.find(code), lex.flags(i).contains(.rude) { return nil }
            // палец явно целился в другое, гораздо более частое слово: «ге» → «не», «вто» → «что»
            if settings.typos, let taps, taps.count == code.count, mine[low] == nil, (memory.words[low] ?? 0) < 3 {
                let precise = zip(low, taps).allSatisfy { ch, tap in Keys.centers[lex.lang]?[ch].map { Keys.distance($0, tap, lex.lang) < 0.25 } ?? false }
                let id = lex.find(code), own = single ? 1.5 : id.map { lex.score($0, near) } ?? 0.5, need = max(own, t.least) + t.swap + (precise ? 1.5 : 0) + (Rules.chat.contains(low) ? t.chat : 0)
                let all = candidates(code, lex, near, taps: taps).filter { $0.cost > 0 && !lex.flags($0.id).contains(.rude) && (code.count > 1 || Rules.shortWords.contains(lex.word($0.id))) }
                if let b = all.first, b.score > need { let s = pretty(b.id, lex); keep(low, s, near, lex, all, own: (id, need)); return (s, .typo) }
                keep(low, low, near, lex, all, own: (id, need))
            }
            // «Смело»: редкое слово рядом с очень частым
            guard settings.level == .bold, settings.typos, mine[low] == nil, (memory.words[low] ?? 0) < 3, code.count > 3 else { return nil }
            let own = lex.find(code).map { lex.score($0, near) } ?? 0.5
            guard own < 2, let b = candidates(code, lex, near, taps: taps).first(where: { $0.cost > 0 && !lex.flags($0.id).contains(.rude) }), b.cost <= 1, b.score > own + 1.2 else { return nil }
            return (pretty(b.id, lex), .typo)
        }
        if low.contains("-"), settings.typos {   // «по-прежнемк»: слово с дефисом ищем и целиком, и по частям
            let parts = low.split(separator: "-").map(String.init); var out: [String] = [], at = 0
            for p in parts {
                let own = taps.flatMap { $0.count == low.count ? Array($0[at..<(at + p.count)]) : nil }; at += p.count + 1
                if isKnown(p, lex.lang) { out.append(p) } else if let c = lex.encode(p), let b = candidates(c, lex, Near(), taps: own).first, b.score >= t.floor { out.append(pretty(b.id, lex)) } else { out = []; break }
            }
            if parts.count > 1, out.count == parts.count, out != parts { return (out.joined(separator: "-"), .typo) }
        }
        var typo: (String, Double)?
        if settings.typos {
            let cs = candidates(code, lex, near, taps: taps)
            /// Ругательство вместо опечатки ставим, только если промах мал, а приличного похожего слова нет: «бялть».
            func meant(_ b: Candidate) -> Bool { !lex.flags(b.id).contains(.rude) || (memory.words[lex.word(b.id)] ?? 0) > 1 || code.count > 3 && b.cost <= 1.05 && b.score > (cs.first { !lex.flags($0.id).contains(.rude) }?.score ?? -9) + 1 }
            if let b = cs.first, b.score >= t.floor - (code.count > 7 ? 1.4 : 0), meant(b) {   // длинное слово случайно ни на что не похоже
                let second = cs.dropFirst().first?.score ?? -9
                if b.score - second >= t.margin || b.cost < 0.6 { typo = (pretty(b.id, lex), b.score) }
            }
            if let b = cs.first, !lex.flags(b.id).contains(.rude) { keep(low, typo?.0 ?? low, near, lex, cs, own: typo == nil ? (nil, max(t.floor, b.score) + 0.3) : nil) }
        }
        if settings.typos, let o = own(low, code, lex, near.b.flatMap { $0 < lex.count ? lex.word($0) : nil }, taps: taps), o.score >= t.floor + (code.count > 7 ? -0.6 : 0.6), o.score > (typo?.1 ?? -9) + 0.3 { typo = o; found = nil }
        if let u = unglued(typo?.1) { return u }
        if settings.split, let (s, v) = splitWord(code, lex, near), v > (typo?.1 ?? -9) { found = nil; return (s, .split) }
        return typo.map { ($0.0, .typo) }
    }

    /// Слипшиеся слова: «какдела», «чтоя», «приветкакдела».
    private func splitWord(_ code: [UInt8], _ lex: Lexicon, _ near: Near, deep: Bool = true) -> (String, Double)? {
        guard code.count >= 4 || !deep else { return nil }
        var best: (String, Double)?
        for k in 1..<max(2, code.count) where k < code.count {
            let l = Array(code[..<k]), r = Array(code[k...])
            guard let a = lex.find(l), l.count > 1 || (lex.lang == .ru ? Rules.shortWords.contains(lex.word(a)) : ["a", "i"].contains(lex.word(a))) else { continue }
            let za = lex.score(a, near)
            if let b = lex.find(r), r.count > 1 || (lex.lang == .ru && Rules.shortWords.contains(lex.word(b))) {
                guard seams(lex).fits(a, b, last: true, slip: false) else { continue }; let pair = lex.pairProbability(a, b), zb = lex.score(b, Near(a, near.b)), low = min(lex.zipf(a), lex.zipf(b)), left = lex.word(a)
                if pair == nil {   // пару ни разу не видели: верим длинным обычным словам и «не» с глаголом, но не «авто сервис»
                    let verb = left == "не" && r.count > 3 && (lex.flags(b).contains(.predicate) || lex.past(b) != .none)
                    guard verb || (l.count > 2 && r.count > 2 && low + Double(code.count - 7) * tuning.long > 4.6 && !Rules.prefixes.contains(left)) else { continue }
                }
                let s = (min(za, zb) + (za + zb) / 2) / 2 - (l.count == 1 || r.count == 2 ? 1.0 : r.count == 1 ? 1.4 : 0) - (pair == nil ? 0.8 : 0) + (pair == nil ? Double(max(0, code.count - 9)) * 0.15 : 0)
                if s > best?.1 ?? -9 { best = (pretty(a, lex) + " " + pretty(b, lex), s) }
            } else if deep, code.count >= 7, r.count >= 4, l.count > 1 || code.count >= 9, let (t, z) = splitWord(r, lex, Near(a, near.b), deep: false) {
                let s = min(za, z) - 0.6; if lex.zipf(a) > 4, s > best?.1 ?? -9 { best = (pretty(a, lex) + " " + t, s) }
            }
        }
        guard let b = best, !deep || b.1 >= tuning.splitFloor else { return nil }
        return (b.0, deep ? b.1 - 2 : b.1)
    }

    private func fixJoin(_ base: String, _ w: String, _ ctx: [(word: String, after: String)], _ lex: Lexicon) -> (String, String)? {
        if lex.lang == .ru, let p = ctx.first, p.after == " ", w == w.lowercased(), let j = Rules.always[p.word.lowercased() + " " + w] { return (String(base.dropLast(p.word.count + 1)), apply(caseOf(p.word), j)) }
        guard let p = ctx.first, p.after == " ", Corrector.script(p.word) == lex.lang, w == w.lowercased(), let a = lex.encode(p.word), let b = lex.encode(w), a.count + b.count >= 5 else { return nil }
        guard let j = lex.find(a + b), lex.zipf(j) >= 3.3 else { return nil }
        let ia = lex.find(a), ib = lex.find(b)
        if let ia, let ib, lex.pairProbability(ia, ib) != nil { return nil }
        func odd(_ i: Int?, _ c: [UInt8]) -> Bool { i.map { lex.zipf($0) < 3 || c.count == 1 && !Rules.shortWords.contains(lex.word($0)) } ?? !lex.isValid(c) }
        guard odd(ib, b) || odd(ia, a), min(ia.map(lex.zipf) ?? 0, ib.map(lex.zipf) ?? 0) + 1 < lex.zipf(j) else { return nil }
        let s = pretty(j, lex)
        return (String(base.dropLast(p.word.count + 1)), p.word.first!.isUppercase ? Corrector.capitalized(s) : s)
    }

    /// «кто нибудь» → «кто-нибудь», «из за» → «из-за». Где бывает и так и так («что то»), решает модель по словам вокруг.
    private func fixHyphen(_ base: String, _ w: String, _ ctx: [(word: String, after: String)], _ lex: Lexicon) -> (String, String)? {
        guard lex.lang == .ru, let p = ctx.first, p.after == " ", w == w.lowercased() else { return nil }
        let a = p.word.lowercased(); guard let j = lex.find(a + "-" + w), let ia = lex.find(a) else { return nil }
        let sure = ["нибудь", "либо"].contains(w) || a == "кое" || (a == "из" && ["за", "под"].contains(w)) || (w == "то" && !Rules.maybeTo.contains(a)) || (a == "все" && w == "таки")
            || (a == w && ["чуть", "еле", "едва"].contains(a)) || (a == "во" && w.hasSuffix("ых")) || (a == "по" && w.hasSuffix("ски"))
        if !sure {
            guard w == "то", !Corrector.comparing(a, Array(ctx.dropFirst())), let ib = lex.find(w) else { return nil }
            let n = Corrector.near(String(base.dropLast(p.word.count + 1)), Array(ctx.dropFirst()), lex)
            guard lex.score(j, n) > lex.score(ia, n) + lex.score(ib, Near(ia, n.b)) - 9 + tuning.hyphen else { return nil }
        }
        return (uncomma(String(base.dropLast(p.word.count + 1))), apply(caseOf(p.word), pretty(j, lex)))
    }

    /// «что то случилось»: пока не известно следующее слово, «что то» может быть и «что то же самое».
    private func fixLateHyphen(_ head: String, _ now: [(word: String, after: String)], _ next: String) -> String? {
        if !glue.isEmpty, next.lowercased() == "же", head.hasSuffix(" " + glue + " ") { return String(head.dropLast(4)) + " то " }   // «что то же самое»
        guard now.count > 1, now[0].word == "то", now[0].after == " ", now[1].after == " " else { return nil }
        let a = now[1].word, low = a.lowercased()
        guard Rules.maybeTo.contains(low), !Rules.afterTo.contains(next.lowercased()), !Corrector.comparing(low, Array(now.dropFirst(2))), low != "как" || next.lowercased() != "есть", !rejected(low + " то") else { return nil }
        return uncomma(String(head.dropLast(a.count + 4))) + a + "-то "
    }
    /// «сказать, что то» → «сказать что-то»: запятую перед «что» поставили мы, теперь она может быть лишней. Нужна ли она, заново решит модель.
    private func uncomma(_ h: String) -> String { !placed.isEmpty && h.hasSuffix(placed + " ") && settings.commas ? String(h.dropLast(2)) + " " : h }
    /// «по этому я не пришёл» → «поэтому», «сказала что бы» → «чтобы», «тоже самое» → «то же самое». Оба написания бывают, выбираем по словам с обеих сторон.
    private func fixTogether(_ head: String, _ now: [(word: String, after: String)], _ next: String) -> (String, String)? {
        guard let p = now.first, p.after == " ", p.word == p.word.lowercased(), let n = ru.find(next.lowercased()) else { return nil }
        func total(_ ids: [Int], _ near: Near) -> Double { var c = near, z = 0.0; for i in ids + [n] { z += ru.score(i, c) - 9; c = Near(i, c.b) }; return z }
        func decide(_ typed: String, _ other: String, _ rest: ArraySlice<(word: String, after: String)>) -> (String, String)? {
            let a = typed.split(separator: " ").compactMap { ru.find(String($0)) }, b = other.split(separator: " ").compactMap { ru.find(String($0)) }
            guard a.count + b.count == 3, !rejected(typed) else { return nil }
            let base = String(head.dropLast(typed.count + 1)), near = Corrector.near(base, Array(rest), ru)
            guard total(b, near) > total(a, near) + (b.count > 1 ? tuning.apart : other.contains("-") ? 0.2 : tuning.together) else { return nil }
            return (base + (now[a.count - 1].word.first!.isUppercase ? Corrector.capitalized(other) : other) + " ", typed)
        }
        if now.count > 1, now[1].after == " " { let t = now[1].word.lowercased() + " " + p.word; if let j = Rules.together[t] { return decide(t, j, now.dropFirst(2)) } }
        if let j = Rules.apart[p.word] { return decide(p.word, j, now.dropFirst()) }
        return nil
    }
    /// «лучше чем то», «больше чем то»
    private static func comparing(_ a: String, _ before: [(word: String, after: String)]) -> Bool {
        guard a == "чем", let w = before.first?.word.lowercased() else { return false }
        return w.hasSuffix("ше") || w.hasSuffix("ее") || w.hasSuffix("же") || w == "скорее"
    }

    // MARK: окончания
    /// «случаються», «указываеться», «выспатся»: такой формы вообще не бывает.
    private func tsyaSpelling(_ low: String) -> String? {
        let soft = low.hasSuffix("ться"); guard settings.endings, soft || low.hasSuffix("тся"), low.count > 5, mine[low] == nil, !isKnown(low, .ru) else { return nil }
        let other = soft ? String(low.dropLast(4)) + "тся" : String(low.dropLast(3)) + "ться"
        if let j = ru.find(other) { return pretty(j, ru) }
        return ["ються", "аеться", "яеться", "уеться", "юеться", "оватся", "еватся", "ыватся", "иватся"].contains(where: low.hasSuffix) ? other : nil
    }
    /// «мне нравиться» → «нравится», «он хорошо учиться» → «учится»: форму подсказывают слова вокруг. `next` — следующее слово, если оно уже известно.
    private func fixTsya(_ head: String, _ w: String, _ next: String?) -> String? {
        let low = w.lowercased(), soft = low.hasSuffix("ться"); guard let tsya, soft || low.hasSuffix("тся"), low.count > 5, mine[low] == nil, !rejected(low), !black.contains(low) else { return nil }
        let base = soft ? String(low.dropLast(4)) + "тся" : low, other = soft ? base : String(low.dropLast(3)) + "ться"
        guard kind(base) == 1, kind(base == low ? other : low) == 2, let j = ru.find(other) else { return nil }
        let t = Commas.tokens(head + w + (next.map { " " + $0 } ?? ""), kind), z = tsya.infinitive(t, t.count - (next == nil ? 1 : 2), base: base, look: next != nil)
        return (soft ? -z : z) > Float(next == nil ? tuning.tsya : tuning.tsyaNext) ? pretty(j, ru) : nil
    }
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
        let t = tuning, base = lex.score(n, Near())
        let cs = candidates(code, lex, Near(before.flatMap { lex.find($0) }), taps: nil).filter { !lex.flags($0.id).contains(.rude) }.prefix(24).map { ($0.id, $0.score + (lex.pairProbability($0.id, n) == nil ? 0 : min(1.6, max(0, lex.score(n, Near($0.id)) - base)))) }.sorted { $0.1 > $1.1 }
        guard let b = cs.first, b.1 >= t.floor + 0.4, b.1 - (cs.dropFirst().first?.1 ?? -9) >= t.margin else { return nil }
        return pretty(b.0, lex)
    }

    // MARK: запятые
    private func kind(_ w: String) -> UInt32 { guard let i = ru.find(w) else { return 0 }; let f = ru.flags(i); return f.contains(.infinitive) ? 2 : f.contains(.predicate) || ru.past(i) != .none ? 1 : 0 }
    /// Насколько модель должна быть уверена. Лишняя запятая раздражает сильнее пропущенной, поэтому без явного повода
    /// (союз справа или обращение в начале фразы) порог высокий: лишних втрое меньше, чем при одном низком пороге на всё.
    private func sureness(_ t: [Commas.Token], _ i: Int, look: Bool) -> Float {
        if settings.level == .bold { return 0.7 }
        let clear = t[i - 1].gap == 2 || Rules.joints.contains(t[i].word.text.lowercased()), extra: Float = settings.level == .careful ? 0.9 : 0
        return (clear ? 1.7 : look ? 2.8 : 3.6) + extra
    }
    /// Запятая перед текущим словом, а если стало понятно только сейчас, то и перед предыдущим.
    private func fixCommas(_ head: String, _ word: String) -> (String, [String])? {
        guard head.hasSuffix(" "), Corrector.script(word) == .ru else { return nil }
        var h = head, keys: [String] = []
        func put(_ back: Int, _ a: Substring, _ b: Substring) {
            let k = "," + a.lowercased() + " " + b.lowercased(); guard !rejected(k) else { return }
            let i = h.index(h.endIndex, offsetBy: -back)
            if let d = doubt, d.next == b.lowercased(), h[..<i].hasSuffix(d.head) { denied = k; return }   // эту запятую только что стёрли
            guard i > h.startIndex, h[i] == " ", h[h.index(before: i)].isLetter else { return }
            placing = String((h[..<i] + ",").suffix(24)); placingNext = b.lowercased(); h = h[..<i] + "," + h[i...]; keys.append(k)
        }
        /// «ну ты даёшь», «ты где»: модель тут ставит лишнее
        func allowed(_ t: [Commas.Token], _ i: Int) -> Bool {
            let a = t[i - 1].word.text.lowercased(), b = t[i].word.text.lowercased()
            return !(a == "ну" || (a == b && !["да", "нет", "стой", "тише", "привет", "пока"].contains(a)) || (t[i - 1].gap == 2 && a == "что" && b == "если") || (t[i - 1].gap == 2 && ["ты", "вы", "он", "она", "они", "я", "мы", "а", "и", "но"].contains(a) && Rules.questions.contains(b)))
        }
        if let commas {
            let t = Commas.tokens(head + word, kind), n = t.count - 1
            let to = word.lowercased() == "то" && n >= 1 && Rules.maybeTo.contains(t[n - 1].word.text.lowercased())   // «сказать что то»: подождём следующего слова
            if n >= 1, t[n].gap == 0, !to {
                if n >= 2, t[n - 1].gap == 0, !(t[n - 1].word.text.lowercased() == "или" && word.lowercased() == "нет"), commas.score(t, n - 1, look: true) > sureness(t, n - 1, look: true), allowed(t, n - 1) { put(t[n - 1].word.text.count + 2, t[n - 2].word.text, t[n - 1].word.text) }
                let u = keys.isEmpty ? t : Commas.tokens(h + word, kind)
                if word.lowercased() != "или", commas.score(u, u.count - 1, look: false) > sureness(u, u.count - 1, look: false), allowed(u, u.count - 1) { put(1, u[u.count - 2].word.text, u[u.count - 1].word.text) }
            }
        }
        if keys.isEmpty, denied.isEmpty, !(word.lowercased() == "то" && Rules.maybeTo.contains(Corrector.context(head).first?.word.lowercased() ?? "")), let p = Corrector.context(head).first, !rejected("," + p.word.lowercased() + " " + word.lowercased()), let r = fixComma(head, word.lowercased(), Corrector.context(head)) { h = r; keys.append("," + p.word.lowercased() + " " + word.lowercased()) }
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
        let head = String(before.dropLast(typed.count)), ctx = Corrector.context(head, 2)
        let l = Corrector.script(typed) ?? lang, lex = lexicon(l)
        let start = Corrector.startsSentence(head) && settings.sentence && !keepLower
        let prevWord = ctx.first.flatMap { ["", " ", ", "].contains($0.after) ? $0.word.lowercased() : nil }
        let near = Corrector.near(head, ctx, lex)
        func shy(_ i: Int) -> Bool { lex.flags(i).contains(.rude) && (memory.words[lex.word(i)] ?? 0) < 2 }   // грубое само не предлагаем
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
            var top: [(Int, Double)] = []
            lex.eachNext(near) { i, p in if top.count < 16 || p > top.last!.1 { top.append((i, p)); top.sort { $0.1 > $1.1 }; if top.count > 16 { top.removeLast() } } }
            s += Set(top.map(\.0)).filter { !shy($0) && lex.word($0).count > 0 }.map { (lex.word($0, yo: true), lex.probability($0, near)) }
            var seen = Set<String>()
            for (w, _) in s.sorted(by: { $0.1 > $1.1 }) where seen.insert(w).inserted && out.items.count < limit { out.items.append(.init(text: show(w, lex.find(w)), fix: false)) }
            return out
        }
        guard typed.count <= 28 else { return out }
        // что произойдёт по пробелу
        if let e = evaluate(before, taps: taps, keepLower: keepLower), !e.fixes.allSatisfy({ [.commas, .doubles, .previous].contains($0) }), e.shown != typed {
            out.items.append(.init(text: e.shown, fix: true))
            // опечатка: рядом с исправлением показываем, что ещё это могло быть
            if e.fixes.contains(.typo), let f = found, let best = f.items.map(\.score).max() {
                for x in f.items.sorted(by: { $0.score > $1.score }) where x.id != nil && x.score > best - 2.2 && out.items.count < limit {
                    let t = show(x.word, x.id); if t.lowercased() != typed.lowercased(), !out.items.contains(where: { $0.text.lowercased() == t.lowercased() }) { out.items.append(.init(text: t, fix: false)) }
                }
            }
        }
        guard let code = lex.encode(typed) else { return out }
        let r = lex.prefixRange(code)
        var pool: [Int: Double] = [:], mass = 0.0
        if !r.isEmpty {
            var top: [Int] = [], floor: UInt8 = 0
            for i in r {
                let f = lex.rawFreq(i); mass += Lexicon.pow[Int(f)]
                if top.count < 12 || f > floor { top.append(i); top.sort { lex.rawFreq($0) > lex.rawFreq($1) }; if top.count > 12 { top.removeLast() }; floor = lex.rawFreq(top.last!) }
            }
            mass *= lex.rest(near)
            for i in top where !shy(i) { pool[i] = lex.probability(i, near) }
            lex.eachNext(near, in: r) { i, p in mass += p; if p > 1e-6, pool[i] == nil, !shy(i) { pool[i] = lex.probability(i, near) } }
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
