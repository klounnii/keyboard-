import XCTest
import UIKit
import KlavaCore
@testable import Klava

final class FakeField: TextTarget {
    var before = "", after = "", selected: String?
    func insert(_ s: String) { before += s }
    func deleteBackward() { if !before.isEmpty { before.removeLast() } }
    func move(_ n: Int) { if n > 0 { let k = min(n, after.count); before += after.prefix(k); after = String(after.dropFirst(k)) } else { let k = min(-n, before.count); after = before.suffix(k) + after; before = String(before.dropLast(k)) } }
}

final class KeyboardTests: XCTestCase {
    var brain: Brain!, field: FakeField!
    override func setUp() {
        brain = Brain(frame: CGRect(x: 0, y: 0, width: 393, height: Brain.height(width: 393, compact: false))); field = FakeField(); brain.target = field
        var s = Settings(); s.keySound = false; brain.settings = s; brain.memory = Memory(); brain.keys.lang = .ru; brain.contextChanged(external: true)
    }
    func type(_ s: String) { for c in s { c == " " ? brain.press(.space, repeated: false) : brain.key(brain.keys.shift != .off ? c.uppercased() : String(c), tap: Keys.centers[brain.keys.lang]?[c]) } }

    func testDictionariesAreBundled() { XCTAssertNotNil(brain.corrector); XCTAssertNotNil(brain.corrector?.commas); XCTAssertNotNil(brain.corrector?.tsya); XCTAssertNotNil(brain.corrector?.ru.grams) }
    func testTypingLikeInTheVideo() { type("прмвет какдела"); type(" "); XCTAssertEqual(field.before, "привет, как дела ") }
    func testStartsLowercase() {
        brain.settings.dotSpace = true; XCTAssertEqual(brain.keys.shift, .off); type("да  "); XCTAssertEqual(field.before, "да. "); XCTAssertEqual(brain.keys.shift, .off); type("нет "); XCTAssertEqual(field.before, "да. нет ")
        field.before = ""; brain.contextChanged(external: true); brain.press(.shift, repeated: false); type("да "); XCTAssertEqual(field.before, "Да ")
    }
    func testCapitalsWhenAsked() {
        brain.settings.sentence = true; brain.settings.dotSpace = true; brain.contextChanged(external: true); XCTAssertEqual(brain.keys.shift, .on); type("да  "); XCTAssertEqual(field.before, "Да. "); XCTAssertEqual(brain.keys.shift, .on)
        field.before = ""; brain.contextChanged(external: true); brain.press(.shift, repeated: false); type("да "); XCTAssertEqual(field.before, "да ")
    }
    func testCommasWhileTyping() {
        type("слушай я думаю что он не придет "); XCTAssertEqual(field.before, "слушай, я думаю, что он не придёт ")
        field.before = ""; type("если хочешь приходи "); XCTAssertEqual(field.before, "если хочешь, приходи ")
    }
    func testLiveTestPhrase() { type("прмвет "); type("какдела что то случилось "); XCTAssertEqual(field.before, "привет, как дела что-то случилось ") }
    func testDoubleSpaceIsNotDotByDefault() { type("да  нет "); XCTAssertEqual(field.before, "да  нет ") }
    /// Стёр запятую и набрал то же слово снова: больше она здесь не появляется.
    func testErasedCommaStaysErased() {
        type("думаю что "); XCTAssertEqual(field.before, "думаю, что "); for _ in 0..<6 { brain.press(.backspace, repeated: false) }; XCTAssertEqual(field.before, "думаю")
        type(" что "); XCTAssertEqual(field.before, "думаю что "); field.before = ""; brain.contextChanged(external: true); type("думаю что "); XCTAssertEqual(field.before, "думаю что ")
        field.before = ""; brain.contextChanged(external: true); type("знаю что "); XCTAssertEqual(field.before, "знаю, что ", "остальные запятые на месте")
        for _ in 0..<20 { brain.press(.backspace, repeated: false) }; type("скажи что "); XCTAssertEqual(field.before, "скажи, что ", "стёрли всё и пишут другое"); field.before = ""; type("знаю что "); XCTAssertEqual(field.before, "знаю, что ")
    }
    func testLayoutSwitchesKeyboard() { brain.keys.lang = .en; type("ghbdtn "); XCTAssertEqual(field.before, "привет "); XCTAssertEqual(brain.keys.lang, .ru) }
    /// Стёр замену, набрал так же: слово остаётся и запоминается.
    func testErasedFixIsNotRepeated() {
        type("прмвет как "); XCTAssertEqual(field.before, "привет, как "); while !field.before.isEmpty { brain.press(.backspace, repeated: false) }
        type("прмвет "); XCTAssertEqual(field.before, "прмвет "); XCTAssertTrue(brain.corrector!.isKnown("прмвет", .ru))
    }
    func testSlangIsLearned() {
        XCTAssertNotNil(brain.corrector?.slang); type("анимешник пизже нахуй "); XCTAssertEqual(field.before.replacingOccurrences(of: ",", with: ""), "анимешник пизже нахуй ")
        field.before = ""; type("жмыхнулся "); type("жмыхнулся "); XCTAssertGreaterThan(brain.memory.words["жмыхнулся"] ?? 0, 1)
    }
    func testDoubleShiftUndo() { type("поехалиии"); brain.key("!", tap: nil); XCTAssertEqual(field.before, "поехали!"); brain.doubleShift(); XCTAssertEqual(field.before, "поехалиии!"); type(" поехалиии "); XCTAssertEqual(field.before, "поехалиии! поехалиии ") }
    func testBackspaceUndo() { type("прмвет "); brain.press(.backspace, repeated: false); XCTAssertEqual(field.before, "прмвет") }
    func testBackspaceIsPlainAfterComma() { type("думаю что "); XCTAssertEqual(field.before, "думаю, что "); brain.press(.backspace, repeated: false); XCTAssertEqual(field.before, "думаю, что") }
    func testRawFieldIsUntouched() { brain.raw = true; brain.capitalization = .none; brain.contextChanged(external: true); type("прмвет "); XCTAssertEqual(field.before, "прмвет ") }
    func testSwipeOnSpaceSwitchesLanguage() { brain.swipeSpace(); XCTAssertEqual(brain.keys.lang, .en); brain.swipeSpace(); XCTAssertEqual(brain.keys.lang, .ru); XCTAssertEqual(field.before, "") }
    func testCapsLockWithoutFix() { brain.doubleShift(); XCTAssertEqual(brain.keys.shift, .locked) }
    func testLearnsWithoutCopies() { for _ in 0..<3 { type("абвгдейка ") }; XCTAssertEqual(brain.memory.words["абвгдейка"], 3); XCTAssertEqual(brain.corrector?.memory.words["абвгдейка"], 3) }

