import Foundation

public struct Shortcut: Codable, Equatable, Identifiable, Sendable {
    public var short, full: String
    public var id: String { short }
    public init(_ s: String, _ f: String) { short = s; full = f }
}

public struct Settings: Codable, Equatable, Sendable {
    public enum Level: String, Codable, CaseIterable, Sendable { case careful, balance, bold }
    public enum Effect: String, Codable, CaseIterable, Sendable { case glint, ghost, wave, glow, sparks, none }
    public enum Theme: String, Codable, CaseIterable, Sendable { case system, dark, light }

    public var level = Level.balance
    public var hints = true, paused = false
    // что исправлять
    public var typos = true, layout = true, split = true, join = true
    // знаки и заглавные
    public var names = true, sentence = false, twoCaps = true, commas = true, endings = true, yo = true, doubles = true
    /// Два быстрых пробела превращаются в точку. По умолчанию выключено: точки появлялись от случайного второго касания.
    public var dotSpace = false
    // мои слова
    public var myWords: [String] = [], blacklist: [String] = [], shortcuts: [Shortcut] = [], readyShortcuts = false
    // отмена
    public var undoShift = true, undoBackspace = true
    // анимация исправления
    public var effect = Effect.glow, hue = 0.6, saturation = 0.0, spread = 0.5, speed = 0.8, glowSize = 0.5
    // звук и отклик
    public var keySound = true, fixSound = false, soundPreset = "apple", volume = 0.6, pitch = 0.5, length = 1.0, liveliness = 0.3, lowSpace = true, haptics = false
    public var customSound: String? = nil
    // вид
    public var theme = Theme.system, eco = false, popups = true, globeKey = false
    // переводчик
    public var translator = true, translateTo = "en", googleKey = ""
    /// Кнопка «Вставить» над клавишами, когда что-то скопировано.
    public var clipboard = true
    /// Эмодзи к слову в полоске: «кинжал» → 🗡️.
    public var emojiHints = true
    public var modified = 0.0
    /// Версия настроек: со второй клавиатура по умолчанию пишет с маленькой буквы.
    public var version = 2

    public init() {}

    /// Незнакомые и отсутствующие поля не ломают старые настройки.
    public init(json: Data) {
        self.init()
        guard let base = try? JSONSerialization.jsonObject(with: JSONEncoder().encode(self)) as? [String: Any],
              var mine = try? JSONSerialization.jsonObject(with: json) as? [String: Any] else { return }
        if (mine["version"] as? Int ?? 1) < 2 { mine["sentence"] = false; mine["version"] = 2 }
        func decode(_ d: [String: Any]) -> Settings? {
            (try? JSONSerialization.data(withJSONObject: d)).flatMap { try? JSONDecoder().decode(Settings.self, from: $0) }
        }
        if let s = decode(base.merging(mine) { $1 }) { self = s; return }
        var good = base
        for (k, v) in mine { var t = good; t[k] = v; if decode(t) != nil { good = t } }
        if let s = decode(good) { self = s }
    }
    public var json: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    public static let ready: [Shortcut] = [
        ("спс", "спасибо"), ("пж", "пожалуйста"), ("плз", "пожалуйста"), ("мб", "может быть"), ("оч", "очень"), ("хз", "не знаю"), ("нзч", "не за что"),
        ("щас", "сейчас"), ("ща", "сейчас"), ("чо", "что"), ("че", "что"), ("кст", "кстати"), ("тк", "так как"), ("тд", "так далее"), ("тп", "тому подобное"),
        ("др", "день рождения"), ("сдр", "с днём рождения"), ("дз", "домашнее задание"), ("мск", "Москва"), ("спб", "Санкт-Петербург"), ("инет", "интернет"),
        ("норм", "нормально"), ("ок", "хорошо"), ("прив", "привет"), ("дв", "добрый вечер"), ("дд", "добрый день"), ("ду", "доброе утро"), ("сн", "спокойной ночи"),
        ("кд", "как дела"), ("чд", "что делаешь"), ("нп", "например"), ("тел", "телефон"), ("комп", "компьютер"), ("скок", "сколько"), ("ваще", "вообще"), ("кароч", "короче"),
    ].map { Shortcut($0.0, $0.1) }
}

