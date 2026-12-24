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
    public init() {}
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
        Memory.bump(&words, w, limit: 4000)
        if let p = prev?.lowercased() { Memory.bump(&pairs, p + " " + w, limit: 6000) }
    }
    /// Человек настоял на своём написании: с этого раза слово его, и оно попадёт в подсказки.
    public mutating func accept(_ word: String) {
        let w = word.lowercased(); guard w.count > 1, w.count <= 28 else { return }
        if (words[w] ?? 0) < 3 { words[w] = 2; Memory.bump(&words, w, limit: 4000) }
    }
    public mutating func reject(_ keys: [String]) { for k in keys { Memory.bump(&rejected, k, limit: 2000) } }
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