    /// Быстрые настройки: нажать всё дважды, закрыть, снова печатать.
    func testQuickSettingsSurviveEveryButton() throws {
        let before = brain.settings
        brain.longPress(.page(.numbers)); let q = try XCTUnwrap(brain.panel as? QuickPanel); XCTAssertTrue(brain.keys.isHidden); brain.layoutIfNeeded()
        q.pressAll(); XCTAssertTrue(brain.settings.paused); q.pressAll(); XCTAssertFalse(brain.settings.paused); XCTAssertEqual(brain.settings.commas, before.commas)
        q.onClose?(); XCTAssertNil(brain.panel); XCTAssertFalse(brain.keys.isHidden)
        brain.settings = before; type("прмвет "); XCTAssertEqual(field.before, "привет ")
    }
    /// Спорное касание между «е» и «н»: в «прив|» нужна «е», после «о» в «о|» — «н». Середина клавиши всегда даёт саму клавишу.
    func testHitZonesFollowTheWord() {
        let c = Keys.centers[.ru]!, mid = Tap(x: (c["е"]!.x + c["н"]!.x) / 2, y: 0.5), space: ClosedRange<Float> = 0.25...0.75
        type("прив"); XCTAssertEqual(brain.aim(mid, space: space), "е"); field.before = "о"; brain.contextChanged(external: true); XCTAssertEqual(brain.aim(mid, space: space), "н")
        for b in ["", "прив", "ъъъ", "что ", "ghb"] { field.before = b; brain.contextChanged(external: true); for (k, t) in c where k != "ъ" && k != "ё" { XCTAssertEqual(brain.aim(t, space: space), k, "\(b)|\(k)") } }
        brain.raw = true; XCTAssertNil(brain.aim(mid, space: space), "в пароле решает только место касания")
    }
    func testEmojiPanelNeverHidesKeysForever() throws {
        brain.press(.emoji, repeated: false); let e = try XCTUnwrap(brain.panel as? EmojiPanel); e.onPick?("🔥"); XCTAssertEqual(field.before, "🔥"); XCTAssertTrue(brain.keys.isHidden)
        brain.closePanel(); XCTAssertFalse(brain.keys.isHidden); XCTAssertNil(brain.panel); type("да"); XCTAssertEqual(field.before, "🔥да")
    }
    /// Поиск эмодзи: клавиши печатают в строку поиска, в поле попадает только выбранный эмодзи.
    func testEmojiSearch() throws {
        let tall = brain.extra; brain.press(.emoji, repeated: false); let e = try XCTUnwrap(brain.panel as? EmojiPanel); XCTAssertEqual(e.book.count, 9); XCTAssertGreaterThan(e.book.reduce(0) { $0 + $1.items.count }, 1700)
        XCTAssertEqual(e.book[1].items.prefix(6).map(\.text), ["😀", "😃", "😄", "😁", "😆", "🥹"], "порядок как у Apple")
        e.onSearch?(); let s = try XCTUnwrap(brain.search); XCTAssertGreaterThan(brain.extra, tall); XCTAssertFalse(brain.keys.isHidden)
        type("сердце"); XCTAssertEqual(s.query, "сердце"); XCTAssertEqual(field.before, ""); XCTAssertTrue(s.found.contains { $0.text == "❤️" }); XCTAssertTrue(s.found.count > 10)
        for (q, want) in [("собака", "🐶"), ("огонь", "🔥"), ("fire", "🔥"), ("россия", "🇷🇺"), ("пицца", "🍕")] { s.set(q); XCTAssertTrue(s.found.prefix(12).contains { $0.text == want }, "\(q): \(s.found.prefix(12).map(\.text))") }
        s.set("серд"); XCTAssertEqual(s.found.first?.text, "❤️")
        s.set("я"); brain.press(.backspace, repeated: false); XCTAssertEqual(s.query, ""); s.onPick?("❤️"); XCTAssertEqual(field.before, "❤️")
        brain.press(.backspace, repeated: false); XCTAssertNil(brain.search); XCTAssertNotNil(brain.panel)
        brain.closePanel(); XCTAssertEqual(brain.extra, 0); XCTAssertFalse(brain.strip.isHidden); type("да"); XCTAssertEqual(field.before, "❤️да")
    }
    /// Меню эмодзи против снимка родного на iPhone 390 × 844: поле, ряды, колонки и значки на тех же местах.
    func testEmojiMenuMatchesApple() throws {
        guard KeyStyle.modern else { return }; let low: CGFloat = 769   // низ нашего вида на экране, дальше системная панель
        brain.frame = CGRect(x: 0, y: 0, width: 390, height: Brain.height(width: 390, compact: false)); brain.compact = false; brain.press(.emoji, repeated: false)
        brain.frame.size.height += brain.extra; brain.layoutIfNeeded(); let e = try XCTUnwrap(brain.panel as? EmojiPanel); e.layoutIfNeeded(); let y0 = low - brain.bounds.height
        for (i, x, y) in [(0, 33.2, 542), (3, 33.2, 698), (4, 85.2, 542), (24, 345.2, 542)] as [(Int, CGFloat, CGFloat)] { let c = e.cellFrame(i, 0); XCTAssertEqual(c.midX, x, accuracy: 0.6); XCTAssertEqual(c.midY + y0, y, accuracy: 0.8) }
        XCTAssertEqual(e.fieldFrame.minY + y0, 474, accuracy: 0.8); XCTAssertEqual(e.fieldFrame.size, CGSize(width: 372, height: 40))
        let icons = e.tabFrames; XCTAssertEqual(icons.count, 11); for (r, x) in zip(icons, [63.2, 89.7, 116, 142.3, 168.7, 194.8, 221.3, 247.5, 273.8, 300.7, 326.7] as [CGFloat]) { XCTAssertEqual(r.midX, x, accuracy: 0.8); XCTAssertEqual(r.midY + y0, 754, accuracy: 0.5) }
        for n in ["sticker", "memoji"] + e.book.map(\.icon) { XCTAssertNotNil(EmojiIcons.paths[n], n) }
        var apple = 0; brain.onSystemKeyboards = { apple += 1 }; e.onApple?(); XCTAssertEqual(apple, 1)
    }

