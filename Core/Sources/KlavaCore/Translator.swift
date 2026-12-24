import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Google Переводчик. Без ключа используется открытый адрес, которым пользуется веб-версия (неофициальный, может ограничивать частоту);
/// с ключом Google Cloud — официальный Translation API.
public enum Translator {
    public static let languages: [(code: String, name: String)] = [
        ("en", "Английский"), ("ru", "Русский"), ("uk", "Украинский"), ("kk", "Казахский"), ("be", "Белорусский"), ("uz", "Узбекский"), ("de", "Немецкий"), ("fr", "Французский"),
        ("es", "Испанский"), ("it", "Итальянский"), ("pt", "Португальский"), ("pl", "Польский"), ("tr", "Турецкий"), ("ka", "Грузинский"), ("hy", "Армянский"),
        ("zh-CN", "Китайский"), ("ja", "Японский"), ("ko", "Корейский"), ("ar", "Арабский"), ("hi", "Хинди"), ("he", "Иврит"), ("vi", "Вьетнамский"), ("th", "Тайский"),
    ]
    /// Русский текст переводим на выбранный язык, любой другой на русский.
    public static func target(for text: String, chosen: String) -> String {
        let ru = text.unicodeScalars.filter { (0x400...0x45F).contains($0.value) }.count, all = text.unicodeScalars.filter { $0.properties.isAlphabetic }.count
        return ru * 2 > all ? (chosen == "ru" ? "en" : chosen) : "ru"
    }
    public static func request(_ text: String, to: String, key: String = "") -> URLRequest {
        var c = URLComponents(string: key.isEmpty ? "https://translate.googleapis.com/translate_a/single" : "https://translation.googleapis.com/language/translate/v2")!
        c.queryItems = key.isEmpty ? [.init(name: "client", value: "gtx"), .init(name: "sl", value: "auto"), .init(name: "tl", value: to), .init(name: "dt", value: "t")] : nil
        var r = URLRequest(url: c.url!, timeoutInterval: 10); r.httpMethod = "POST"
        var ok = CharacterSet.alphanumerics; ok.insert(charactersIn: "-._~")
        let q = text.addingPercentEncoding(withAllowedCharacters: ok) ?? ""
        r.httpBody = Data((key.isEmpty ? "q=\(q)" : "q=\(q)&target=\(to)&format=text").utf8)
        r.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
        if !key.isEmpty { r.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key") }
        return r
    }
    public static func parse(_ d: Data) -> String? {
        guard let j = try? JSONSerialization.jsonObject(with: d) else { return nil }
        if let a = j as? [Any], let parts = a.first as? [Any] {
            let s = parts.compactMap { ($0 as? [Any])?.first as? String }.joined(); return s.isEmpty ? nil : s
        }
        let t = (((j as? [String: Any])?["data"] as? [String: Any])?["translations"] as? [[String: Any]])?.first?["translatedText"] as? String
        return t
    }
}
