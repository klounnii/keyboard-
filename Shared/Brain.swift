import UIKit
import KlavaCore

/// Куда печатаем. В клавиатуре это поле чужого приложения, в тестах — строка.
protocol TextTarget: AnyObject {
    var before: String { get }
    var after: String { get }
    var selected: String? { get }
    func insert(_ s: String)
    func deleteBackward()
    func move(_ n: Int)
}

enum Net {
    static let session: URLSession = { let c = URLSessionConfiguration.ephemeral; c.timeoutIntervalForRequest = 6; c.timeoutIntervalForResource = 9; return URLSession(configuration: c) }()
}

/// Вид клавиатуры целиком и вся логика набора.
final class Brain: UIView, KeyboardViewDelegate {
    weak var target: TextTarget?
    let keys = KeyboardView(), strip = Strip(), sound = SoundEngine()
    /// Эмодзи или быстрые настройки поверх клавиш. Живёт, только пока открыта: расширению дают мало памяти.
    private(set) var panel: UIView?
    private(set) var corrector: Corrector?
    var settings = Settings() { didSet { apply() } }
    private var spare = Memory()
    var memory: Memory { get { corrector?.memory ?? spare } set { if let c = corrector { c.memory = newValue } else { spare = newValue } } }
    var stats = Stats()
    private static let disk = DispatchQueue(label: "klava.disk", qos: .utility)
    var onSystemKeyboards: (() -> Void)?
    /// Поле само просит не исправлять (пароль, адрес, код).
    var raw = false { didSet { if raw != oldValue { refresh() } } }
    var capitalization = UITextAutocapitalizationType.sentences
    var systemDark = false { didSet { if systemDark != oldValue { theme() } } }
    var hasNetwork = true { didSet { sound.restricted = !hasNetwork } }

    private var taps: [Tap] = [], last: (edit: Edit, sep: String)?, autoSpace = false, lastSpace: TimeInterval = 0
    private var keepLower = false   // Shift сняли вручную в начале фразы
    private var suggestions = Suggestions(), dirty = 0, work: DispatchWorkItem?
    private let haptic = UIImpactFeedbackGenerator(style: .light)
    /// Полоска подсказок. У родной клавиатуры iOS 26 от верха панели до клавиш 52 pt, но над чужой клавиатурой система
    /// сама рисует ещё 17 pt стекла, куда рисовать нельзя. Поэтому своя полоска ниже на эти 17 pt. Лёжа стекла сверху нет.
    static func stripHeight(width: CGFloat, compact: Bool) -> CGFloat { !KeyStyle.modern ? 45 : compact ? 46 : width >= 700 ? 46.5 : KeyStyle.latest ? 25.5 : 29.5 }
    static func height(width: CGFloat, compact: Bool) -> CGFloat { stripHeight(width: width, compact: compact) + KeyboardView.height(width: width, compact: compact) }
    var needsGlobe = false { didSet { keys.showsGlobe = needsGlobe || settings.globeKey } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        keys.delegate = self; strip.onTap = { [weak self] in self?.tapped($0) }; addSubview(strip); addSubview(keys)
        if let r = Store.dictionary(.ru), let e = Store.dictionary(.en) { corrector = Corrector(ru: r, en: e, commas: Store.commas(), tsya: Store.commas("tsya.bin")) }
        if let c = corrector { DispatchQueue.global(qos: .userInitiated).async { c.warm() } }
        keys.lang = Lang(rawValue: UserDefaults.standard.string(forKey: "lang") ?? "ru") ?? .ru
        reload(); apply()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews(); let h = Brain.stripHeight(width: bounds.width, compact: bounds.height - extra < 215) + extra; keys.popup.room = h - 1
        strip.frame = CGRect(x: 0, y: 0, width: bounds.width, height: h); keys.frame = CGRect(x: 0, y: h, width: bounds.width, height: bounds.height - h)
        panel?.frame = panel is EmojiPanel ? bounds : keys.frame; search?.frame = strip.frame
    }
    private func open(_ p: UIView) { closePanel(); p.tintColor = keys.style.text; panel = p; addSubview(p); keys.isHidden = true; strip.isHidden = p is EmojiPanel; setNeedsLayout() }
    /// Вернуть клавиши. Панель отпускаем чуть позже: её кнопка ещё дорабатывает своё нажатие.
    func closePanel() { endSearch(); guard let p = panel else { return }; panel = nil; p.removeFromSuperview(); keys.isHidden = false; strip.isHidden = false; DispatchQueue.main.async { _ = p } }