    /// Система рисует над нами стекло не всегда, и узнать это нельзя. Поэтому свой отступ сверху есть всегда: у слов, меню эмодзи и поиска.
    func testNothingSticksToTheTopEdge() throws {
        guard KeyStyle.modern else { return }
        for w in [375, 390, 393, 402] + (KeyStyle.latest ? [440] : []) as [CGFloat] {
            brain.compact = false; let own = Brain.height(width: w, compact: false)
            func grow() { brain.frame = CGRect(x: 0, y: 0, width: w, height: own + brain.extra); for v in [brain, brain.strip, brain.panel, brain.search] as [UIView?] { v?.setNeedsLayout(); v?.layoutIfNeeded() } }
            grow(); XCTAssertEqual(brain.strip.textMidY, 10 + (Brain.stripHeight(width: w, compact: false) - 3) / 2, accuracy: 0.1, "\(w)"); XCTAssertEqual(brain.strip.sideIcons[0].height, brain.strip.bounds.height)
            brain.press(.emoji, repeated: false); grow(); let e = try XCTUnwrap(brain.panel as? EmojiPanel); XCTAssertEqual(e.fieldFrame.minY, 10, accuracy: 0.1, "\(w)")
            e.onSearch?(); grow(); XCTAssertGreaterThanOrEqual(try XCTUnwrap(brain.search).fieldFrame.minY, 8, "\(w)"); brain.closePanel(); grow(); XCTAssertEqual(brain.bounds.height, own)
        }
    }

