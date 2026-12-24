import XCTest
@testable import KlavaCore

final class CorrectorTests: XCTestCase {
    static let res = ProcessInfo.processInfo.environment["KLAVA_RES"] ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Resources").standardized.path
    static let ru = Lexicon(path: res + "/ru.klx", lang: .ru)!, en = Lexicon(path: res + "/en.klx", lang: .en)!
    var c: Corrector!
    override func setUp() { c = Corrector(ru: Self.ru, en: Self.en) }

    /// Печатает текст посимвольно, как это делает клавиатура.
    func type(_ s: String) -> String {
        var t = ""
        for ch in s {
            if " .,!?\n".contains(ch), !t.hasSuffix(" "), let e = c.commit(t) {
                XCTAssertTrue(t.hasSuffix(e.removed)); XCTAssertEqual(e.removed.count, e.delete)
                t = String(t.dropLast(e.delete)) + e.insert
            }
            t.append(ch)
        }
        return t
    }
    func check(_ a: String, _ b: String, line: UInt = #line) { XCTAssertEqual(type(a + " "), b + " ", line: line) }

    func testLayout() {
        check("ghbdtn", "Привет"); check("ghbdtn rfr ltkf", "Привет как дела"); check("Привет как ltkf", "Привет как дела")
        check("руддщ", "Hello"); check("hf,jnf", "Работа"); check("я d vjcrdt", "Я в Москве")
        check("смотрю youtube", "Смотрю youtube"); check("ок google", "Ок google"); check("hello how are you", "Hello how are you")
    }
    func testLayoutByTouch() {
        // слово «привет» вслепую на английской раскладке айфона: берём координаты русских клавиш
        let taps = "привет".map { Keys.centers[.ru]![$0]! }
        let typed = String(taps.map { Keys.nearest($0, .en) })
        XCTAssertNotEqual(typed, "ghbdtn")
        XCTAssertEqual(c.commit("ну " + typed, taps: taps)?.shown, "привет")
    }
    func testTypos() {
        check("прмвет", "Привет"); check("я думаб", "Я думаю"); check("завтар приду", "Завтра приду"); check("зделать", "Сделать")
        check("это прекрассно", "Это прекрасно"); check("поехалиии", "Поехали"); check("helllo wrold", "Hello world"); check("i dont know", "I don't know")
        check("спосибо большое", "Спасибо большое"); check("вообщем", "В общем")
    }
    func testSpaces() {
        check("привет какдела", "Привет как дела"); check("незнаю", "Не знаю"); check("я при вет", "Я привет"); check("спокойнойночи", "Спокойной ночи")
    }
    func testPunctuation() {
        check("думаю что успею", "Думаю, что успею"); check("хочу но не могу", "Хочу, но не могу"); check("дом в котором я живу", "Дом, в котором я живу")
        check("не пойду потому что устал", "Не пойду, потому что устал"); check("приду если смогу", "Приду, если смогу"); check("человек который смеётся", "Человек, который смеётся")
        check("потому что так", "Потому что так"); check("ни за что", "Ни за что"); check("что если так", "Что если так"); check("и что", "И что"); check("а что", "А что")
        check("думаю, что да", "Думаю, что да"); check("рад что ты тут", "Рад, что ты тут"); check("дело в том что", "Дело в том, что")
    }
    func testCapitals() {
        check("саша звонил", "Саша звонил"); check("вчера саша звонил", "Вчера Саша звонил"); check("живу в москве", "Живу в Москве"); check("ПРивет", "Привет")
        check("да. нет", "Да. Нет"); check("и т.д. и", "И т.д. и"); check("моя вера", "Моя вера"); check("еду в сша", "Еду в США"); check("НАДО СРОЧНО", "НАДО СРОЧНО")
    }
    func testEndings() {
        check("он приехала", "Он приехал"); check("она пришел", "Она пришла"); check("это ихний дом", "Это их дом"); check("они ушел", "Они ушли"); check("он не пришла", "Он не пришёл")
        check("он могла", "Он мог"); check("хочу учится", "Хочу учиться"); check("она смеялся", "Она смеялась"); check("он пришёл", "Он пришёл"); check("он учится", "Он учится")
    }
    func testKeepLower() { XCTAssertNil(c.commit("да", keepLower: true)); XCTAssertEqual(c.commit("да")?.shown, "Да") }
    func testYo() { check("еще зеленый", "Ещё зелёный"); check("все хорошо", "Все хорошо"); check("всё хорошо", "Всё хорошо"); check("ёлка", "Ёлка") }
    func testDoubles() { check("иду в в магазин", "Иду в магазин"); check("очень очень", "Очень очень"); check("да да", "Да да") }
    func testShortcuts() {
        c.settings.shortcuts = [Shortcut("кд", "как дела")]; check("привет кд", "Привет как дела"); check("Кд", "Как дела")
        c.settings.readyShortcuts = true; check("ну спс", "Ну спасибо")
    }
    func testMyWordsAndBlacklist() {
        c.settings.myWords = ["АксельТех"]; check("это аксельтех", "Это АксельТех")
        c.settings.blacklist = ["прмвет"]; check("ну прмвет", "Ну прмвет")
    }
    func testRejectAndPause() {
        let e = c.commit("ну поехалиии")!; XCTAssertEqual(e.shown, "поехали"); XCTAssertEqual(e.removed, "ии")
        c.memory.reject(e.keys); XCTAssertNil(c.commit("ну поехалиии"))
        c.settings.paused = true; XCTAssertNil(c.commit("прмвет"))
    }
    func testLeavesAlone() {
        for s in ["test@mail.ru", "https://ya.ru", "#тег", "iPhone", "а1б2", "@axel"] { XCTAssertNil(c.commit("Это " + s), s) }
        check("Купил iPhone и рад", "Купил iPhone и рад"); check("Это кринж", "Это кринж")
    }
    func testToggles() {
        c.settings.commas = false; check("думаю что успею", "Думаю что успею")
        c.settings.yo = false; check("еще", "Еще"); c.settings.names = false; check("в москве", "В москве")
    }
    func testSuggestions() {
        let s = c.suggest("Добрый в", lang: .ru); XCTAssertEqual(s.ghost, "ечер", "\(s)")
        XCTAssertEqual(c.suggest("ghbdtn", lang: .en).items.first?.text, "Привет")
        XCTAssertTrue(c.suggest("Привет, прогр", lang: .ru).items.contains { $0.text.hasPrefix("програм") })
        XCTAssertFalse(c.suggest("Спокойной ", lang: .ru).items.isEmpty)
        XCTAssertEqual(c.suggest("Живу в Моск", lang: .ru).ghost, "ве")
    }
    func testSettingsSurviveUnknownFields() {
        var s = Settings(); s.level = .bold; s.myWords = ["Ы"]
        var d = try! JSONSerialization.jsonObject(with: s.json) as! [String: Any]
        d["zzz"] = 1; d["effect"] = "нет такого"; d["hue"] = nil
        let r = Settings(json: try! JSONSerialization.data(withJSONObject: d))
        XCTAssertEqual(r.level, .bold); XCTAssertEqual(r.myWords, ["Ы"]); XCTAssertEqual(r.effect, .glow)
    }
    func testTranslator() {
        XCTAssertEqual(Translator.parse(Data(#"[[["Hello. ","Привет. ",null],["Bye","Пока",null]],null,"ru"]"#.utf8)), "Hello. Bye")
        XCTAssertEqual(Translator.parse(Data(#"{"data":{"translations":[{"translatedText":"Hi"}]}}"#.utf8)), "Hi")
        XCTAssertNil(Translator.parse(Data("<html>".utf8)))
        XCTAssertEqual(Translator.target(for: "Привет", chosen: "de"), "de"); XCTAssertEqual(Translator.target(for: "Hello", chosen: "de"), "ru"); XCTAssertEqual(Translator.target(for: "Привет", chosen: "ru"), "en")
        XCTAssertEqual(String(data: Translator.request("a&b+ц", to: "en").httpBody!, encoding: .utf8), "q=a%26b%2B%D1%86")
    }
    func testFuzzySearchMatchesBruteForce() {
        // поиск по дереву не должен терять слова: сверяем со всеми заменами одной буквы
        let w = Self.ru.encode("москва")!, hits = Set(Self.ru.search(w, maxCost: 1.6, costs: KeyCosts(Self.ru)).map(\.id))
        for i in 0..<w.count { for x in UInt8(1)...33 { var v = w; v[i] = x; if let f = Self.ru.find(v) { XCTAssertTrue(hits.contains(f), Self.ru.word(f)) } } }
    }
}
