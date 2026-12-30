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
    private let hints = Store.hints(), mood = Store.mood()
    private var suggestions = Suggestions(), dirty = 0, work: DispatchWorkItem?
    private let haptic = UIImpactFeedbackGenerator(style: .light)
    /// Полоска подсказок от строки слов до клавиш, слова на линии Apple.
    static func stripHeight(width: CGFloat, compact: Bool) -> CGFloat { !KeyStyle.modern ? 45 : compact ? 46 : width >= 700 ? 46.5 : KeyStyle.latest ? (width >= 410 ? 28.5 : 27.5) : width >= 410 ? 46.5 : 29.5 }
    /// Свой отступ над словами. Система то рисует над чужой клавиатурой 17 pt стекла, то нет, и узнать это клавиатура не может: на настоящем iPhone
    /// в одном и том же Telegram бывает по-разному. Поэтому не угадываем: без стекла полоска не прилипает к краю (панель на 7 pt ниже родной),
    /// со стеклом панель на 10 pt выше, а клавиши в обоих случаях там же, где у Apple.
    static func roof(width: CGFloat, compact: Bool) -> CGFloat { KeyStyle.modern && !compact && width < (KeyStyle.latest ? 700 : 410) ? 10 : 0 }
    static func height(width: CGFloat, compact: Bool) -> CGFloat { roof(width: width, compact: compact) + stripHeight(width: width, compact: compact) + KeyboardView.height(width: width, compact: compact) }
    // MARK: скопированное
    let clip = Clip(); private var clipDenied = false, watch: Timer?
    /// Пока клавиатура на экране, следим, не скопировали ли что-нибудь.
    func watchClipboard(_ on: Bool) {
        watch?.invalidate(); watch = nil; let can = on && hasNetwork && settings.clipboard; strip.clip = can ? clip.state : nil; guard can else { return }
        clip.check(); watch = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.clip.check() }
    }
    private func pasteClip() {
        if !taps.isEmpty { closeWord() }; clip.take { [weak self] s in
            guard let self else { return }; guard case .text(let s) = s else { self.clipDenied = s == .denied; self.refresh(); return }
            self.insertPasted(s)
        }
    }
    private func insertPasted(_ s: String) {
        clipDenied = false; input?.insert(s); pasted = String(s.suffix(60)); taps = []; last = nil; autoSpace = false; updateShift(); refresh()
    }
    /// Вставленное не исправляем: там может быть ссылка, логин или чужие слова.
    private var pasted = ""
    private func isPasted(_ b: String) -> Bool { !pasted.isEmpty && b.hasSuffix(pasted) }
    private func typing() { clipDenied = false }

    var needsGlobe = false { didSet { keys.showsGlobe = needsGlobe || settings.globeKey } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clip.onChange = { [weak self] in guard let self, self.watch != nil else { return }; self.strip.clip = self.clip.state }; keys.delegate = self; strip.onTap = { [weak self] in self?.tapped($0) }; addSubview(strip); addSubview(keys)
        if let r = Store.dictionary(.ru), let e = Store.dictionary(.en) { corrector = Corrector(ru: r, en: e, commas: Store.commas(), tsya: Store.commas("tsya.bin"), slang: Store.slang()) }
        if let c = corrector { DispatchQueue.global(qos: .userInitiated).async { c.warm() } }
        keys.lang = Brain.savedLang
        reload(); apply()
    }
    required init?(coder: NSCoder) { fatalError() }
    override func layoutSubviews() {
        super.layoutSubviews(); let roof = Brain.roof(width: bounds.width, compact: isCompact), h = Brain.stripHeight(width: bounds.width, compact: isCompact) + roof + extra; strip.roof = roof; keys.popup.room = h - 1
        strip.frame = CGRect(x: 0, y: 0, width: bounds.width, height: h); keys.frame = CGRect(x: 0, y: h, width: bounds.width, height: bounds.height - h)
        panel?.frame = panel is EmojiPanel ? bounds : keys.frame; (panel as? EmojiPanel)?.compact = isCompact; search?.frame = strip.frame
    }
    private func open(_ p: UIView) { closePanel(); p.tintColor = keys.style.text; panel = p; addSubview(p); keys.isHidden = true; strip.isHidden = p is EmojiPanel; if p is EmojiPanel { onResize?() }; setNeedsLayout() }
    /// Вернуть клавиши. Панель отпускаем чуть позже: её кнопка ещё дорабатывает своё нажатие.
    func closePanel() { endSearch(); guard let p = panel else { return }; panel = nil; p.removeFromSuperview(); keys.isHidden = false; strip.isHidden = false; if p is EmojiPanel { onResize?(); setNeedsLayout() }; DispatchQueue.main.async { _ = p } }

    // MARK: поиск эмодзи
    /// Пока ищем, клавиши печатают в строку поиска, а не в поле. Клавиатура на это время чуть выше, как у родной.
    private(set) var search: EmojiSearch?
    /// Насколько клавиатура сейчас выше обычного: меню эмодзи и поиск у Apple выше клавиш.
    var extra: CGFloat {
        if search != nil { return EmojiSearch.extra }; guard panel is EmojiPanel, bounds.width > 0 else { return 0 }
        return max(0, EmojiPanel.shape(width: bounds.width, compact: isCompact).height - Brain.height(width: bounds.width, compact: isCompact))
    }
    /// Телефон лежит. Знает контроллер, без него судим по высоте.
    var compact: Bool?
    private var isCompact: Bool { compact ?? (bounds.height - (search == nil ? 0 : EmojiSearch.extra) < 215) }
    var onResize: (() -> Void)?
    private func openEmoji() {
        let e = EmojiPanel(); e.onPick = { [weak self] s in self?.click(); self?.closeWord(); self?.type(s) }; e.onClose = { [weak self] in self?.closePanel(); self?.updateShift(); self?.refresh() }
        e.onDelete = { [weak self] r in if !r { self?.touchDown(.backspace) }; self?.press(.backspace, repeated: r) }; e.onApple = { [weak self] in self?.onSystemKeyboards?() }; e.onSearch = { [weak self, weak e] in if let e { self?.startSearch(e.book) } }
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
    /// Подложка под клавиатурой. Её ставит контроллер: она шире клавиш, когда телефон лежит.
    var backdrop: Backdrop? { didSet { theme() } }
    private func theme() {
        let s = KeyStyle(dark: settings.theme == .dark || (settings.theme == .system && systemDark)); keys.style = s; strip.style = s; (panel as? EmojiPanel)?.paint(s); search?.paint(s); tintColor = s.text
        keys.backgroundColor = s.touchable; strip.backgroundColor = s.touchable
        let solid = settings.theme == .system || s.dark == systemDark ? nil : s.dark ? UIColor(white: 0.13, alpha: 1) : UIColor(red: 0.82, green: 0.835, blue: 0.86, alpha: 1)
        backgroundColor = backdrop == nil ? solid ?? s.touchable : s.touchable; backdrop?.paint(dark: s.dark, solid: solid)
        refresh()
    }
    private var smart: Bool { !raw && corrector != nil && !settings.paused }

    /// Текст поменялся снаружи или курсор передвинули.
    func contextChanged(external: Bool) { checkField(); if external, watch != nil { clip.check() }; if external, draft == nil { taps = []; keepLower = false; autoSpace = false; if let l = last, input?.before.hasSuffix(l.edit.insert + l.sep) != true { last = nil } }; updateShift(); refresh() }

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
        guard smart, let c = corrector, let b = input?.before else { return nil }
        foresee(search?.query ?? b); return c.pick(t, keys.lang, next: ahead.letters, space: space)
    }
    func key(_ s: String, tap: Tap?) {
        if let q = search { q.set(q.query + s); if keys.shift == .on { keys.shift = .off }; return }
        typing(); checkField(); guard let t = input, let c = s.first else { return }
        if ".,!?;:".contains(c) {
            if autoSpace, t.before.hasSuffix(" ") { t.deleteBackward() } else { closeWord(sep: s) ; }
            autoSpace = false; type(s, keepUndo: true)
            if keys.page != .letters, c != ":" { /* как у Apple: остаёмся на цифрах до пробела */ }
        } else {
            autoSpace = false
            if c.isLetter || c == "-" || c == "'" { if let tap { taps.append(tap) } else { taps.append(Tap(x: 9, y: 0)) }; if early { resume(t) }; last = nil; rested() } else { closeWord(sep: s) }
            type(s)
        }
        if keys.shift == .on { keys.shift = .off }
        if c == "'" , keys.page != .letters { keys.page = .letters }
        updateShift(); refresh()
    }
    private func type(_ s: String, keepUndo: Bool = false) { input?.insert(s); if !keepUndo, !(s.first?.isLetter ?? false) { last = nil } }

    /// После последнего слова пробел обычно не ставят, а сразу отправляют. Поэтому, когда палец остановился, исправляем и без пробела,
    /// но только если это уже целое слово с опечаткой, а не его середина.
    static let rest = 0.45
    private var resting: DispatchWorkItem?, early = false
    private func rested() {
        resting?.cancel(); guard smart, search == nil, taps.count > 2 else { return }
        let w = DispatchWorkItem { [weak self] in self?.finishWord() }; resting = w; DispatchQueue.main.asyncAfter(deadline: .now() + Brain.rest, execute: w)
    }
    func finishWord() {
        guard smart, search == nil, panel == nil, !keys.busy, taps.count > 2, let t = input, let c = corrector, !isPasted(t.before), t.selected == nil, t.after.first?.isLetter != true else { return }
        guard let e = c.finish(t.before, taps: taps.contains { $0.x > 1 } ? nil : taps, keepLower: keepLower) else { return }
        put(e, sep: "", in: t); early = true; held = taps; heldLower = keepLower; taps = []; keepLower = false; updateShift(); refresh()
    }

    /// Палец остановился посреди слова, и его уже исправили, а человек печатает дальше: возвращаем набранное, целиком исправим в конце.
    private func resume(_ t: TextTarget) {
        early = false; guard let l = last, l.sep.isEmpty, t.before.hasSuffix(l.edit.insert), let tap = taps.last else { return }
        for _ in 0..<l.edit.insert.count { t.deleteBackward() }
        t.insert(l.edit.removed); taps = held + [tap]; keepLower = heldLower
    }
    private var held: [Tap] = [], heldLower = false

    /// Слово закончено: исправляем, учимся, запоминаем для отмены.
    @discardableResult private func closeWord(sep: String = "") -> Bool {
        resting?.cancel(); defer { taps = []; keepLower = false; early = false }
        guard let t = input, smart, let c = corrector, !isPasted(t.before) else { return false }
        if early, let l = last, t.before.hasSuffix(l.edit.insert) { last = (l.edit, sep); return true }   // уже исправили, пока палец отдыхал
        let before = t.before, touches = taps.contains { $0.x > 1 } ? nil : taps
        guard let e = c.commit(before, taps: touches, keepLower: keepLower) else { last = nil; learn(before); return false }
        put(e, sep: sep, in: t); return true
    }
    private func put(_ e: Edit, sep: String, in t: TextTarget) {
        for _ in 0..<e.delete { t.deleteBackward() }
        t.insert(e.insert); last = (e, sep)
        let loud = e.fixes.contains { ![.sentence, .commas, .yo, .names].contains($0) }
        if !e.fixes.contains(where: Corrector.rewrites.contains) { learn(t.before, count: false) }   // слово не меняли: оно такое, как набрал человек
        dirty += 1; stats.add { $0.fixes += 1; $0.words += 1; if e.fixes.contains(.shortcut) { $0.saved += max(0, e.shown.count - e.original.count) } }
        strip.celebrate(e.shown, from: e.original, settings); if loud { sound.playFix() }
        if let l = e.switchTo { choose(l); keys.announceLanguage() }
    }
    private func learn(_ before: String, count: Bool = true) {
        guard !settings.eco, let c = corrector else { return }
        let w = before.split { !($0.isLetter || $0 == "-") }.suffix(2).map(String.init); guard let x = w.last, before.hasSuffix(x), x.count > 1, Corrector.script(x) != nil else { return }
        c.memory.learn(word: x, after: w.count > 1 ? w[0] : nil); dirty += 1; if count { stats.add { $0.words += 1 } }
        if dirty > 25 { persist() }
    }

    func press(_ k: KeyKind, repeated: Bool) {
        guard let t = input else { return }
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
        typing(); resting?.cancel(); if search == nil, draftTakes(k) { return }
        switch k {
        case .space:
            let now = Date().timeIntervalSince1970, b = t.before
            if settings.dotSpace, !raw, now - lastSpace < 0.4, b.hasSuffix(" "), let p = b.dropLast().last, p.isLetter || p.isNumber || ")»\"".contains(p) {
                t.deleteBackward(); t.insert(". "); lastSpace = 0; last = nil
            } else { closeWord(sep: " "); t.insert(" "); lastSpace = now }
            autoSpace = false; if keys.page != .letters { keys.page = .letters }
        case .enter: closeWord(sep: "\n"); t.insert("\n"); last = nil; autoSpace = false; if keys.page != .letters { keys.page = .letters }
        case .backspace:
            autoSpace = false; if smart { corrector?.erasing(t.before) }
            if !repeated, !early, settings.undoBackspace, let l = last, t.before.hasSuffix(l.edit.insert + l.sep), l.edit.fixes.contains(where: { [.typo, .layout, .split, .join, .shortcut, .endings].contains($0) }) { undo(keepSeparator: false); return }
            last = nil; early = false; resting?.cancel(); if !taps.isEmpty { taps.removeLast() }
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
    private func switchLanguage() { choose(keys.lang.other); taps = []; keys.announceLanguage() }
    /// Язык, который выбрал человек. Поле адреса или почты ставит английский только на время и сюда не пишет.
    static var savedLang: Lang { Lang(rawValue: UserDefaults.standard.string(forKey: "lang") ?? "ru") ?? .ru }
    private func choose(_ l: Lang) { keys.lang = l; UserDefaults.standard.set(l.rawValue, forKey: "lang") }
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
    func moveCursor(_ n: Int) { guard search == nil else { return }; input?.move(n); taps = []; last = nil; if draft != nil { refresh() }; if settings.haptics { haptic.impactOccurred(intensity: 0.35) } }

    /// Вернуть, как было набрано, и больше так это слово не исправлять.
    func undo(keepSeparator: Bool) {
        guard let t = input, let l = last, t.before.hasSuffix(l.edit.insert + l.sep) else { last = nil; return }
        for _ in 0..<(l.edit.insert.count + l.sep.count) { t.deleteBackward() }
        t.insert(l.edit.removed + (keepSeparator ? l.sep : "")); last = nil; taps = []
        memory.reject(l.edit.keys); if l.edit.fixes.contains(where: Corrector.rewrites.contains) { memory.accept(l.edit.original) }; dirty += 1; stats.add { $0.undone += 1 }
        if let s = l.edit.switchTo { choose(s.other) }
        updateShift(); refresh()
    }

    private func updateShift() {
        guard search == nil, keys.shift != .locked, let b = input?.before else { return }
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
        guard let t = input else { return }
        foresee(t.before)
        if strip.translating { scheduleTranslation(); return }
        suggestions = raw || corrector == nil || isPasted(t.before) ? Suggestions() : corrector!.suggest(t.before, lang: keys.lang, taps: taps.contains { $0.x > 1 } ? nil : taps, keepLower: keepLower)
        if settings.emojiHints, !raw, !isPasted(t.before) { feel(t.before) }
        if keys.shift == .on, suggestions.typed.isEmpty { for i in suggestions.items.indices { suggestions.items[i].text = Corrector.capitalized(suggestions.items[i].text) } }
        var undoWord: String?
        if let l = last, t.before.hasSuffix(l.edit.insert + l.sep), l.edit.original != l.edit.shown { undoWord = l.edit.original }
        strip.note = clipDenied ? "iOS не дала: зажми поле и выбери «Вставить»" : nil
        strip.show(suggestions, undo: undoWord)
    }
    /// Эмодзи справа: к самому слову, а если у него своего нет — по смыслу всей фразы.
    private func feel(_ before: String) {
        let typed = suggestions.typed, fix = suggestions.items.first { $0.fix }?.text
        if let h = hints?.suggest(before, fixed: fix) { suggestions.emoji = EmojiBook.favorite(h.emoji); suggestions.drop = h.drop; return }
        // Посреди слова не гадаем: ждём пробела или целого слова. После эмодзи второй раз не предлагаем.
        guard let l = before.last(where: { $0 != " " }), l.isLetter || "!?.…)".contains(l), typed.isEmpty || fix != nil || (typed.count > 2 && corrector?.isKnown(typed, keys.lang) == true) else { return }
        let g = mood?.guess(fix.map { String(before.dropLast(typed.count)) + $0 } ?? before) ?? []; suggestions.emoji = EmojiBook.favorite(g.map(\.emoji)); suggestions.drop = 0
    }
    private func tapped(_ a: Strip.Tap) {
        flush(); guard let t = input else { return }
        switch a {
        case .undo: undo(keepSeparator: true)
        case .typed:   // оставить как набрано
            memory.reject([suggestions.typed.lowercased()]); memory.accept(suggestions.typed); dirty += 1; t.insert(" "); autoSpace = true; taps = []; last = nil; updateShift(); refresh()
        case .item(let i):
            guard suggestions.items.indices.contains(i) else { return }; let s = suggestions.items[i]
            if s.fix { closeWord(sep: " "); t.insert(" ") } else {
                let old = suggestions.typed; for _ in old { t.deleteBackward() }
                t.insert(s.text); taps = []; last = nil; if smart { corrector?.picked(s.text, insteadOf: old) }
                stats.add { $0.hints += 1; $0.saved += max(0, s.text.count - old.count) }; dirty += 1
                if smart, let c = corrector, let e = c.commit(t.before) { for _ in 0..<e.delete { t.deleteBackward() }; t.insert(e.insert) } else { learn(t.before) }
                t.insert(" ")
            }
            autoSpace = true; updateShift(); refresh()
        case .emoji:   // посреди слова эмодзи встаёт вместо него, после пробела — следом, как у Apple
            guard let e = suggestions.emoji else { return }
            let drop = suggestions.drop; if drop == 0, !suggestions.typed.isEmpty { closeWord(sep: " ") } else { resting?.cancel() }   // слово остаётся, значит сначала исправляем его
            for _ in 0..<drop { t.deleteBackward() }
            t.insert((drop > 0 || t.before.last?.isWhitespace != false ? "" : " ") + e + " "); EmojiBook.used(e); taps = []; last = nil; early = false; autoSpace = true; updateShift(); refresh()
        case .clip: pasteClip()
        case .translate: closeWord(); openTranslator()
        case .closeTranslate: closeTranslator()
        case .language(let c):
            settings.translateTo = c; Store.save(settings); asked = nil; shown = nil
            if let r = translation { translate(r.source, reading: true) } else { refresh() }
        case .pasteTranslate:
            guard hasNetwork, let s = UIPasteboard.general.string, s.contains(where: \.isLetter) else { strip.setTranslation(hasNetwork ? "Сначала скопируй текст" : Brain.needAccess, ready: false); return }
            translate(String(s.prefix(1500)), reading: true)
        case .applyTranslation:   // перевод скопированного: он для чтения, в поле встаёт только по касанию
            guard let r = translation, let f = target else { return }
            settle(); f.insert(r.text); resetDraft(keeping: r.text); strip.setTranslation("Готово", ready: false); shown = "|"; updateShift()
        }
    }

    // MARK: переводчик
    static let needAccess = "Нужен «Полный доступ»: Настройки → Клава → Клавиатуры"
    /// Черновик живёт, пока переводчик открыт: печатаем в него, а перевод сам встаёт в поле и обновляется на ходу.
    private(set) var draft: Draft?
    private var input: TextTarget? { draft ?? target }
    private var translation: (source: String, text: String)?   // перевод скопированного текста
    private var put = "", lead = "", lastPut = ""   // что стоит в поле от нас, пробел перед ним, последний готовый перевод
    private var asked: String?, done: String?, shown: String?, failed: String?, wrote: TimeInterval = 0, enterAfter = false

    private func openTranslator() {
        strip.setTranslating(true, code: settings.translateTo); resetDraft(keeping: lastPut)
        guard hasNetwork, let f = target else { strip.setTranslation(Brain.needAccess, ready: false); return }
        let d = Draft(); draft = d; keepLower = false; last = nil
        if let s = f.selected, !s.isEmpty { d.before = s }
        else if lastPut.isEmpty || !f.before.hasSuffix(lastPut) {   // готовый перевод обратно не переводим, пишем дальше после него
            if !f.after.isEmpty { f.move(f.after.count) }; d.before = f.before; put = d.before
        }
        updateShift(); refresh()
    }
    private func closeTranslator() {
        settle(); resetDraft(keeping: put.isEmpty ? lastPut : put); draft = nil; strip.setTranslating(false, code: settings.translateTo); updateShift(); refresh()
    }
    /// Клавиатуру прячут: черновик к другому полю не относится.
    func leave() { guard draft != nil else { return }; settle(); resetDraft(keeping: put.isEmpty ? lastPut : put) }
    /// Перевод не успел прийти, а черновик закрывают: оставляем набранное, чтобы ничего не пропало.
    private func settle() { if let d = draft, done != trimmed(d.text), !trimmed(d.text).isEmpty { write(d.text) } }
    private func resetDraft(keeping t: String) {
        work?.cancel(); job += 1; lastPut = t; put = ""; lead = ""; asked = nil; done = nil; shown = nil; failed = nil; translation = nil; enterAfter = false; taps = []; last = nil
        draft?.before = ""; draft?.after = ""
    }
    private func trimmed(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Сообщение отправили или курсор переставили: то, что в поле, больше не наш перевод. Начинаем новый черновик.
    private func checkField() {
        guard draft != nil, !put.isEmpty, let f = target, Date().timeIntervalSince1970 - wrote > 0.25 else { return }
        let b = f.before; if b.hasSuffix(put) || (!b.isEmpty && put.hasSuffix(b)) { return }   // iOS может отдать только конец длинного текста
        resetDraft(keeping: b.isEmpty ? "" : put); refresh()
    }
    /// Меняем в поле только то, что отличается, чтобы текст не мигал.
    private func write(_ s: String) {
        guard let f = target else { return }
        if put.isEmpty, !s.isEmpty {
            if !(f.selected ?? "").isEmpty { f.deleteBackward(); lead = "" }
            else if let l = f.before.last, !l.isWhitespace, s.first?.isLetter == true { lead = " " } else { lead = "" }
        }
        let new = s.isEmpty ? "" : lead + s, same = zip(put, new).prefix { $0 == $1 }.count, n = put.count - same, was = f.before
        for _ in 0..<n { f.deleteBackward() }
        // в хинди и тайском iOS стирает знак по частям: добираем остаток
        if n > 0, put.unicodeScalars.count > put.count, was.hasSuffix(put), f.before != was {
            let want = was.dropLast(n); var left = 60; while left > 0, f.before.count > want.count || (f.before.count == want.count && f.before != want), f.before.hasPrefix(want.dropLast()) { f.deleteBackward(); left -= 1 }
        }
        if same < new.count { f.insert(String(new.dropFirst(same))) }
        put = new; wrote = Date().timeIntervalSince1970
    }
    /// Клавиши, которые в переводчике работают с самим полем.
    private func draftTakes(_ k: KeyKind) -> Bool {
        guard let d = draft, let f = target else { return false }; checkField()
        switch k {
        case .backspace where d.text.isEmpty: write(""); f.deleteBackward(); refresh(); return true
        case .enter:
            closeWord(sep: "\n"); if keys.page != .letters { keys.page = .letters }
            let s = trimmed(d.text)
            if s.isEmpty || done == s || failed == s { finishEnter() } else { enterAfter = true; work?.cancel(); if asked != s { translate(s, reading: false) } }
            return true
        default: return false
        }
    }
    private func finishEnter() { target?.insert("\n"); resetDraft(keeping: ""); updateShift(); refresh() }

    private func scheduleTranslation() {
        guard let d = draft else { return }
        let s = trimmed(d.text), line = d.before + "|" + d.after
        if line != shown { if shown != nil || !d.text.isEmpty { translation = nil }; shown = line; showDraft() }
        guard s != asked else { return }
        work?.cancel(); enterAfter = false; failed = nil
        if s == done { job += 1; asked = s; return }   // стёрли до уже переведённого: оно и стоит в поле
        guard s.contains(where: \.isLetter) else { job += 1; asked = s; done = s; write(s); showDraft(); return }   // цифры и эмодзи переводить нечего
        let w = DispatchWorkItem { [weak self] in self?.translate(s, reading: false) }; work = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w)
    }
    private func showDraft() {
        guard let d = draft else { return }
        if d.text.isEmpty { strip.setTranslation("Печатай: перевод сам встанет в поле", ready: false) } else { strip.setDraft(d.before, d.after, done: done == trimmed(d.text)) }
    }
    /// Запрос в сеть; в тестах подменяется.
    var fetch: (URLRequest, @escaping (Data?, URLResponse?, Error?) -> Void) -> Void = { r, f in Net.session.dataTask(with: r, completionHandler: f).resume() }
    private var job = 0
    private func translate(_ s: String, reading: Bool) {
        if reading { work?.cancel(); if done != asked { asked = nil }; strip.setTranslation("Перевожу…", ready: false) } else { asked = s }
        translation = nil; job += 1
        let to = Translator.target(for: s, chosen: settings.translateTo); strip.setCode(to)
        ask(Translator.requests(s, to: to, key: settings.googleKey.trimmingCharacters(in: .whitespacesAndNewlines))[...], s, reading, job, "")
    }
    /// Пробуем адреса Google по очереди, пока один не ответит переводом.
    private func ask(_ rest: ArraySlice<URLRequest>, _ s: String, _ reading: Bool, _ n: Int, _ why: String) {
        guard let r = rest.first else {
            if !reading, let d = draft { asked = s; done = nil; failed = s; enterAfter = false; write(d.text) }   // не перевелось: пусть в поле будет хотя бы набранное
            strip.setTranslation(hasNetwork ? why : Brain.needAccess, ready: false); return
        }
        fetch(r) { [weak self] d, resp, e in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0, text = code == 200 ? d.flatMap(Translator.parse) : nil
            DispatchQueue.main.async {
                guard let self, self.job == n, self.strip.translating else { return }
                guard let text else { self.ask(rest.dropFirst(), s, reading, n, e != nil ? "Нет связи с Google. Проверь интернет" : "Google не ответил (\(code)). Попробуй ещё раз"); return }
                if reading { self.translation = (s, text); self.strip.setTranslation(text, ready: true); return }
                self.checkField(); guard self.job == n, let d = self.draft else { return }
                self.write(self.trimmed(text)); self.done = s; self.showDraft()
                if self.enterAfter, self.trimmed(d.text) == s { self.finishEnter() }
            }
        }
    }
}