/// То, чему клавиатура учится на устройстве.
public struct Memory: Codable, Equatable, Sendable {
    public var words: [String: Int] = [:], pairs: [String: Int] = [:], rejected: [String: Int] = [:]
    /// Среднее смещение пальца от центра клавиши, в ширинах и высотах клавиши: [сколько раз, x, y]. Ключ «*» для всех букв сразу.
    public var aim: [String: [Float]]?
    /// Поправки самого человека: опечатка → на что он её переделал и сколько раз.
    public var fixes: [String: [String: Int]]?
    /// Недавние слова по порядку. Когда память полна, забываем старое и редкое, а не то, что человек начал писать на днях.
    public var recent: [String]?
    public init() {}
    private mutating func tidy() {
        guard words.count > 4000 || pairs.count > 8000 else { return }; let fresh = Set(recent ?? [])
        if words.count > 4000 { words = Memory.keep(words, 3000) { fresh.contains($0) } }
        if pairs.count > 8000 { pairs = Memory.keep(pairs, 6000) { k in k.split(separator: " ").last.map { fresh.contains(String($0)) } ?? false } }
    }
    /// Оставить n самых нужных: чем чаще, тем нужнее, свежее важнее редкого старого.
    private static func keep(_ d: [String: Int], _ n: Int, _ fresh: (String) -> Bool) -> [String: Int] {
        let r = d.map { (key: $0.key, value: $0.value, rank: $0.value + (fresh($0.key) ? 3 : 0)) }.sorted { ($0.rank, $1.key) > ($1.rank, $0.key) }.prefix(n)
        return Dictionary(uniqueKeysWithValues: r.map { ($0.key, $0.value) })
    }
    /// real — набранное само по себе обычное слово: его не забываем, просто знаем, что эти два человек путает.
    /// Человек сам поправил слово. С этого раза поправляем так же, а опечатку больше не считаем его словом.
    public mutating func correct(_ typed: String, to right: String, real: Bool = false) {
        let a = typed.lowercased(), b = right.lowercased(); guard a != b, a.count > 1, a.count <= 28, b.count <= 28 else { return }
        var f = fixes ?? [:]; f[a, default: [:]][b, default: 0] += 1
        if f.count > 1500 { let keep = f.sorted { $0.value.values.reduce(0, +) > $1.value.values.reduce(0, +) }.prefix(1000); f = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) }); f[a] = [b: 1] }
        fixes = f; if !real { rejected[a] = nil; unlearn(a) }; if (fixes?[b]?[a] ?? 0) > 0 { fixes?[b] = nil }   // передумал: старая поправка была наоборот
    }
    /// На что человек обычно переделывает это слово.
    public func fix(_ typed: String) -> (word: String, times: Int)? { fixes?[typed]?.max { ($0.value, $1.key) < ($1.value, $0.key) }.map { ($0.key, $0.value) } }
    /// Слово стёрли и заменили другим: значит, запомнили его зря.
    mutating func unlearn(_ w: String) {
        if let n = words[w] { words[w] = n > 4 ? n - 1 : nil }
        for k in pairs.keys where k.hasSuffix(" " + w) && (pairs[k] ?? 0) < 3 { pairs[k] = nil }
    }
    mutating func aimed(_ c: Character, _ dx: Float, _ dy: Float) {
        var a = aim ?? [:]
        for k in ["*", String(c)] { var v = a[k] ?? [0, 0, 0]; guard v.count == 3 else { continue }; let n = min(v[0] + 1, k == "*" ? 2000 : 150); v = [n, v[1] + (dx - v[1]) / n, v[2] + (dy - v[2]) / n]; a[k] = v }
        aim = a
    }
    /// Касания с поправкой на то, как этот человек попадает по клавишам.
    func straighten(_ taps: [Tap], _ l: Lang) -> [Tap] {
        guard let aim, let g = aim["*"], g.count == 3, g[0] > 60 else { return taps }
        return taps.map { t in
            guard t.x <= 1 else { return t }
            let v = aim[String(Keys.nearest(t, l))] ?? [0, 0, 0], k = v[0] / (v[0] + 30), w: Float = l == .ru ? 11 : 10
            return Tap(x: t.x - (g[1] * (1 - k) + v[1] * k) / w, y: t.y - (g[2] * (1 - k) + v[2] * k))
        }
    }
    static func bump(_ d: inout [String: Int], _ k: String, limit: Int) {
        d[k, default: 0] += 1
        if d.count > limit { d = d.filter { $0.value > 1 }; if d.count > limit { d = Dictionary(uniqueKeysWithValues: d.sorted { $0.value > $1.value }.prefix(limit / 2).map { ($0.key, $0.value) }) } }
    }
    public mutating func learn(word: String, after prev: String?) {
        let w = word.lowercased(); guard w.count <= 28 else { return }
        words[w, default: 0] += 1; if let p = prev?.lowercased() { pairs[p + " " + w, default: 0] += 1 }
        remember(w); tidy()
    }
    /// Человек настоял на своём написании: с этого раза слово его, и оно попадёт в подсказки.
    public mutating func accept(_ word: String) {
        let w = word.lowercased(); guard w.count > 1, w.count <= 28 else { return }
        if (words[w] ?? 0) < 3 { words[w] = 3; remember(w); tidy() }
    }
    private mutating func remember(_ w: String) { var r = recent ?? []; if r.last != w { r.append(w) }; if r.count > 900 { r.removeFirst(300) }; recent = r }
    public mutating func reject(_ keys: [String]) { for k in keys { Memory.bump(&rejected, k, limit: 2000); fixes?[k] = nil } }
}

public struct Stats: Codable, Equatable, Sendable {
    public struct Day: Codable, Equatable, Sendable { public var fixes = 0, saved = 0, hints = 0, undone = 0, words = 0; public init() {} }
    public var days: [String: Day] = [:]
    public init() {}
    public static func key(_ d: Date = Date()) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    public mutating func add(_ f: (inout Day) -> Void) {
        f(&days[Stats.key(), default: Day()])
        if days.count > 120, let old = days.keys.min() { days[old] = nil }
    }
    public var total: Day { days.values.reduce(into: Day()) { $0.fixes += $1.fixes; $0.saved += $1.saved; $0.hints += $1.hints; $0.undone += $1.undone; $0.words += $1.words } }
    /// Доля исправлений, которые не отменили.
    public var accuracy: Int { let t = total; return t.fixes == 0 ? 100 : max(0, 100 - 100 * t.undone / t.fixes) }
}