    // MARK: поиск эмодзи
    /// Пока ищем, клавиши печатают в строку поиска, а не в поле. Клавиатура на это время чуть выше, как у родной.
    private(set) var search: EmojiSearch?
    var extra: CGFloat { search == nil ? 0 : EmojiSearch.extra }
    var onResize: (() -> Void)?
    private func openEmoji() {
        let e = EmojiPanel(); e.onPick = { [weak self] s in self?.click(); self?.closeWord(); self?.type(s) }; e.onClose = { [weak self] in self?.closePanel(); self?.updateShift(); self?.refresh() }
        e.onDelete = { [weak self] r in if !r { self?.touchDown(.backspace) }; self?.press(.backspace, repeated: r) }; e.onSearch = { [weak self, weak e] in if let e { self?.startSearch(e.book) } }
        open(e); e.paint(keys.style)
    }
    private func startSearch(_ b: [EmojiBook.Section]) {
        closePanel(); let s = EmojiSearch(b); s.onPick = { [weak self] e in self?.click(); self?.type(e) }; s.onClose = { [weak self] in self?.closePanel(); self?.openEmoji() }
        search = s; s.paint(keys.style); addSubview(s); strip.isHidden = true; keys.shift = .off; keys.page = .letters; onResize?(); setNeedsLayout()
    }
    private func endSearch() { guard let s = search else { return }; search = nil; s.removeFromSuperview(); strip.isHidden = false; keys.page = .letters; onResize?(); setNeedsLayout(); DispatchQueue.main.async { _ = s } }
    private func click() { sound.play(.letter); if settings.haptics { haptic.impactOccurred(intensity: 0.7) } }

    private var loaded = -1.0
    func reload() {
        let w = Store.wiped; if w != loaded { loaded = w; memory = Store.load("memory", Memory()) }
        if dirty == 0 { stats = Store.load("stats", Stats()) }
        let s = Store.settings(); if s != settings { settings = s }
    }
    /// Сохранение не держит набор: кодируем в фоне. wait — клавиатуру закрывают, дождаться записи.
    func persist(wait: Bool = false) {
        if dirty > 0 { dirty = 0; let m = memory, s = stats; Brain.disk.async { Store.save(m, "memory"); Store.save(s, "stats") } }
        if wait { Brain.disk.sync {} }
    }
    private func apply() {
        corrector?.settings = settings; sound.configure(settings); keys.showsPopups = settings.popups; keys.showsGlobe = needsGlobe || settings.globeKey; strip.showsTranslate = settings.translator; strip.setCode(settings.translateTo); theme()
        if settings.haptics { haptic.prepare() }
    }
    private func theme() {
        let s = KeyStyle(dark: settings.theme == .dark || (settings.theme == .system && systemDark)); keys.style = s; strip.style = s; (panel as? EmojiPanel)?.paint(s); search?.paint(s); tintColor = s.text
        keys.backgroundColor = s.touchable; strip.backgroundColor = s.touchable
        backgroundColor = settings.theme == .system || s.dark == systemDark ? s.touchable : s.dark ? UIColor(white: 0.13, alpha: 1) : UIColor(red: 0.82, green: 0.835, blue: 0.86, alpha: 1)
        refresh()
    }
    private var smart: Bool { !raw && corrector != nil && !settings.paused }

    /// Текст поменялся снаружи или курсор передвинули.
    func contextChanged(external: Bool) { if external { taps = []; keepLower = false; autoSpace = false; if let l = last, target?.before.hasSuffix(l.edit.insert + l.sep) != true { last = nil } }; updateShift(); refresh() }

