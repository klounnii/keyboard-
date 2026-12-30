import Foundation
import KlavaCore
#if canImport(os)
import os
#endif

/// Общее хранилище приложения и клавиатуры. Набранный текст остаётся на устройстве; в сеть ходит только переводчик, когда его открыли.
enum Store {
    /// Журнал для сквозного теста, только в отладочной сборке. Набранного текста в нём нет.
    static func probe(_ s: String) {
        #if DEBUG && canImport(os)
        Logger(subsystem: "com.klava.probe", category: "k").notice("KLAVA-PROBE \(s, privacy: .public)")
        #endif
    }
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

    /// Когда в приложении нажали «Забыть всё»: клавиатура сверяется и тоже забывает.
    static var wiped: Double {
        get { max(shared?.double(forKey: "wiped") ?? 0, UserDefaults.standard.double(forKey: "wiped")) }
        set { shared?.set(newValue, forKey: "wiped"); UserDefaults.standard.set(newValue, forKey: "wiped") }
    }

    /// Последний сбой приложения или клавиатуры. Лежит на телефоне, пока его не отправят вручную.
    static var crash: String? {
        get { shared?.string(forKey: "crash") ?? UserDefaults.standard.string(forKey: "crash") }
        set { shared?.set(newValue, forKey: "crash"); UserDefaults.standard.set(newValue, forKey: "crash") }
    }
    static func watchExceptions() {
        NSSetUncaughtExceptionHandler { e in Store.crash = "\(Bundle.main.bundleIdentifier ?? "")\n\(e.name.rawValue): \(e.reason ?? "")\n" + e.callStackSymbols.joined(separator: "\n") }
    }

    private static func resource(_ name: String) -> [String] {
        [Bundle.main.bundleURL.appendingPathComponent(name), Bundle.main.builtInPlugInsURL?.appendingPathComponent("KlavaKeyboard.appex/\(name)")].compactMap { $0?.path }
    }
    static func dictionary(_ l: Lang) -> Lexicon? { for p in resource(l.rawValue + ".klx") { if let x = Lexicon(path: p, lang: l, grams: String(p.dropLast(3)) + "grams") { return x } }; return nil }
    static func emoji() -> [UInt8]? { for p in resource("emoji.txt") { if let x = FileManager.default.contents(atPath: p) { return [UInt8](x) } }; return nil }
    static func hints() -> Hints? { for p in resource("hints.txt") { if let x = Hints(path: p) { return x } }; return nil }
    static func mood() -> Mood? { for p in resource("emoji.bin") { if let x = Mood(path: p) { return x } }; return nil }
    static func slang() -> Slang? { for p in resource("slang.bin") { if let x = Slang(path: p) { return x } }; return nil }
    static func commas(_ name: String = "commas.bin") -> Commas? { for p in resource(name) { if let x = Commas(path: p) { return x } }; return nil }
}
