import Foundation
import KlavaCore

/// Общее хранилище приложения и клавиатуры. Набранный текст остаётся на устройстве; в сеть ходит только переводчик, когда его открыли.
enum Store {
    /// Подписыватели (AltStore, Sideloadly) меняют имя группы, поэтому берём его из подписи.
    static let group: String? = {
        var ids: [String] = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []
        if let u = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let d = try? Data(contentsOf: u),
           let a = d.range(of: Data("<?xml".utf8)), let b = d.range(of: Data("</plist>".utf8)), a.lowerBound < b.upperBound,
           let p = try? PropertyListSerialization.propertyList(from: d[a.lowerBound..<b.upperBound], format: nil) as? [String: Any],
           let e = p["Entitlements"] as? [String: Any], let g = e["com.apple.security.application-groups"] as? [String] {
            ids += g.filter { $0.contains("klava") } + g.filter { !$0.contains("klava") }
        }
        ids.append("group.com.klava.keys")
        return ids.first { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil }
    }()
    static let shared: UserDefaults? = group.flatMap { UserDefaults(suiteName: $0) }
    static var folder: URL { group.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) } ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }
    static var linked: Bool { shared != nil }

    /// Настройки есть в двух местах (общая папка и сама клавиатура); побеждают более свежие.
    static func settings() -> Settings {
        [shared, .standard].compactMap { $0?.data(forKey: "settings") }.map(Settings.init(json:)).max { $0.modified < $1.modified } ?? Settings()
    }
    static func save(_ s: Settings) {
        var s = s; s.modified = Date().timeIntervalSince1970
        shared?.set(s.json, forKey: "settings"); UserDefaults.standard.set(s.json, forKey: "settings")
    }
    static func load<T: Decodable>(_ key: String, _ empty: T) -> T {
        for d in [shared, .standard] { if let x = d?.data(forKey: key), let v = try? JSONDecoder().decode(T.self, from: x) { return v } }
        return empty
    }
    static func save<T: Encodable>(_ v: T, _ key: String) {
        guard let d = try? JSONEncoder().encode(v) else { return }
        (shared ?? .standard).set(d, forKey: key)
        if shared != nil { UserDefaults.standard.set(d, forKey: key) }
    }

    static func dictionary(_ l: Lang) -> Lexicon? {
        let name = l.rawValue
        let places = [Bundle.main.url(forResource: name, withExtension: "klx"),
                      Bundle.main.builtInPlugInsURL?.appendingPathComponent("KlavaKeyboard.appex/\(name).klx")]
        for case let u? in places { if let x = Lexicon(path: u.path, lang: l) { return x } }
        return nil
    }
}