    // MARK: клавиши
    func touchDown(_ k: KeyKind) {
        sound.play({ switch k { case .char: return .letter; case .backspace: return .delete; case .space, .enter: return .low; default: return .modifier } }())
        if settings.haptics { haptic.impactOccurred(intensity: 0.7) }
    }
    /// Вероятности следующей буквы для текста перед курсором. Считаем заранее, между касаниями.
    private var ahead = (text: "", lang: Lang.ru, letters: NextLetters(), known: false)
    private func foresee(_ b: String) {
        guard smart, let c = corrector else { ahead.known = false; ahead.letters = NextLetters(); return }
        let tail = String(b.suffix(80)); if ahead.known, ahead.lang == keys.lang, ahead.text == tail { return }
        ahead = (tail, keys.lang, c.nextLetters(tail, lang: keys.lang), true)
    }
    func aim(_ t: Tap, space: ClosedRange<Float>) -> Character? {
        guard smart, let c = corrector, let b = target?.before else { return nil }
        foresee(search?.query ?? b); return c.pick(t, keys.lang, next: ahead.letters, space: space)
    }
    func key(_ s: String, tap: Tap?) {
        if let q = search { q.set(q.query + s); if keys.shift == .on { keys.shift = .off }; return }
        guard let t = target, let c = s.first else { return }
        if ".,!?;:".contains(c) {
            if autoSpace, t.before.hasSuffix(" ") { t.deleteBackward() } else { closeWord(sep: s) ; }
            autoSpace = false; type(s, keepUndo: true)
            if keys.page != .letters, c != ":" { /* как у Apple: остаёмся на цифрах до пробела */ }
        } else {
            autoSpace = false
            if c.isLetter || c == "-" || c == "'" { if let tap { taps.append(tap) } else { taps.append(Tap(x: 9, y: 0)) }; last = nil } else { closeWord(sep: s) }
            type(s)
        }
        if keys.shift == .on { keys.shift = .off }
        if c == "'" , keys.page != .letters { keys.page = .letters }
        updateShift(); refresh()
    }
    private func type(_ s: String, keepUndo: Bool = false) { target?.insert(s); if !keepUndo, !(s.first?.isLetter ?? false) { last = nil } }

    /// Слово закончено: исправляем, учимся, запоминаем для отмены.
    @discardableResult private func closeWord(sep: String = "") -> Bool {
        defer { taps = []; keepLower = false }
        guard let t = target, smart, let c = corrector else { return false }
        let before = t.before, touches = taps.contains { $0.x > 1 } ? nil : taps
        guard let e = c.commit(before, taps: touches, keepLower: keepLower) else { last = nil; learn(before); return false }
        for _ in 0..<e.delete { t.deleteBackward() }
        t.insert(e.insert); last = (e, sep)
        let loud = e.fixes.contains { ![.sentence, .commas, .yo, .names].contains($0) }
        dirty += 1; stats.add { $0.fixes += 1; $0.words += 1; if e.fixes.contains(.shortcut) { $0.saved += max(0, e.shown.count - e.original.count) } }
        strip.celebrate(e.shown, from: e.original, settings); if loud { sound.playFix() }
        if let l = e.switchTo { keys.lang = l; UserDefaults.standard.set(l.rawValue, forKey: "lang"); keys.announceLanguage() }
        return true
    }
    private func learn(_ before: String) {
        guard !settings.eco, let c = corrector else { return }
        let w = before.split { !($0.isLetter || $0 == "-") }.suffix(2).map(String.init); guard let x = w.last, before.hasSuffix(x), x.count > 1, Corrector.script(x) != nil else { return }
        c.memory.learn(word: x, after: w.count > 1 ? w[0] : nil); dirty += 1; stats.add { $0.words += 1 }
        if dirty > 25 { persist() }
    }