    // MARK: скопированное
    private func copied(_ s: String?, count: Int) -> () -> Int { var reads = 0; brain.clip.source = .init(count: { count }, has: { s != nil }, read: { reads += 1; return s }); return { reads } }
    private func wait(_ ok: @escaping () -> Bool) { let end = Date().addingTimeInterval(3); while !ok(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) } }
    private func watch() { brain.hasNetwork = true; brain.watchClipboard(true) }
    func testCopiedTextIsPasted() {
        Clip.reset(); defer { Clip.reset(); brain.watchClipboard(false) }
        let reads = copied("пойдём  в кинo?\nв 7", count: 5); watch(); XCTAssertEqual(brain.strip.clip, .empty); wait { self.brain.strip.clip == .fresh }
        XCTAssertEqual(brain.strip.clip, .fresh); XCTAssertEqual(reads(), 0, "без касания не читаем: iOS покажет вопрос")
        type("ну "); brain.flush(); XCTAssertEqual(brain.strip.clip, .fresh); brain.strip.onTap?(.clip); wait { self.field.before.count > 3 }
        XCTAssertEqual(field.before, "ну пойдём  в кинo?\nв 7"); XCTAssertEqual(brain.strip.clip, .old); XCTAssertEqual(reads(), 1)
        type(" "); brain.strip.onTap?(.clip); wait { self.field.before.count > 25 }; XCTAssertEqual(field.before, "ну пойдём  в кинo?\nв 7 пойдём  в кинo?\nв 7", "вставить можно и ещё раз")
        _ = copied("новое", count: 6); brain.clip.check(); wait { self.brain.strip.clip == .fresh }; XCTAssertEqual(brain.strip.clip, .fresh)
    }
    func testPastedWordIsNotCorrected() {
        Clip.reset(); defer { Clip.reset(); brain.watchClipboard(false) }
        _ = copied("прмвет", count: 9); watch(); brain.strip.onTap?(.clip); wait { !self.field.before.isEmpty }
        type(" какдела "); XCTAssertEqual(field.before, "прмвет как дела ")
    }
    func testRefusedPasteSaysWhatToDo() {
        Clip.reset(); defer { Clip.reset(); brain.watchClipboard(false) }
        var reads = 0; brain.clip.source = .init(count: { 3 }, has: { true }, read: { reads += 1; return nil }); watch(); brain.strip.onTap?(.clip); wait { reads > 1 }; brain.flush()
        XCTAssertEqual(reads, 2, "отказ без вопроса: пробуем ещё раз на главном потоке"); XCTAssertNotNil(brain.strip.note); type("а"); brain.flush(); XCTAssertNil(brain.strip.note); XCTAssertEqual(field.before, "а")
        brain.clip.source.read = { reads += 1; Thread.sleep(forTimeInterval: 0.5); return nil }; brain.strip.onTap?(.clip); wait { self.brain.strip.note != nil }; RunLoop.main.run(until: Date().addingTimeInterval(0.6)); XCTAssertEqual(reads, 3, "человек сам отказал: второй раз не спрашиваем")
    }
    func testCopiedTextAgesAndCanBeOff() {
        Clip.reset(); defer { Clip.reset(); brain.watchClipboard(false) }
        _ = copied("раз", count: 1); watch(); wait { self.brain.strip.clip == .fresh }; brain.clip.now = { Date().timeIntervalSince1970 + 200 }; brain.clip.check(); wait { self.brain.strip.clip == .old }; XCTAssertEqual(brain.strip.clip, .old)
        _ = copied(nil, count: 2); brain.clip.check(); wait { self.brain.strip.clip == .empty }; XCTAssertEqual(brain.strip.clip, .empty)
        brain.settings.clipboard = false; brain.watchClipboard(true); XCTAssertNil(brain.strip.clip); brain.settings.clipboard = true; brain.hasNetwork = false; brain.watchClipboard(true); XCTAssertNil(brain.strip.clip, "без полного доступа буфер не читается")
    }
    /// Значки по бокам стоят зеркально и ровно по высоте, а подсказки делят место между ними поровну.
    func testSideIconsAreSymmetric() {
        defer { brain.watchClipboard(false) }; watch(); brain.layoutIfNeeded(); brain.strip.layoutIfNeeded(); let i = brain.strip.sideIcons, s = brain.strip.slotFrames, W = brain.strip.bounds.width
        XCTAssertEqual(i.count, 2); XCTAssertEqual(i[0].midX, W - i[1].midX, accuracy: 0.01); XCTAssertEqual(i[0].minY, i[1].minY); XCTAssertEqual(i[0].height, i[1].height)
        XCTAssertEqual(s[1].midX, W / 2, accuracy: 0.01); XCTAssertEqual(s[0].minX, W - s[2].maxX, accuracy: 0.01); for n in ["translate", "paste", "close"] { XCTAssertNotNil(EmojiIcons.image(n), n) }
    }
    // MARK: слипшиеся слова и последнее слово
    func testGluedWordsWithTypos() {
        for (t, want) in [("он понялчтткриво ", "он понял, что криво "), ("какмдела ", "как дела "), ("яхочуспать ", "я хочу спать "), ("чтотыделаешь ", "что ты делаешь "), ("приветкпкдела ", "привет, как дела "), ("ура бялть ", "ура блять "), ("автосервис ", "автосервис ")] {
            field.before = ""; brain.contextChanged(external: true); type(t); XCTAssertEqual(field.before, want)
        }
    }
    /// Сразу после последнего слова жмут «Отправить», пробела не будет.
    func testLastWordIsFixedWhenFingerRests() {
        type("он понялчтткриво"); XCTAssertEqual(field.before, "он понялчтткриво"); wait { self.field.before != "он понялчтткриво" }; XCTAssertEqual(field.before, "он понял, что криво")
        type(" "); XCTAssertEqual(field.before, "он понял, что криво "); brain.flush(); brain.strip.onTap?(.undo); XCTAssertEqual(field.before, "он понялчтткриво ")
        field.before = ""; brain.contextChanged(external: true); type("прмвет"); brain.finishWord(); XCTAssertEqual(field.before, "привет"); type("ик "); XCTAssertEqual(field.before, "приветик ")
        // остановился посреди слова, а потом допечатал: исправляем так, как будто паузы не было
        func fresh(_ s: String) { field.before = s; brain.contextChanged(external: true) }
        for (a, b, want) in [("какде", "ла", "ну как дела "), ("прмве", "т", "ну привет "), ("понялчто", "криво", nil), ("приветка", "кдела", nil), ("незн", "аю", nil), ("спосиб", "о", nil)] as [(String, String, String?)] {
            fresh("ну "); type(a + b + " "); let whole = field.before
            fresh("ну "); type(a); brain.finishWord(); type(b + " "); XCTAssertEqual(field.before, whole, "пауза ничего не должна менять"); if let want { XCTAssertEqual(field.before, want) }
        }
        // человек сам заметил опечатку и стирает: стираем букву, а не отменяем исправление
        field.before = ""; brain.contextChanged(external: true); type("прмвет"); brain.finishWord(); brain.press(.backspace, repeated: false); XCTAssertEqual(field.before, "приве")
    }
    func testWordInProgressIsLeftAlone() {
        for w in ["прив", "прмв", "сдел", "какд", "какаято", "чтот", "здравств", "непонят", "ладн", "хорош", "пож"] { field.before = ""; brain.contextChanged(external: true); type(w); brain.finishWord(); if w != "какаято" { XCTAssertEqual(field.before, w) } }
    }
    func testEmojiOpensFast() {
        var t = Date(); let b = EmojiBook.load(); let open = Date().timeIntervalSince(t); t = Date(); for q in ["с", "се", "серд", "улы"] { _ = EmojiBook.find(q, in: b) }
        let find = Date().timeIntervalSince(t) / 4; print("эмодзи: открыть \(Int(open * 1e4) / 10) мс, найти \(Int(find * 1e4) / 10) мс"); XCTAssertLessThan(open, 0.5); XCTAssertLessThan(find, 0.2)
        XCTAssertEqual(b[0].items.first { $0.text.hasPrefix("👋") }?.tones.count, 5)
    }
    func testFrequentEmojiRise() {
        UserDefaults.standard.removeObject(forKey: "emojiScores"); defer { UserDefaults.standard.removeObject(forKey: "emojiScores") }
        XCTAssertEqual(EmojiBook.frequent(30).count, 30); for _ in 0..<3 { EmojiBook.used("🦊") }; EmojiBook.used("🐌"); XCTAssertEqual(Array(EmojiBook.frequent(30).prefix(2)), ["🦊", "🐌"]); XCTAssertEqual(Set(EmojiBook.frequent(30)).count, 30)
    }
    /// Буква над верхним рядом видна целиком, а не прячется за клавишами.
    func testPopupOverTopRowIsFullSize() {
        brain.layoutIfNeeded(); brain.keys.layoutIfNeeded()
        for s in ["й", "х", "ф", "ю"] { brain.keys.previewPopup(s); let h = brain.keys.popup.head; XCTAssertGreaterThan(h.height, 44, s); XCTAssertGreaterThanOrEqual(h.minY, -brain.keys.frame.minY, s); XCTAssertGreaterThanOrEqual(h.minX, 0, s); XCTAssertLessThanOrEqual(h.maxX, brain.bounds.width, s) }
    }
    /// Размеры сняты по снимку родной клавиатуры iOS 26 на экране шириной 390 pt.
    func testSizesMatchApple() throws {
        guard KeyStyle.modern else { throw XCTSkip("размеры новой клавиатуры, iOS 26") }
        brain.frame = CGRect(x: 0, y: 0, width: 390, height: Brain.height(width: 390, compact: false)); brain.layoutIfNeeded(); brain.keys.layoutIfNeeded()
        let glass: CGFloat = 17 - Brain.roof(width: 390, compact: false)   // от верха панели Apple до нашего верха, когда клавиши совпали
        func f(_ k: KeyKind) -> CGRect { let c = brain.keys.caps.first { $0.kind == k }!.frame; return c.offsetBy(dx: 0, dy: brain.keys.frame.minY + glass + (KeyStyle.latest ? 2 : 0)) }   // от верха панели
        let want: [(KeyKind, CGRect)] = [(.char("й"), CGRect(x: 6.6, y: 52, width: 28.7, height: 43)), (.char("ф"), CGRect(x: 6.6, y: 106, width: 28.7, height: 43)), (.shift, CGRect(x: 6.6, y: 160, width: 28.7, height: 43)),
            (.page(.numbers), CGRect(x: 6.6, y: 214, width: 41.7, height: 43)), (.emoji, CGRect(x: 54.4, y: 214, width: 42, height: 43)), (.space, CGRect(x: 102.4, y: 214, width: 185.3, height: 43)), (.enter, CGRect(x: 293.7, y: 214, width: 90, height: 43))]
        for (k, w) in want { let r = f(k), cut: CGFloat = KeyStyle.latest && w.minY > 200 ? 2 : 0; for (a, b) in [(r.minX, w.minX), (r.minY, w.minY), (r.width, w.width), (r.height, w.height - cut)] { XCTAssertEqual(a, b, accuracy: 0.35, "\(k) \(r)") } }
        XCTAssertEqual(brain.bounds.height + glass, KeyStyle.latest ? 253 : 260, accuracy: 0.1)   // в iOS 27 родная ниже на 7 pt
    }
    /// Лёжа и на любом iPhone: клавиши одинаковые, ничего не вылезает за края, полоска не наезжает на клавиши.
    func testLayoutFitsEveryScreen() {
        for (w, compact) in [(320, false), (375, false), (393, false), (402, false), (440, false), (667, true), (750, true), (832, true)] as [(CGFloat, Bool)] {
            brain.frame = CGRect(x: 0, y: 0, width: w, height: Brain.height(width: w, compact: compact)); brain.setNeedsLayout(); brain.layoutIfNeeded(); brain.keys.setNeedsLayout(); brain.keys.layoutIfNeeded()
            XCTAssertEqual(brain.keys.bounds.height, KeyboardView.height(width: w, compact: compact), accuracy: 0.01, "\(w)"); XCTAssertEqual(brain.strip.frame.maxY, brain.keys.frame.minY)
            let g = KeyboardView.grid(width: w, compact: compact)
            for c in brain.keys.caps {
                XCTAssertEqual(c.frame.height, g.pitch - g.gap, accuracy: g.foot < 0 && c.frame.minY > g.pitch * 3 ? 2.05 : 0.05, "\(w) \(c.kind)"); XCTAssertGreaterThan(c.frame.width, 18, "\(w) \(c.kind)")
                XCTAssertGreaterThanOrEqual(c.frame.minX, 0); XCTAssertLessThanOrEqual(c.frame.maxX, w); XCTAssertLessThanOrEqual(c.frame.maxY, brain.keys.bounds.height - g.foot + 0.05)
            }
            for s in ["й", "х", "ф", "ю"] { brain.keys.previewPopup(s); let h = brain.keys.popup.head; XCTAssertGreaterThanOrEqual(h.minY, -brain.keys.frame.minY, "\(w) \(s)"); XCTAssertLessThanOrEqual(h.maxX, w, "\(w) \(s)") }
        }
    }
    /// iOS не отдаёт расширению касания по прозрачным местам: заливка нужна во всех темах, иначе промежутки между клавишами мертвы.
    func testGapsBetweenKeysAreTouchable() {
        for t in [Settings.Theme.system, .light, .dark] { for dark in [false, true] {
            var s = brain.settings; s.theme = t; brain.settings = s; brain.systemDark = dark
            for v in [brain!, brain.keys, brain.strip] as [UIView] { XCTAssertGreaterThan(v.backgroundColor?.cgColor.alpha ?? 0, 0.015, "\(t) \(dark) \(v)") }
        } }
    }
    /// Долгое нажатие само по себе не меняет букву: первый вариант под пальцем.
    func testHoldKeepsTheLetter() {
        brain.layoutIfNeeded(); brain.keys.layoutIfNeeded()
        for l in [Lang.ru, .en] { brain.keys.lang = l; brain.keys.layoutIfNeeded()
            for c in brain.keys.caps { guard case .char(let s) = c.kind, s != "ь" else { continue }; let a = KeyboardView.alternates(s, false); guard a.count > 1 else { continue }
                brain.keys.popup.show(a, over: c.frame, in: brain.keys.bounds, style: brain.keys.style); XCTAssertEqual(brain.keys.popup.value, s) } }
    }
    /// Верные буквы остаются, меняются только исправленные.
    func testEffectMatchesLetters() {
        func m(_ a: String, _ b: String) -> [Int?] { EffectView.match(Array(a), Array(b)) }
        XCTAssertEqual(m("прмвет", "привет"), [0, 1, nil, 3, 4, 5]); XCTAssertEqual(m("какдела", "как дела"), [0, 1, 2, nil, 3, 4, 5, 6]); XCTAssertEqual(m("", "да"), [nil, nil]); XCTAssertEqual(m("да", "да"), [0, 1])
    }
    /// Печатает дальше — эффект сразу уступает место подсказкам.
    func testEffectYieldsToTyping() {
        let v = EffectView(frame: CGRect(x: 0, y: 0, width: 110, height: 28)); var ended = 0
        v.play("привет", from: "прмвет", Settings(), base: .black) { ended += 1 }; XCTAssertTrue(v.playing); XCTAssertEqual(v.word, "привет"); v.finish(); XCTAssertFalse(v.playing); v.finish(); XCTAssertEqual(ended, 1)
        type("прмвет"); brain.flush(); type(" "); brain.flush(); type("ка"); brain.flush(); XCTAssertTrue(brain.strip.showsMiddle)
    }
    /// Три слова одного размера, и ни одно не упирается в черту.
    func testStripUsesOneSize() {
        XCTAssertEqual(Strip.size([40, 60, 30], room: 86), 20); XCTAssertEqual(Strip.size([40, 90, 30], room: 86), 19); XCTAssertEqual(Strip.size([40, 300, 30], room: 86), Strip.small); XCTAssertEqual(Strip.size([], room: 0), 20)
    }
    /// «кинжал» → 🗡️ справа: сразу встаёт вместо слова, после пробела — рядом.
    func testEmojiForWord() {
        type("мой кинжал"); brain.flush(); XCTAssertEqual(brain.strip.emoji, "🗡️"); brain.strip.onTap?(.emoji); XCTAssertEqual(field.before, "мой 🗡️ "); brain.flush(); XCTAssertNil(brain.strip.emoji)
        type("кинжал "); brain.flush(); XCTAssertEqual(brain.strip.emoji, "🗡️"); brain.strip.onTap?(.emoji); XCTAssertEqual(field.before, "мой 🗡️ кинжал 🗡️ ")
        type("который"); brain.flush(); XCTAssertNil(brain.strip.emoji)
        brain.settings.emojiHints = false; type(" кинжал"); brain.flush(); XCTAssertNil(brain.strip.emoji)
    }
    /// Эмодзи по смыслу фразы: слово остаётся на месте, эмодзи встаёт за ним, второй раз не лезет.
    func testEmojiForPhrase() {
        XCTAssertNotNil(Store.mood()); type("погнали на тренировку сегодня"); brain.flush(); let e = brain.strip.emoji; XCTAssertEqual(e, "🏋️"); brain.strip.onTap?(.emoji)
        XCTAssertEqual(field.before, "погнали на тренировку сегодня 🏋️ "); brain.flush(); XCTAssertNil(brain.strip.emoji); type("и"); brain.flush(); XCTAssertNil(brain.strip.emoji)
    }
    func testEmojiKeepsQuiet() { for s in ["я не знаю что это такое ", "он там был вчера с ними ", "как это работает "] { field.before = ""; type(s); brain.flush(); XCTAssertNil(brain.strip.emoji, s) } }
    /// В слове опечатка — эмодзи всё равно узнаётся, исправление остаётся на месте.
    func testEmojiForTypo() { type("сабака"); brain.flush(); XCTAssertEqual(brain.strip.emoji, "🐶"); type(" "); XCTAssertEqual(field.before, "собака ") }
    /// Выбрал в полоске другое слово вместо опечатки — в следующий раз оно встанет само.
    func testPickedWordIsLearned() {
        brain.corrector?.picked("примет", insteadOf: "прмвет"); type("прмвет "); XCTAssertEqual(field.before, "примет ")
        brain.flush(); brain.strip.onTap?(.undo); XCTAssertEqual(field.before, "прмвет "); XCTAssertNil(brain.memory.fix("прмвет"))
    }
    func testAnimationWithoutSpace() { let v = EffectView(frame: .zero); var done = false; for e in Settings.Effect.allCases { var s = Settings(); s.effect = e; done = false; v.play("слово", from: "слво", s, base: .black) { done = true }; XCTAssertTrue(done) } }

    // MARK: переводчик
    private func translate(_ text: String, _ answers: [(Int, String)?]) -> (hosts: [String], left: Int) {
        var queue = answers, hosts: [String] = []
        brain.fetch = { r, f in hosts.append(r.url!.host! + r.url!.path); let a = queue.isEmpty ? nil : queue.removeFirst()
            guard let a else { return f(nil, nil, URLError(.timedOut)) }
            f(Data(a.1.utf8), HTTPURLResponse(url: r.url!, statusCode: a.0, httpVersion: nil, headerFields: nil), nil) }
        field.before = text; brain.strip.onTap?(.translate)
        RunLoop.main.run(until: Date().addingTimeInterval(1.2)); return (hosts, queue.count)
    }
    func testTranslationReplacesText() {
        let r = translate("привет", [(200, #"[["Hi","ru"]]"#)]); XCTAssertEqual(r.hosts.count, 1); XCTAssertEqual(field.before, "Hi", "перевод встаёт сам, без касания")
    }
    /// Google из словаря: переводит известные фразы, остальное отдаёт в скобках. Возвращает, что спрашивали.
    private func google(_ d: [String: String]) -> () -> [String] {
        var asked: [String] = []
        brain.fetch = { r, f in let q = String(data: r.httpBody!, encoding: .utf8)!.dropFirst(2).removingPercentEncoding!; asked.append(q)
            f(try! JSONSerialization.data(withJSONObject: [[d[q] ?? "[\(q)]", "ru"]]), HTTPURLResponse(url: r.url!, statusCode: 200, httpVersion: nil, headerFields: nil), nil) }
        return { asked }
    }
    private func wait(_ t: Double = 0.6) { RunLoop.main.run(until: Date().addingTimeInterval(t)) }
    func testTranslationTypesItself() {
        let asked = google(["привет": "Hi", "привет, как дела": "Hi, how are you", "пока": "Bye"]); brain.strip.onTap?(.translate); wait(0.1)
        type("привет"); XCTAssertEqual(field.before, "", "русский текст в поле не попадает"); wait(); XCTAssertEqual(field.before, "Hi")
        type(" как дела"); XCTAssertEqual(field.before, "Hi"); type(" "); wait(); XCTAssertEqual(brain.draft?.text, "привет, как дела "); XCTAssertEqual(field.before, "Hi, how are you"); XCTAssertEqual(asked(), ["привет", "привет, как дела"], "запрос только после паузы")
        wait(0.3); field.before = ""; brain.contextChanged(external: true)   // сразу после своей правки контроллер перепроверяет поле через 0,3 с
        XCTAssertEqual(brain.draft?.text, "", "после отправки начинаем заново"); type("пока"); wait(); XCTAssertEqual(field.before, "Bye")
        for _ in 0..<4 { brain.press(.backspace, repeated: false) }; wait(0.1); XCTAssertEqual(field.before, "", "стёр набранное — ушёл и перевод")
    }
    func testTranslationKeepsTextBefore() {
        _ = google(["да": "yes", "нет": "no"]); field.before = "да"; brain.strip.onTap?(.translate); wait(); XCTAssertEqual(field.before, "yes")
        brain.strip.onTap?(.closeTranslate); XCTAssertNil(brain.draft); XCTAssertEqual(field.before, "yes"); brain.strip.onTap?(.translate); wait(); XCTAssertEqual(field.before, "yes", "готовый перевод обратно не переводим")
        type("нет"); wait(); XCTAssertEqual(field.before, "yes no"); wait(0.3); field.before = "yes no"; field.move(-3); brain.contextChanged(external: true); XCTAssertEqual(brain.draft?.text, ""); XCTAssertEqual(field.before + field.after, "yes no", "сдвинули курсор: старый перевод не трогаем")
        brain.press(.backspace, repeated: false); XCTAssertEqual(field.before, "ye", "черновик пуст: стираем в самом поле")
    }
    func testEnterWaitsForTranslation() {
        _ = google(["привет": "Hi"]); brain.strip.onTap?(.translate); wait(0.1); type("привет"); brain.press(.enter, repeated: false); wait(0.2); XCTAssertEqual(field.before, "Hi\n"); XCTAssertEqual(brain.draft?.text, "")
        brain.fetch = { _, f in f(nil, nil, URLError(.notConnectedToInternet)) }; type("пока"); brain.press(.enter, repeated: false); wait(0.2); XCTAssertEqual(field.before, "Hi\nпока", "без сети набранное не пропадает и само не отправляется")
        brain.press(.enter, repeated: false); wait(0.2); XCTAssertEqual(field.before, "Hi\nпока\n")
    }
    func testClosingTranslatorLosesNothing() {
        _ = google([:]); brain.strip.onTap?(.translate); wait(0.1); type("привет"); brain.strip.onTap?(.closeTranslate); wait(); XCTAssertEqual(field.before, "привет"); type(" "); XCTAssertEqual(field.before, "привет ")
        field.before = ""; brain.strip.onTap?(.translate); wait(0.1); type("секрет"); brain.leave(); let other = FakeField(); brain.target = other; brain.contextChanged(external: true); wait(); XCTAssertEqual(other.before, "", "черновик не попадает в чужое поле")
    }
    func testTranslatorWithoutAccess() { brain.hasNetwork = false; brain.strip.onTap?(.translate); type("привет"); XCTAssertEqual(field.before, "привет") }
    func testTranslationTriesOtherAddresses() {
        let r = translate("привет", [(302, "<html>"), nil, (200, #"[["Hello","ru"]]"#)]); XCTAssertEqual(r.hosts, ["translate.googleapis.com/translate_a/t", "translate.googleapis.com/translate_a/single", "clients5.google.com/translate_a/t"])
        XCTAssertEqual(field.before, "Hello")
    }
    func testTranslationFailureKeepsText() {
        _ = translate("привет", [nil, nil, nil]); XCTAssertEqual(field.before, "привет"); brain.strip.onTap?(.closeTranslate); type(" "); XCTAssertEqual(field.before, "привет ")
    }
    func testSoundsAreAudible() {
        for p in SoundEngine.presets where p.id != "apple" { let x = SoundEngine.synth(p.voice, pitch: 1, length: 1); XCTAssertGreaterThan(x.map(abs).max()!, 0.2, p.id); XCTAssertFalse(x.contains { $0.isNaN }) }
    }
}
