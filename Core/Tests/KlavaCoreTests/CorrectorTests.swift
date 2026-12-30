import XCTest
@testable import KlavaCore

final class CorrectorTests: XCTestCase {
    static let res = ProcessInfo.processInfo.environment["KLAVA_RES"] ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("../../../Resources").standardized.path
    static let ru = Lexicon(path: res + "/ru.klx", lang: .ru, grams: res + "/ru.grams")!, en = Lexicon(path: res + "/en.klx", lang: .en)!
    static let slang = Slang(path: res + "/slang.bin")!
    static let commas = Commas(path: res + "/commas.bin")!, tsya = Commas(path: res + "/tsya.bin")!
    var c: Corrector!
    override func setUp() { c = Corrector(ru: Self.ru, en: Self.en, commas: Self.commas, tsya: Self.tsya, slang: Self.slang) }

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
        check("ghbdtn", "привет"); check("ghbdtn rfr ltkf", "привет, как дела"); check("Привет как ltkf", "Привет, как дела")
        check("руддщ", "hello"); check("hf,jnf", "работа"); check("я d vjcrdt", "я в Москве")
        check("смотрю youtube", "смотрю youtube"); check("ок google", "ок google"); check("hello how are you", "hello how are you")
    }
    func testLayoutByTouch() {
        // слово «привет» вслепую на английской раскладке айфона: берём координаты русских клавиш
        let taps = "привет".map { Keys.centers[.ru]![$0]! }
        let typed = String(taps.map { Keys.nearest($0, .en) })
        XCTAssertNotEqual(typed, "ghbdtn")
        XCTAssertEqual(c.commit("ну " + typed, taps: taps)?.shown, "привет")
    }
    func testTypos() {
        check("прмвет", "привет"); check("я думаб", "я думаю"); check("завтар приду", "завтра приду"); check("зделать", "сделать")
        check("это прекрассно", "это прекрасно"); check("поехалиии", "поехали"); check("helllo wrold", "hello world"); check("i dont know", "I don't know")
        check("спосибо большое", "спасибо большое"); check("вообщем", "в общем")
    }
    func testSpaces() {
        check("привет какдела", "привет, как дела"); check("незнаю", "не знаю"); check("я при вет", "я привет"); check("спокойнойночи", "спокойной ночи")
    }
    /// Пробел не нажался или вместо него попали в букву, а внутри ещё и опечатка.
    func testGluedWords() {
        check("он понялчтткриво", "он понял, что криво"); check("приветкпкдела", "привет, как дела"); check("янезнаючтоделать", "я не знаю, что делать"); check("какмдела", "как дела"); check("чтотыделаешь", "что ты делаешь")
        // приставка — не предлог, суффикс — не союз, составное и незнакомое слово остаётся целым
        for w in "задонатить пообсуждать плюсик контактик неадекватов хардкорно автосервис поделиться нарисовались подставился кукарекал тыквенный".split(separator: " ") { XCTAssertFalse(c.commit("ну " + w)?.shown.contains(" ") == true, String(w)) }
    }
    func testLastWordWithoutSpace() {
        for (t, want) in [("прмвет", "привет"), ("ура бялть", "блять"), ("ну понялчтокриво", "понял, что криво"), ("ну приветт", "привет")] { XCTAssertEqual(c.finish(t)?.shown, want, t) }
        for t in ["прив", "прмв", "сдел", "какд", "ну чтот", "здравств", "непонят", "ладн", "хорош", "ок", "привет", "нахуй", "кринж", "vjcrdf"] { XCTAssertNil(c.finish(t), t) }
    }
    func testPunctuation() {
        check("думаю что успею", "думаю, что успею"); check("хочу но не могу", "хочу, но не могу"); check("дом в котором я живу", "дом, в котором я живу")
        check("не пойду потому что устал", "не пойду, потому что устал"); check("приду если смогу", "приду, если смогу"); check("человек который смеётся", "человек, который смеётся")
        check("потому что так", "потому что так"); check("ни за что", "ни за что"); check("что если так", "что если так"); check("и что", "и что"); check("а что", "а что")
        check("думаю, что да", "думаю, что да"); check("рад что ты тут", "рад, что ты тут"); check("дело в том что", "дело в том, что")
    }
    func testCapitals() {
        check("саша звонил", "Саша звонил"); check("вчера саша звонил", "вчера Саша звонил"); check("живу в москве", "живу в Москве"); check("ПРивет", "Привет")
        check("моя вера", "моя вера"); check("еду в сша", "еду в США"); check("НАДО СРОЧНО", "НАДО СРОЧНО")
    }
    func testEndings() {
        check("он приехала", "он приехал"); check("она пришел", "она пришла"); check("это ихний дом", "это их дом"); check("они ушел", "они ушли"); check("он не пришла", "он не пришёл")
        check("он могла", "он мог"); check("хочу учится", "хочу учиться"); check("она смеялся", "она смеялась"); check("он пришёл", "он пришёл"); check("он учится", "он учится")
    }
    func testSentenceCapitals() {
        XCTAssertNil(c.commit("да")); check("да. нет! ну", "да. нет! ну"); XCTAssertEqual(c.suggest("", lang: .ru).items.first?.text, "привет")
        c.settings.sentence = true
        XCTAssertNil(c.commit("да", keepLower: true)); XCTAssertEqual(c.commit("да")?.shown, "Да"); check("да. нет", "Да. Нет"); check("и т.д. и", "И т.д. и")
    }
    func testOldSettingsSwitchToLowercaseOnce() {
        XCTAssertFalse(Settings(json: Data(#"{"sentence":true,"hue":0.3}"#.utf8)).sentence)
        var s = Settings(); s.sentence = true; XCTAssertTrue(Settings(json: s.json).sentence)
    }
    func testSlangAndSwearingStay() {
        for w in "пизже нахуй похуй ебать заебись хуйня пиздец блять ахуенно охуенно долбаеб ебаный анимешник рандомное кулстори вайбик кринжуля имба пикрил капчую прив чото стримит нищеброд азхахах приветтттт нееееет чел зашквар байтишь ору сасный пиздато пздц схуяли дохуя уебан хуесос мудила".split(separator: " ").map(String.init) { check(w, w) }
        check("прмвет", "привет"); check("рабоать", "работать"); check("сдклать", "сделать")   // а опечатки чиним как раньше
    }
    func testInsistedWordIsRemembered() {
        let w = "кружулькин", s = c.commit("прмвет"); XCTAssertEqual(s?.shown, "привет")
        c.erasing("ну привет "); XCTAssertNil(c.commit("ну прмвет")); XCTAssertTrue(c.isKnown("прмвет", .ru)); c.memory = Memory()   // стёрли замену и набрали так же
        c.erasing("ну "); XCTAssertNotNil(c.commit("ну прмвет"))
        c.memory.learn(word: w, after: nil); XCTAssertFalse(c.isKnown(w, .ru)); c.memory.learn(word: w, after: nil); XCTAssertTrue(c.isKnown(w, .ru))   // со второго раза слово своё
        c.memory.accept("Залипуха"); XCTAssertTrue(c.isKnown("залипуха", .ru)); XCTAssertTrue(c.suggest("залип", lang: .ru).items.contains { $0.text == "залипуха" })
    }
    /// Стёрли слово и набрали похожее: в следующий раз клавиатура поправит сама, а опечатку своим словом не считает.
    func testLearnsFromRetyping() {
        func retype(_ a: String, _ b: String) { _ = c.commit("вот " + a); c.memory.learn(word: a, after: "вот"); c.erasing("вот " + a + " "); c.erasing("вот " + a); _ = c.commit("вот " + b); c.memory.learn(word: b, after: "вот") }
        let w = "кружулькин"; retype("кружльукин", w); retype("кружльукин", w)
        XCTAssertEqual(c.memory.fix("кружльукин")?.word, w); XCTAssertNil(c.memory.words["кружльукин"]); XCTAssertEqual(c.commit("это кружльукин")?.shown, w)
        XCTAssertEqual(c.commit("это кружуькин")?.shown, w, "другая опечатка в своём слове")
        c.memory.reject(["кружльукин"]); XCTAssertNil(c.memory.fix("кружльукин"), "отменил — больше так не правим")
        // дописал слово или передумал — это не поправка
        c.memory = Memory(); retype("лол", "лолик"); retype("дом", "машина"); XCTAssertNil(c.memory.fixes)
        // обычное слово одной поправкой не подменяем и не забываем
        retype("код", "кот"); XCTAssertNil(c.commit("вот код")); XCTAssertNotNil(c.memory.words["код"])
        c.picked("примет", insteadOf: "прмвет"); XCTAssertEqual(c.commit("прмвет")?.shown, "примет"); c.memory = Memory(); c.picked("приветик", insteadOf: "привет"); XCTAssertNil(c.memory.fixes)
    }
    /// Память полна: свежие слова остаются, уходят старые и редкие.
    /// Слово отличается от себя на ноль. В быстрой сборке это было не так: оптимизатор портил расчёт.
    func testDistance() {
        let k = KeyCosts(Self.ru); func d(_ a: String, _ b: String) -> Float { k.distance(Self.ru.encode(a)!, Self.ru.encode(b)!, most: 99)! }
        for w in ["да", "код", "гачимучи", "самозанят", "автосообщение"] { XCTAssertEqual(d(w, w), 0, w) }
        XCTAssertEqual(d("превит", "привет"), 1.5, accuracy: 0.6); XCTAssertEqual(d("рпивет", "привет"), 0.5, accuracy: 0.01); XCTAssertEqual(d("приветт", "привет"), 0.4, accuracy: 0.01); XCTAssertNil(k.distance([1, 2, 3], [7, 8, 9], most: 1))
        // тем же правилом меряет и словарь: оба счёта должны сойтись
        for (a, b) in [("прмвет", "привет"), ("рабоать", "работать"), ("сдклать", "сделать"), ("агазин", "магазин")] { let id = Self.ru.find(b)!; XCTAssertEqual(Self.ru.search(Self.ru.encode(a)!, maxCost: 3, costs: k).first { $0.id == id }!.cost, d(a, b), accuracy: 0.001, a) }
        XCTAssertTrue(Corrector.alike("прмвет", "привет")); XCTAssertTrue(Corrector.alike("рпивет", "привет")); XCTAssertFalse(Corrector.alike("дом", "кот")); XCTAssertFalse(Corrector.alike("да", "магазин"))
    }
    /// Слова, которых нет в словаре: набрал пару раз — и промахи в них чинятся.
    func testOwnWordsAreFixed() {
        for (w, t) in [("гачимучи", "гачимуяи"), ("желешка", "желешкв"), ("самозанят", "самлзанят"), ("аидочка", "амдочка"), ("автосообщение", "автосообщегие")] {
            c.memory = Memory(); for _ in 0..<2 { c.memory.learn(word: w, after: nil) }
            XCTAssertEqual(c.commit(t)?.shown, w); XCTAssertEqual(c.commit(t, taps: t.map { Keys.centers[.ru]![$0]! })?.shown, w); XCTAssertNil(c.commit(w))
        }
    }
    func testMemoryKeepsFreshWords() {
        var m = Memory(); for i in 0..<4000 { m.words["старое\(i)"] = i % 3 + 1 }; m.words["любимое"] = 50
        for i in 0..<200 { m.learn(word: "новое\(i)", after: "и") }
        XCTAssertLessThanOrEqual(m.words.count, 4000); XCTAssertEqual(m.words["любимое"], 50); for i in 0..<200 { XCTAssertNotNil(m.words["новое\(i)"]); XCTAssertNotNil(m.pairs["и новое\(i)"]) }
        let old = try! JSONDecoder().decode(Memory.self, from: Data(#"{"words":{"да":2},"pairs":{},"rejected":{}}"#.utf8)); XCTAssertEqual(old.words["да"], 2); XCTAssertNil(old.fixes)
    }
    /// Полная память не замедляет набор.
    func testFullMemoryIsFast() {
        for i in 0..<4000 { c.memory.words["слвечко" + String(i).map { String("абвгдежзик"[String.Index(utf16Offset: Int(String($0))!, in: "абвгдежзик")]) }.joined()] = 3 }
        _ = c.commit("прмвет"); let t = Date(); for _ in 0..<20 { _ = c.commit("ну слвчкоаб") }; let ms = Date().timeIntervalSince(t) * 50; print("полная память: \(ms) мс"); XCTAssertLessThan(ms, 60)
    }
    func testChatCommas() {
        for t in ["привет, как дела", "слушай, а ты где", "я думаю, что он не прав", "не знаю, что делать", "если хочешь, приходи", "когда освободишься, позвони мне", "кстати, я купил новый телефон", "мам, я скоро буду",
                  "короче, я сегодня не приду", "не переживай, все получится", "спасибо, что помог", "может быть, завтра увидимся", "я спросил, где он", "вообще не понимаю, зачем это нужно", "это лучший фильм, который я видел"] { check(t.replacingOccurrences(of: ",", with: ""), t) }
        for t in ["ну ты и тип", "и что мне теперь делать", "я так и думал", "он как всегда опоздал", "я люблю тебя", "что делаешь", "ты лучше всех", "зайди в магазин и купи воды", "жду тебя дома", "как дела", "весь город одно сплошное болото", "этот пацан к успеху стремится", "покажи им истинные мотивы", "я вчера был дома и смотрел кино", "я не могу говорить", "ты где"] { check(t, t) }
    }
    /// Палец целится в букву, но попадает рядом: учитываем место касания.
    func testTouches() {
        func tap(_ aim: String, _ miss: [Int: Float]) -> (String, [Tap]) {
            let t = aim.enumerated().map { i, ch -> Tap in let m = Keys.centers[.ru]![ch]!; return Tap(x: m.x + (miss[i] ?? 0) / 11, y: m.y) }
            return (String(t.map { Keys.nearest($0, .ru) }), t)
        }
        for (before, aim, miss) in [("я ", "не", [0: Float(0.6)]), ("потому ", "что", [0: -0.6]), ("как ", "ты", [1: -0.6]), ("я ", "тебя", [0: 0.6, 2: 0.6])] {
            let (w, taps) = tap(aim, miss); XCTAssertNotEqual(w, aim); XCTAssertEqual(c.commit(before + w, taps: taps)?.shown, aim, w)
        }
        for w in ["тг", "лс", "кпк", "вк", "ну", "то", "ж"] { let (x, taps) = tap(w, [:]); XCTAssertEqual(x, w); XCTAssertNil(c.commit("это " + w, taps: taps), w) }
    }
    func testRude() { XCTAssertNil(c.commit("ну заебись")); XCTAssertEqual(c.commit("купи хоеб")?.shown, "хлеб") }
    func testYo() { check("еще зеленый", "ещё зелёный"); check("все хорошо", "все хорошо"); check("всё хорошо", "всё хорошо"); check("ёлка", "ёлка") }
    func testDoubles() { check("иду в в магазин", "иду в магазин"); check("очень очень", "очень очень"); check("да да", "да, да") }
    func testShortcuts() {
        c.settings.shortcuts = [Shortcut("кд", "как дела")]; check("привет кд", "привет, как дела"); check("Кд", "Как дела")
        c.settings.readyShortcuts = true; check("ну спс", "ну спасибо")
    }
    func testMyWordsAndBlacklist() {
        c.settings.myWords = ["АксельТех"]; check("это аксельтех", "это АксельТех")
        c.settings.blacklist = ["прмвет"]; check("ну прмвет", "ну прмвет")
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
        c.settings.commas = false; check("думаю что успею", "думаю что успею")
        c.settings.yo = false; check("еще", "еще"); c.settings.names = false; check("в москве", "в москве")
    }
    func testSuggestions() {
        let s = c.suggest("Добрый в", lang: .ru); XCTAssertEqual(s.ghost, "ечер", "\(s)")
        XCTAssertEqual(c.suggest("ghbdtn", lang: .en).items.first?.text, "привет")
        XCTAssertTrue(c.suggest("Привет, прогр", lang: .ru).items.contains { $0.text.hasPrefix("програм") })
        XCTAssertFalse(c.suggest("Спокойной ", lang: .ru).items.isEmpty)
        XCTAssertEqual(c.suggest("Живу в Моск", lang: .ru).ghost, "ве")
    }
    func testGramsMatchDictionary() {
        XCTAssertEqual(Self.ru.grams?.words, Self.ru.count, "ru.grams собран не с этим словарём: запусти tools/train_lm.cpp заново")
        XCTAssertNil(Grams(path: Self.res + "/ru.grams", words: Self.ru.count + 1)); XCTAssertNil(Grams(path: Self.res + "/ru.klx", words: Self.ru.count))
        // вероятности после контекста не больше единицы, частое продолжение вероятнее редкого
        let a = Self.ru.find(Self.ru.encode("спокойной")!)!, b = Self.ru.find(Self.ru.encode("ночи")!)!, x = Self.ru.find(Self.ru.encode("стол")!)!
        XCTAssertGreaterThan(Self.ru.score(b, Near(a)), Self.ru.score(x, Near(a)) + 3)
        var sum = 0.0; Self.ru.grams!.each(Near(a)) { sum += $1 }; XCTAssertLessThanOrEqual(sum, 1.02)
    }
    func testHyphens() {
        check("кто нибудь есть", "кто-нибудь есть"); check("это из за тебя", "это из-за тебя"); check("что либо", "что-либо"); check("все равно", "все равно")
        check("что бы ты сделал", "что бы ты сделал"); check("как то раз", "как-то раз")
        check("что то случилось", "что-то случилось"); check("где то тут", "где-то тут"); check("хочу сказать что то важное", "хочу сказать что-то важное")
        check("это что то же самое", "это что то же самое"); check("это лучше чем то место", "это лучше, чем то место")
    }
    func testTogetherOrApart() {
        check("по этому я не пришел", "поэтому я не пришёл"); check("обсудим по этому поводу", "обсудим по этому поводу"); check("от куда ты знаешь", "откуда ты знаешь"); check("ни кто не знает", "никто не знает")
        check("мама сказала что бы я пришел", "мама сказала, чтобы я пришёл"); check("за чем ты это сделал", "зачем ты это сделал"); check("тоже самое было", "то же самое было"); check("по русски говори", "по-русски говори")
        check("я тоже хочу", "я тоже хочу"); check("я пришел чтобы помочь", "я пришёл, чтобы помочь"); check("все нормально или нет", "все нормально или нет")
    }
    func testTsya() {
        check("мне нравиться это", "мне нравится это"); check("он хорошо учиться", "он хорошо учится"); check("все получиться", "все получится"); check("хочу встретится с тобой", "хочу встретиться с тобой")
        check("она любит купатся", "она любит купаться"); check("что случаеться", "что случается"); check("надо выспатся", "надо выспаться")
        for t in ["мне нравится", "давай встретимся", "он не хочет учиться", "я не знаю, что делать", "хочу научиться готовить", "это не получится"] { check(t, t) }
    }
    /// Слово, которое само по себе похоже на настоящее, пересматривается, когда известно следующее.
    func testPreviousWordIsReconsidered() {
        c.settings.commas = false
        for (typed, want) in [("я хочу кшать сейчас", "я хочу кушать сейчас"), ("пошли в киео вечером", "пошли в кино вечером")] { check(typed, want) }
    }
    func testRudeWordsAreNotOffered() {
        for t in ["иди на ", "ты ", "ну и ", "по", "му", "сук", "пиз", "бля"] {
            for i in c.suggest(t, lang: .ru).items { if let e = Self.ru.encode(i.text.lowercased()), let id = Self.ru.find(e) { XCTAssertFalse(Self.ru.flags(id).contains(.rude), "\(t) → \(i.text)") } }
        }
    }
    /// Человек всё время бьёт правее центра клавиш: клавиатура привыкает и начинает угадывать его буквы.
    func testLearnsFingerOffset() {
        func taps(_ w: String, _ dx: Float) -> (String, [Tap]) { let t = w.map { ch -> Tap in let m = Keys.centers[.ru]![ch]!; return Tap(x: min(1, m.x + dx / 11), y: m.y) }; return (String(t.map { Keys.nearest($0, .ru) }), t) }
        for _ in 0..<12 { for w in ["привет", "сегодня", "работа", "хорошо", "вечером"] { let (x, t) = taps(w, 0.4); XCTAssertEqual(x, w); _ = c.commit("я " + x, taps: t) } }
        let a = c.memory.aim!["*"]!; XCTAssertEqual(a[1], 0.4, accuracy: 0.05); XCTAssertEqual(a[2], 0, accuracy: 0.05)
        let (x, t) = taps("окно", 0.55); XCTAssertNotEqual(x, "окно"); XCTAssertEqual(c.commit("открой " + x, taps: t)?.shown, "окно")
        let back = try! JSONDecoder().decode(Memory.self, from: JSONEncoder().encode(c.memory)); XCTAssertEqual(back.aim?["*"], c.memory.aim?["*"])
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
        XCTAssertEqual(Translator.parse(Data(#"[["Hi, how are you","ru"]]"#.utf8)), "Hi, how are you"); XCTAssertEqual(Translator.parse(Data(#"["Ich liebe dich"]"#.utf8)), "Ich liebe dich"); XCTAssertNil(Translator.parse(Data("[]".utf8)))
        let r = Translator.requests("a&b+ц", to: "en"); XCTAssertEqual(r.count, 3); for x in r { XCTAssertEqual(String(data: x.httpBody!, encoding: .utf8), "q=a%26b%2B%D1%86") }
        XCTAssertEqual(Translator.requests("a", to: "en", key: "k").first?.value(forHTTPHeaderField: "X-Goog-Api-Key"), "k")
    }
    func testFuzzySearchMatchesBruteForce() {
        // поиск по дереву не должен терять слова: сверяем со всеми заменами одной буквы
        let w = Self.ru.encode("москва")!, hits = Set(Self.ru.search(w, maxCost: 1.6, costs: KeyCosts(Self.ru)).map(\.id))
        for i in 0..<w.count { for x in UInt8(1)...33 { var v = w; v[i] = x; if let f = Self.ru.find(v) { XCTAssertTrue(hits.contains(f), Self.ru.word(f)) } } }
    }
    /// Середина клавиши всегда даёт её саму, что бы ни было набрано до этого; спорное касание уходит к подходящей букве.
    func testHitZones() {
        for l in Lang.allCases { for b in ["", "прив", "что ", "hell", "ъъъ", "я хочу спа"] { let n = c.nextLetters(b, lang: l)
            for (k, m) in Keys.centers[l]! where k != "ъ" && k != "ё" { for dx: Float in [-0.2, 0, 0.2] { for dy: Float in [-0.2, 0, 0.2] {
                XCTAssertEqual(c.pick(Tap(x: m.x + dx / (l == .ru ? 11 : 10), y: m.y + dy), l, next: n), k) } } } } }
        let m = Keys.centers[.ru]!, edge = Tap(x: (m["е"]!.x + m["н"]!.x) / 2, y: 0.5)
        XCTAssertEqual(c.pick(edge, .ru, next: c.nextLetters("прив", lang: .ru)), "е"); XCTAssertEqual(c.pick(edge, .ru, next: c.nextLetters("о", lang: .ru)), "н")
        XCTAssertNil(c.pick(Tap(x: 0.5, y: 3.4), .ru, next: c.nextLetters("прив", lang: .ru), space: 0.3...0.7), "по пробелу попадает только пробел")
    }
    /// Счёт вероятностей не должен задерживать касание.
    func testHitZonesAreFast() {
        c.warm(); var worst = 0.0
        for b in ["", "п", "по", "при", "что ", "я думаю что ", "я думаю что п", "если хочешь то при", "с", "не "] { for _ in 0..<3 { let s = DispatchTime.now().uptimeNanoseconds; _ = c.nextLetters(b, lang: .ru); worst = max(worst, Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6) } }
        print("зоны нажатия: худшее время \(worst) мс"); XCTAssertLessThan(worst, 60)   // отладочная сборка; в выпуске в десятки раз быстрее
    }
    /// Эмодзи к слову: каждая строка файла находится, падежи узнаются, чужие слова молчат.
    func testEmojiHints() throws {
        let h = try XCTUnwrap(Hints(path: CorrectorTests.res + "/hints.txt")), lines = try String(contentsOfFile: CorrectorTests.res + "/hints.txt", encoding: .utf8).split(separator: "\n")
        XCTAssertGreaterThan(lines.count, 5000)
        for l in lines { let p = l.split(separator: "\t"); XCTAssertEqual(h.find(String(p[0])), p[1].split(separator: " ").map(String.init), String(l)) }
        for w in ["кинжал", "Кинжалом", "кинжалы"] { XCTAssertEqual(h.find(w).first, "🗡️", w) }
        for w in ["", "к", "кинжа", "который", "есть", "душа", "ааа", "яяяяя", "qqqq"] { XCTAssertEqual(h.find(w), [], w) }
        let a = try XCTUnwrap(h.suggest("мой кинжал")); XCTAssertEqual(a.emoji, ["🗡️"]); XCTAssertEqual(a.drop, 6)
        XCTAssertEqual(h.suggest("мой кинжал ")?.drop, 0); XCTAssertEqual(h.suggest("кинжвл", fixed: "кинжал")?.drop, 6); XCTAssertNil(h.suggest("кинжал  ")); XCTAssertNil(h.suggest("кинжал. ")); XCTAssertNil(h.suggest(""))
        let b = try XCTUnwrap(h.suggest("ну доброе утро")); XCTAssertEqual(b.emoji.first, "🌞"); XCTAssertEqual(b.drop, 11)
    }
    /// Модель «фраза → эмодзи»: понимает смысл, молчит на обычных фразах, не падает на мусоре и быстрая.
    func testEmojiMood() throws {
        let m = try XCTUnwrap(Mood(path: CorrectorTests.res + "/emoji.bin")); func top(_ s: String) -> String? { m.guess(s).first?.emoji }
        XCTAssertEqual(top("погнали на тренировку"), "🏋️"); XCTAssertEqual(top("там такой ливень"), "🌧️"); XCTAssertEqual(top("Это было очень смешно!"), "😂"); XCTAssertEqual(top("скинь ссылку. там такой ливень "), "🌧️")
        for s in ["", " ", "...", "123", "😂😂", "что ты сказал", "это не так", String(repeating: "ъ", count: 900)] { XCTAssertEqual(m.guess(s), [], s) }
        XCTAssertEqual(Mood.words("раз. Ещё два,  три!! "), ["три", "два", "еще"]); XCTAssertEqual(Mood.words("раз 😂 два"), ["два"])
        let t = Date(); for _ in 0..<100 { _ = m.guess("мы завтра поедем на море купаться и загорать") }; XCTAssertLessThan(Date().timeIntervalSince(t), 2)
        XCTAssertNil(Mood(path: CorrectorTests.res + "/ru.klx"))
    }
}