    func press(_ k: KeyKind, repeated: Bool) {
        guard let t = target else { return }
        if let q = search {
            switch k {
            case .space: q.set(q.query + " "); if keys.page != .letters { keys.page = .letters }
            case .backspace: if q.query.isEmpty { closePanel(); openEmoji() } else { q.set(String(q.query.dropLast())) }
            case .shift: keys.shift = keys.shift == .off ? .on : .off
            case .page(let p): keys.page = p
            case .globe: switchLanguage()
            case .emoji: closePanel(); openEmoji()
            case .enter: closePanel(); updateShift(); refresh()
            case .char: break
            }
            return
        }
        switch k {
        case .space:
            let now = Date().timeIntervalSince1970, b = t.before
            if smart || !raw, now - lastSpace < 0.4, b.hasSuffix(" "), let p = b.dropLast().last, p.isLetter || p.isNumber || ")»\"".contains(p) {
                t.deleteBackward(); t.insert(". "); lastSpace = 0; last = nil
            } else { closeWord(sep: " "); t.insert(" "); lastSpace = now }
            autoSpace = false; if keys.page != .letters { keys.page = .letters }
        case .enter: closeWord(sep: "\n"); t.insert("\n"); last = nil; autoSpace = false; if keys.page != .letters { keys.page = .letters }
        case .backspace:
            autoSpace = false
            if !repeated, settings.undoBackspace, let l = last, t.before.hasSuffix(l.edit.insert + l.sep), l.edit.fixes.contains(where: { [.typo, .layout, .split, .join, .shortcut, .endings].contains($0) }) { undo(keepSeparator: false); return }
            last = nil; if !taps.isEmpty { taps.removeLast() }
            if repeated, keys.deleteStreak > 20, t.selected == nil {
                var b = t.before; while let c = b.last, c.isWhitespace { t.deleteBackward(); b.removeLast() }
                while let c = b.last, !c.isWhitespace { t.deleteBackward(); b.removeLast() }
                taps = []
            } else { t.deleteBackward() }
        case .shift:
            if keys.shift == .on, wantsShift(t.before) { keepLower = true }
            keys.shift = keys.shift == .off ? .on : .off; if keys.shift == .on { keepLower = false }; refresh(); return
        case .page(let p): keys.page = p; return
        case .globe: switchLanguage()
        case .emoji: closeWord()
            openEmoji(); return
        case .char: return
        }
        updateShift(); refresh()
    }
    func swipeSpace() { switchLanguage(); if settings.haptics { haptic.impactOccurred() }; if search == nil { updateShift(); refresh() } }
    private func switchLanguage() { keys.lang = keys.lang.other; taps = []; UserDefaults.standard.set(keys.lang.rawValue, forKey: "lang"); keys.announceLanguage() }
    func doubleShift() {
        if search != nil { keys.shift = .locked; return }
        if settings.undoShift, last != nil { undo(keepSeparator: true) } else { keys.shift = .locked }
    }
    func longPress(_ k: KeyKind) {
        guard search == nil else { return }
        if case .page = k {
            let q = QuickPanel(); q.show(settings, keys.style); q.onChange = { [weak self] s in self?.settings = s; Store.save(s) }; q.onClose = { [weak self] in self?.closePanel() }
            open(q)
        } else if k == .globe { onSystemKeyboards?() }
    }
    func moveCursor(_ n: Int) { guard search == nil else { return }; target?.move(n); taps = []; last = nil; if settings.haptics { haptic.impactOccurred(intensity: 0.35) } }

    /// Вернуть, как было набрано, и больше так это слово не исправлять.
    func undo(keepSeparator: Bool) {
        guard let t = target, let l = last, t.before.hasSuffix(l.edit.insert + l.sep) else { last = nil; return }
        for _ in 0..<(l.edit.insert.count + l.sep.count) { t.deleteBackward() }
        t.insert(l.edit.removed + (keepSeparator ? l.sep : "")); last = nil; taps = []
        memory.reject(l.edit.keys); dirty += 1; stats.add { $0.undone += 1 }
        if let s = l.edit.switchTo { keys.lang = s.other }
        updateShift(); refresh()
    }

    private func updateShift() {
        guard search == nil, keys.shift != .locked, let b = target?.before else { return }
        let s: KeyboardView.Shift = wantsShift(b) ? .on : .off; if keys.shift != s { keys.shift = s }
    }
    private func wantsShift(_ b: String) -> Bool {
        switch capitalization {
        case .none: return false
        case .allCharacters: return true
        case .words: return settings.sentence && (b.isEmpty || b.last!.isWhitespace)
        default: return !raw && settings.sentence && Corrector.startsSentence(b) && (b.isEmpty || b.last!.isWhitespace || "«\"(“".contains(b.last!))
        }
    }

