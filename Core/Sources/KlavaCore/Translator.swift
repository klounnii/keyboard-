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
    /// Запросы по очереди: если первый адрес не ответил или вернул проверку «я не робот», пробуем следующий.
    public static func requests(_ text: String, to: String, key: String = "") -> [URLRequest] {
        var ok = CharacterSet.alphanumerics; ok.insert(charactersIn: "-._~")
        let q = text.addingPercentEncoding(withAllowedCharacters: ok) ?? ""
        func post(_ url: String, _ body: String) -> URLRequest {
            var r = URLRequest(url: URL(string: url)!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6); r.httpMethod = "POST"
            r.httpBody = Data(body.utf8); r.setValue("application/x-www-form-urlencoded;charset=UTF-8", forHTTPHeaderField: "Content-Type")
            return r
        }
        var out: [URLRequest] = []
        if !key.isEmpty {
            var r = post("https://translation.googleapis.com/language/translate/v2", "q=\(q)&target=\(to)&format=text")
            r.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key"); out.append(r)
        }
        out.append(post("https://translate.googleapis.com/translate_a/t?client=gtx&sl=auto&tl=\(to)", "q=\(q)"))
        out.append(post("https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=\(to)&dt=t", "q=\(q)"))
        out.append(post("https://clients5.google.com/translate_a/t?client=dict-chrome-ex&sl=auto&tl=\(to)", "q=\(q)"))
        return out
    }
    /// Понимает все форматы ответа: `[["Hi","ru"]]`, `["Hi"]`, `[[["Hi","привет"],…],…]` и официальный.
    public static func parse(_ d: Data) -> String? {
        guard let j = try? JSONSerialization.jsonObject(with: d) else { return nil }
        var s: String?
        if let a = j as? [Any], let f = a.first {
            if let t = f as? String { s = t } else if let p = f as? [Any] { s = p.first as? String ?? p.compactMap { ($0 as? [Any])?.first as? String }.joined() }
        } else { s = (((j as? [String: Any])?["data"] as? [String: Any])?["translations"] as? [[String: Any]])?.first?["translatedText"] as? String }
        return s?.isEmpty == false ? s : nil
    }
}