    // MARK: полоска
    private var pending = false
    /// Подсказки считаем сразу после касания и один раз, сколько бы изменений ни пришло: сама клавиша словарь не ждёт.
    func refresh() { guard !pending else { return }; pending = true; DispatchQueue.main.async { [weak self] in self?.flush() } }
    func flush() {
        guard pending else { return }; pending = false; guard search == nil else { return }
        guard let t = target else { return }
        foresee(t.before)
        if strip.translating { scheduleTranslation(); return }
        suggestions = raw || corrector == nil ? Suggestions() : corrector!.suggest(t.before, lang: keys.lang, taps: taps.contains { $0.x > 1 } ? nil : taps, keepLower: keepLower)
        if keys.shift == .on, suggestions.typed.isEmpty { for i in suggestions.items.indices { suggestions.items[i].text = Corrector.capitalized(suggestions.items[i].text) } }
        var undoWord: String?
        if let l = last, t.before.hasSuffix(l.edit.insert + l.sep), l.edit.original != l.edit.shown { undoWord = l.edit.original }
        strip.invites = settings.translator && t.before.isEmpty && t.after.isEmpty && undoWord == nil
        strip.show(suggestions, undo: undoWord)
    }
    private func tapped(_ a: Strip.Tap) {
        flush(); guard let t = target else { return }
        switch a {
        case .undo: undo(keepSeparator: true)
        case .typed:   // оставить как набрано
            memory.reject([suggestions.typed.lowercased()]); dirty += 1; t.insert(" "); autoSpace = true; taps = []; last = nil; updateShift(); refresh()
        case .item(let i):
            guard suggestions.items.indices.contains(i) else { return }; let s = suggestions.items[i]
            if s.fix { closeWord(sep: " "); t.insert(" ") } else {
                let old = suggestions.typed; for _ in old { t.deleteBackward() }
                t.insert(s.text); taps = []; last = nil
                stats.add { $0.hints += 1; $0.saved += max(0, s.text.count - old.count) }; dirty += 1
                if smart, let c = corrector, let e = c.commit(t.before) { for _ in 0..<e.delete { t.deleteBackward() }; t.insert(e.insert) } else { learn(t.before) }
                t.insert(" ")
            }
            autoSpace = true; updateShift(); refresh()
        case .translate: closeWord(); strip.setTranslating(true, code: settings.translateTo); translation = nil; asked = ""; refresh()
        case .closeTranslate: work?.cancel(); strip.setTranslating(false, code: settings.translateTo); updateShift(); refresh()
        case .language(let c): settings.translateTo = c; Store.save(settings); asked = ""; refresh()
        case .pasteTranslate:
            guard hasNetwork, let s = UIPasteboard.general.string, s.contains(where: \.isLetter) else { strip.setTranslation(hasNetwork ? "Сначала скопируй текст" : Brain.needAccess, ready: false); return }
            translate(String(s.prefix(1500)), reading: true)
        case .applyTranslation:
            guard let r = translation else { return }
            if !r.reading { if t.selected?.isEmpty ?? true { if !t.after.isEmpty { t.move(t.after.count) }; for _ in r.source { t.deleteBackward() } } else { t.deleteBackward() } }
            t.insert(r.text); translation = nil; asked = r.text; taps = []; last = nil; strip.setTranslation("Готово", ready: false); updateShift()
        }
    }

    // MARK: переводчик
    static let needAccess = "Нужен «Полный доступ»: Настройки → Клава → Клавиатуры"
    private var translation: (source: String, text: String, reading: Bool)?, asked = ""
    private func scheduleTranslation() {
        guard let t = target else { return }
        let s = t.selected.flatMap { $0.isEmpty ? nil : $0 } ?? (t.before + t.after)
        guard s != asked else { return }
        work?.cancel(); translation = nil
        guard s.contains(where: \.isLetter) else { strip.setTranslation("Печатай: перевод появится здесь", ready: false); return }
        let w = DispatchWorkItem { [weak self] in self?.translate(s, reading: false) }; work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: w)
    }
    /// Запрос в сеть; в тестах подменяется.
    var fetch: (URLRequest, @escaping (Data?, URLResponse?, Error?) -> Void) -> Void = { r, f in Net.session.dataTask(with: r, completionHandler: f).resume() }
    private var job = 0
    private func translate(_ s: String, reading: Bool) {
        if !reading { asked = s }
        strip.setTranslation("Перевожу…", ready: false); job += 1
        let to = Translator.target(for: s, chosen: settings.translateTo); strip.setCode(to)
        ask(Translator.requests(s, to: to, key: settings.googleKey.trimmingCharacters(in: .whitespacesAndNewlines))[...], s, reading, job, "")
    }
    /// Пробуем адреса Google по очереди, пока один не ответит переводом.
    private func ask(_ rest: ArraySlice<URLRequest>, _ s: String, _ reading: Bool, _ n: Int, _ why: String) {
        guard let r = rest.first else { asked = ""; strip.setTranslation(hasNetwork ? why : Brain.needAccess, ready: false); return }
        fetch(r) { [weak self] d, resp, e in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0, text = code == 200 ? d.flatMap(Translator.parse) : nil
            DispatchQueue.main.async {
                guard let self, self.job == n, self.strip.translating else { return }
                if let text { self.translation = (s, text, reading); self.strip.setTranslation(text, ready: true) }
                else { self.ask(rest.dropFirst(), s, reading, n, e != nil ? "Нет связи с Google. Проверь интернет" : "Google не ответил (\(code)). Попробуй ещё раз") }
            }
        }
    }
}
