import UIKit
import KlavaCore

/// Полоска над клавишами: подсказки, отмена, анимация исправления и переводчик.
final class Strip: UIView {
    enum Tap { case typed, item(Int), emoji, undo, translate, closeTranslate, applyTranslation, pasteTranslate, clip, language(String) }
    var onTap: ((Tap) -> Void)?
    var style = KeyStyle(dark: false) { didSet { recolor() } }
    var showsTranslate = true { didSet { translate.isHidden = !showsTranslate || translating; setNeedsLayout() } }
    /// Вставка скопированного, значок справа. nil — выключена, свежее скопированное значок показывает ярче.
    var clip: Clip.State? { didSet { guard clip != oldValue else { return }; showPaste(from: oldValue) } }
    /// Короткая подсказка вместо слов: например, что iOS не дала вставить. Её собственная кнопка «Вставить» (UIPasteControl) в клавиатуре не рисуется.
    var note: String? { didSet { if note != oldValue { noteLabel.text = note } } }
    private(set) var translating = false
    private let translate = UIButton(type: .system), insert = UIButton(type: .system), noteLabel = UILabel(), slots = (0..<3).map { _ in UIButton(type: .custom) }, lines = (0..<2).map { _ in UIView() }
    private let back = UIView(), effect = EffectView()
    private var actions: [Tap?] = [nil, nil, nil], marked = -1, drawn = ["", "", ""]   // drawn: что уже нарисовано, чтобы не перекладывать кнопки зря
    // переводчик
    private let bar = UIView(), langButton = UIButton(type: .system), result = UIButton(type: .custom), paste = UIButton(type: .system), close = UIButton(type: .system), langs = UIScrollView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        back.layer.cornerRadius = KeyStyle.modern ? 9 : 6; back.isHidden = true; addSubview(back)
        for (i, s) in slots.enumerated() {
            s.titleLabel?.font = .systemFont(ofSize: Strip.words); s.titleLabel?.lineBreakMode = .byTruncatingMiddle; s.titleLabel?.adjustsFontSizeToFitWidth = true; s.titleLabel?.minimumScaleFactor = Strip.least; s.titleLabel?.baselineAdjustment = .alignCenters
            s.addAction(UIAction { [weak self] _ in if let a = self?.actions[i] { self?.onTap?(a) } }, for: .touchUpInside); addSubview(s)
        }
        lines.forEach(addSubview); effect.isUserInteractionEnabled = false; addSubview(effect)
        noteLabel.font = .systemFont(ofSize: 15); noteLabel.textAlignment = .center; noteLabel.adjustsFontSizeToFitWidth = true; noteLabel.minimumScaleFactor = 0.7; noteLabel.isHidden = true; addSubview(noteLabel)
        func icon(_ b: UIButton, _ n: String, _ l: String, _ t: Tap) {
            b.setImage(EmojiIcons.image(n), for: .normal); b.accessibilityLabel = l; b.addAction(UIAction { [weak self] _ in self?.onTap?(t) }, for: .touchUpInside)
        }
        icon(translate, "translate", "Переводчик", .translate); addSubview(translate)
        icon(insert, "paste", "Вставить скопированное", .clip); insert.isHidden = true; addSubview(insert)
        icon(paste, "paste", "Перевести скопированное", .pasteTranslate); icon(close, "close", "Закрыть переводчик", .closeTranslate)
        langButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        langButton.addAction(UIAction { [weak self] _ in self?.langs.isHidden.toggle(); self?.result.isHidden = self?.langs.isHidden == false }, for: .touchUpInside)
        result.titleLabel?.font = .systemFont(ofSize: 15); result.titleLabel?.numberOfLines = 2; result.titleLabel?.lineBreakMode = .byTruncatingHead; result.contentHorizontalAlignment = .left
        result.addAction(UIAction { [weak self] _ in self?.onTap?(.applyTranslation) }, for: .touchUpInside); result.layer.cornerRadius = 8
        var x: CGFloat = 0
        for l in Translator.languages {
            let b = UIButton(type: .system); b.setTitle(l.name, for: .normal); b.titleLabel?.font = .systemFont(ofSize: 15); b.sizeToFit(); b.frame = CGRect(x: x, y: 0, width: b.bounds.width + 20, height: 40); x += b.bounds.width
            b.addAction(UIAction { [weak self] _ in self?.langs.isHidden = true; self?.result.isHidden = false; self?.onTap?(.language(l.code)) }, for: .touchUpInside); langs.addSubview(b)
        }
        langs.contentSize = CGSize(width: x, height: 40); langs.showsHorizontalScrollIndicator = false; langs.isHidden = true
        [langButton, result, paste, close, langs].forEach(bar.addSubview); bar.isHidden = true; addSubview(bar)
        recolor()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func recolor() {
        let c = style.text
        back.backgroundColor = style.dark ? UIColor(white: 1, alpha: 0.22) : UIColor(white: 1, alpha: 0.9)
        lines.forEach { $0.backgroundColor = c.withAlphaComponent(0.18) }
        [translate, paste, close, langButton].forEach { $0.tintColor = c.withAlphaComponent(0.75) }
        noteLabel.textColor = c.withAlphaComponent(0.6); paintPaste()
        langs.subviews.compactMap { $0 as? UIButton }.forEach { $0.tintColor = c }
        result.setTitleColor(c, for: .normal); result.backgroundColor = style.dark ? UIColor(white: 1, alpha: 0.12) : UIColor(white: 1, alpha: 0.7)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        // Низкая полоска iOS 26: содержимое чуть выше середины, ближе к строке подсказок Apple. Касания ловит вся высота.
        let W = bounds.width, H = bounds.height - roof, low = H < 40, lift: CGFloat = low ? 3 : 0, C = H - lift, left: CGFloat = showsTranslate ? Strip.side : 0, right: CGFloat = clip == nil ? 0 : Strip.side
        // Оба значка на одном расстоянии от краёв, над серединами крайних клавиш.
        translate.frame = CGRect(x: 0, y: 0, width: Strip.side + 4, height: bounds.height); insert.frame = CGRect(x: W - Strip.side - 4, y: 0, width: Strip.side + 4, height: bounds.height)
        noteLabel.frame = CGRect(x: left + 6, y: roof, width: W - left - right - 12, height: C)
        let w = (W - left - right) / 3
        for (i, s) in slots.enumerated() { s.frame = CGRect(x: left + w * CGFloat(i), y: 0, width: w, height: bounds.height) }
        let line = low ? C - 4 : H * 0.48, pad: CGFloat = low ? 0 : 5
        for (i, l) in lines.enumerated() { l.frame = CGRect(x: left + w * CGFloat(i + 1), y: roof + (C - line) / 2, width: 1, height: line) }
        back.frame = CGRect(x: left + w + 3, y: roof + pad, width: w - 6, height: C - pad * 2); effect.frame = CGRect(x: left + w, y: roof, width: w, height: C)
        [translate, insert, langButton, close, paste].forEach { $0.contentEdgeInsets = UIEdgeInsets(top: roof, left: 0, bottom: lift, right: 0) }
        slots.forEach { $0.contentEdgeInsets = UIEdgeInsets(top: roof, left: Strip.gap, bottom: lift, right: Strip.gap) }
        if abs(w - slotWidth) > 0.5 { slotWidth = w; if let l = latest { show(l.0, undo: l.1) } }
        bar.frame = bounds
        langButton.frame = CGRect(x: 4, y: 0, width: 52, height: bounds.height); close.frame = insert.frame; paste.frame = CGRect(x: W - 84, y: 0, width: 36, height: bounds.height)
        result.frame = CGRect(x: 58, y: roof + (low ? 0 : 4), width: W - 146, height: low ? C : H - 8); fitResult(); langs.frame = CGRect(x: 58, y: roof + (C - 40) / 2, width: W - 146, height: 40)
        result.titleEdgeInsets = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
    }

    /// Столько места у края занимает значок; его середина в 23 pt от края.
    private static let side: CGFloat = 42
    /// Размер слов в подсказках. У Apple 17, но мелковато.
    static let words: CGFloat = 20
    /// Размер эмодзи: на вид он ростом с заглавные буквы рядом.
    static let face: CGFloat = 24
    /// Просвет между словом и чертой; самый мелкий общий размер; насколько ещё может ужаться одно длинное слово.
    static let gap: CGFloat = 8, small: CGFloat = 17, least: CGFloat = 0.7
    private var slotWidth: CGFloat = 0, latest: (Suggestions, String?)?, middle = ""
    /// Общий размер для трёх слов: иначе короткое стоит рядом с длинным вдвое крупнее, и строка пляшет.
    static func size(_ widths: [CGFloat], room: CGFloat) -> CGFloat {
        guard room > 0, let m = widths.max(), m > room else { return words }
        return max(small, (words * room / m * 2).rounded(.down) / 2)
    }
    /// Стрелка возврата: ростом с буквы и на их строке.
    private static func arrow(_ f: UIFont, _ c: UIColor) -> NSAttributedString {
        guard let i = UIImage(systemName: "arrow.uturn.backward", withConfiguration: UIImage.SymbolConfiguration(pointSize: f.pointSize * 0.78, weight: .medium))?.withTintColor(c, renderingMode: .alwaysOriginal) else { return NSAttributedString(string: "") }
        let a = NSTextAttachment(); a.image = i; a.bounds = CGRect(x: 0, y: (f.xHeight - i.size.height) / 2, width: i.size.width, height: i.size.height); return NSAttributedString(attachment: a)
    }
    /// Пустое место над содержимым. Касания там тоже наши.
    var roof: CGFloat = 0 { didSet { if roof != oldValue { setNeedsLayout() } } }
    var sideIcons: [CGRect] { [translate.frame, insert.frame] }; var slotFrames: [CGRect] { slots.map(\.frame) }; var textMidY: CGFloat { back.frame.midY }; var showsMiddle: Bool { !slots[1].isHidden }; var emoji: String? { latest?.0.emoji }
    private func paintPaste() { insert.tintColor = style.text.withAlphaComponent(clip == .fresh ? 1 : clip == .old ? 0.75 : 0.3) }
    private func showPaste(from old: Clip.State?) {
        insert.isHidden = clip == nil || translating; insert.accessibilityValue = clip == .empty ? "пусто" : "есть текст"; paintPaste(); if (old == nil) != (clip == nil) { setNeedsLayout() }
        guard clip == .fresh, old != nil, !insert.isHidden else { return }   // только что скопировали: значок один раз подпрыгивает
        insert.transform = CGAffineTransform(scaleX: 1.35, y: 1.35); UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.45, initialSpringVelocity: 0, options: .allowUserInteraction) { self.insert.transform = .identity }
    }

    /// undo — слово, которое можно вернуть; ghost — хвост, который допишет касание.
    func show(_ s: Suggestions, undo: String?) {
        latest = (s, undo); if effect.playing, !s.typed.isEmpty, s.typed.lowercased() != effect.word.lowercased() { effect.finish() }   // печатает дальше: подсказки важнее красоты
        var texts: [(text: String, tail: String, back: Bool)?] = [nil, nil, nil]; actions = [nil, nil, nil]; marked = -1
        var items = Array(s.items.enumerated())
        if let undo { texts[0] = (undo, "", true); actions[0] = .undo }
        if let i = items.firstIndex(where: { $0.element.fix }) {
            if undo == nil || !s.typed.isEmpty { texts[0] = ("«" + s.typed + "»", "", false); actions[0] = .typed }
            texts[1] = (items[i].element.text, "", false); actions[1] = .item(items[i].offset); marked = 1; items.remove(at: i)
        } else if let g = s.ghost, let i = items.firstIndex(where: { $0.element.text == s.typed + g }) {
            texts[1] = (s.typed, g, false); actions[1] = .item(items[i].offset); items.remove(at: i)
        }
        if let e = s.emoji { texts[2] = (e, "", false); actions[2] = .emoji }   // справа, как у Apple
        for k in [1, 0, 2] where actions[k] == nil && !items.isEmpty { let i = items.removeFirst(); texts[k] = (i.element.text, "", false); actions[k] = .item(i.offset) }
        middle = texts[1].map { $0.text + $0.tail } ?? ""
        let big = UIFont.systemFont(ofSize: Strip.words), room = slotWidth - 2 * Strip.gap, c = style.text
        let f = big.withSize(Strip.size(texts.enumerated().compactMap { n, t in n == 2 && s.emoji != nil ? nil : t.map { (($0.text + $0.tail) as NSString).size(withAttributes: [.font: big]).width + ($0.back ? 22 : $0.tail.isEmpty ? 0 : 18) } }, room: room))
        for (i, b) in slots.enumerated() {
            let k = texts[i].map { "\($0.text)|\($0.tail)|\($0.back)|\(style.dark)|\(f.pointSize)" } ?? ""
            if drawn[i] != k {
                drawn[i] = k; func t(_ x: String, _ a: CGFloat = 1) -> NSAttributedString { NSAttributedString(string: x, attributes: [.font: f, .foregroundColor: c.withAlphaComponent(a)]) }
                let m = NSMutableAttributedString(string: ""); if let x = texts[i] {
                    if x.back { m.append(Strip.arrow(f, c)); m.append(t("\u{2009}")) }; m.append(t(x.text))
                    if !x.tail.isEmpty { m.append(t(x.tail, 0.45)); m.append(NSAttributedString(string: "  ⇥", attributes: [.font: f.withSize(f.pointSize * 0.75), .foregroundColor: c.withAlphaComponent(0.45)])) }
                }
                b.setAttributedTitle(texts[i] == nil ? nil : m, for: .normal); if i == 2, let e = s.emoji { b.setAttributedTitle(NSAttributedString(string: e, attributes: [.font: big.withSize(Strip.face)]), for: .normal) }
                b.accessibilityLabel = texts[i].map { $0.back ? "Вернуть " + $0.text : $0.text + $0.tail }
            }
            b.isHidden = translating || (i == 1 && effect.playing)
        }
        if !effect.playing { showPill() }; lines.forEach { $0.isHidden = translating }
        let told = note != nil && !translating && !effect.playing; noteLabel.isHidden = !told
        if told { slots.forEach { $0.isHidden = true }; lines.forEach { $0.isHidden = true }; back.isHidden = true }
    }
    private func showPill() { back.layer.removeAllAnimations(); back.alpha = 1; back.isHidden = marked < 0 || translating }
    /// Исправление: буквы переезжают на свои места прямо в средней ячейке, потом на их месте мягко проступают новые подсказки.
    func celebrate(_ word: String, from old: String, _ s: Settings) {
        guard !translating, s.effect != .none, !s.eco else { return }
        noteLabel.isHidden = true; layoutIfNeeded(); let there = marked == 1 && !slots[1].isHidden && middle == word; slots[1].isHidden = true
        UIView.animate(withDuration: 0.25, delay: 0, options: .beginFromCurrentState) { self.back.alpha = 0 }
        effect.play(word, from: old, s, base: style.text, settled: there, fontSize: slots[1].titleLabel?.font.map { max(Strip.small, min(Strip.words, there ? $0.pointSize : Strip.words)) } ?? Strip.words) { [weak self] in
            guard let self else { return }; self.showPill(); let b = self.slots[1]; b.isHidden = self.translating; guard !b.isHidden else { return }
            b.alpha = 0; self.back.alpha = 0; UIView.animate(withDuration: 0.2, delay: 0.04, options: [.allowUserInteraction, .curveEaseOut]) { b.alpha = 1; self.back.alpha = 1 }
        }
    }
    func setTranslating(_ on: Bool, code: String) {
        translating = on; bar.isHidden = !on; noteLabel.isHidden = on || note == nil; insert.isHidden = on || clip == nil; translate.isHidden = on || !showsTranslate; slots.forEach { $0.isHidden = on }; lines.forEach { $0.isHidden = on }; if on { back.isHidden = true; effect.stop(); slots[1].alpha = 1 }
        langs.isHidden = true; result.isHidden = false; setTranslation("Печатай: перевод сам встанет в поле", ready: false); setCode(code)
    }
    /// Синяя галочка: перевод набранного уже в поле. У скопированного текста она ставит перевод в поле по касанию.
    private static let insertIcon = UIImage(systemName: "checkmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17))?.withTintColor(.systemBlue, renderingMode: .alwaysOriginal)
    func setCode(_ c: String) { langButton.setTitle("→ " + c.prefix(2).uppercased(), for: .normal) }
    /// В низкой полоске две строки обычного размера не помещаются: длинный перевод показываем мельче, чтобы он был виден целиком.
    private func fitResult() {
        guard let t = result.title(for: .normal) else { return }
        let big = UIFont.systemFont(ofSize: 15), room = result.bounds.width - 16 - (result.image(for: .normal) == nil ? 0 : 24)
        result.titleLabel?.font = bounds.height - roof < 40 && (t as NSString).size(withAttributes: [.font: big]).width > room ? .systemFont(ofSize: 11) : big
    }
    /// Что набрано в переводчике, с курсором.
    func setDraft(_ before: String, _ after: String, done: Bool) { setTranslation(before + "|" + after, ready: done); result.isEnabled = false; result.alpha = 1 }
    func setTranslation(_ s: String, ready: Bool) { defer { fitResult() }; result.setTitle(s, for: .normal); result.setImage(ready ? Strip.insertIcon : nil, for: .normal); result.alpha = ready ? 1 : 0.55; result.isEnabled = ready; result.setTitleColor(style.text, for: .disabled) }
}

/// Исправленное слово: верные буквы остаются и съезжаются, лишние тают, новые проступают цветом. Стиль добавляет к этому свой штрих.
final class EffectView: UIView {
    private(set) var playing = false; private(set) var word = ""
    private var token = 0, done: (() -> Void)?
    static func color(_ s: Settings, _ base: UIColor, _ shift: Double = 0) -> UIColor {
        guard s.saturation > 0.03 else { return base }
        var h = (s.hue + shift * s.spread * 0.3).truncatingRemainder(dividingBy: 1); if h < 0 { h += 1 }
        return UIColor(hue: h, saturation: s.saturation, brightness: 1, alpha: 1)
    }
    /// Какая буква старого слова стала какой в новом: самая длинная общая цепочка. nil — буква новая.
    static func match(_ old: [Character], _ new: [Character]) -> [Int?] {
        var t = [[Int]](repeating: [Int](repeating: 0, count: new.count + 1), count: old.count + 1)
        for i in stride(from: old.count - 1, through: 0, by: -1) { for j in stride(from: new.count - 1, through: 0, by: -1) { t[i][j] = old[i] == new[j] ? t[i + 1][j + 1] + 1 : max(t[i + 1][j], t[i][j + 1]) } }
        var r = [Int?](repeating: nil, count: new.count), i = 0, j = 0
        while i < old.count, j < new.count { if old[i] == new[j] { r[j] = i; i += 1; j += 1 } else if t[i + 1][j] >= t[i][j + 1] { i += 1 } else { j += 1 } }
        return r
    }
    private func wipe() { subviews.forEach { $0.removeFromSuperview() }; layer.removeAllAnimations(); alpha = 1 }
    func stop() { token += 1; playing = false; done = nil; wipe() }
    /// Растворить слово; под ним уже проступает то, что должно быть на его месте.
    func finish() {
        guard playing else { return }; token += 1; playing = false; let mine = token, d = done; done = nil
        UIView.animate(withDuration: 0.18, delay: 0, options: [.beginFromCurrentState, .curveEaseIn], animations: { self.alpha = 0 }) { [weak self] _ in if self?.token == mine { self?.wipe() } }
        d?()
    }

    /// settled — новое слово уже стояло на этом месте: буквы не двигаем, только подсвечиваем исправленное.
    func play(_ word: String, from old: String, _ s: Settings, base: UIColor, settled: Bool = false, fontSize: CGFloat = Strip.words, done: (() -> Void)? = nil) {
        stop(); guard bounds.width > 20, bounds.height > 5, !word.isEmpty else { done?(); return }
        playing = true; self.word = word; self.done = done; clipsToBounds = true; isAccessibilityElement = false
        let mine = token, T = max(0.45, s.speed), calm = UIAccessibility.isReduceMotionEnabled, room = bounds.width - 2 * Strip.gap, full = UIFont.systemFont(ofSize: fontSize)
        let new = Array(word), was = Array(old), from = EffectView.match(Array(old.lowercased()), Array(word.lowercased())), same = from.count == new.count
        func width(_ c: ArraySlice<Character>, _ f: UIFont) -> CGFloat { (String(c) as NSString).size(withAttributes: [.font: f]).width }
        let font = full.withSize(fontSize * max(0.5, min(1, room / max(1, width(new[...], full))))), left = (bounds.width - width(new[...], font)) / 2, oldLeft = (bounds.width - width(was[...], font)) / 2
        let part = CGFloat(fontSize / Strip.words), move = min(0.34, T * 0.4), start = CACurrentMediaTime()
        func add(_ l: CALayer, _ path: String, _ v: [Any], _ k: [NSNumber]? = nil, delay: Double = 0, dur: Double) {
            let a = CAKeyframeAnimation(keyPath: path); a.values = v; a.keyTimes = k; a.duration = dur; a.beginTime = start + delay; a.fillMode = .both; a.isRemovedOnCompletion = false
            a.timingFunctions = (1..<v.count).map { _ in CAMediaTimingFunction(name: .easeInEaseOut) }; l.add(a, forKey: path)
        }
        /// Буква на том месте, где она стоит в целом слове: с теми же просветами, что и в обычной надписи.
        func letter(_ c: ArraySlice<Character>, _ i: Int, _ x0: CGFloat, _ color: UIColor) -> UILabel {
            let l = UILabel(); l.text = String(c[i]); l.font = font; l.textColor = color; l.clipsToBounds = false
            l.frame = CGRect(x: x0 + width(c[..<i], font), y: 0, width: width(c[i...i], font) + 1, height: bounds.height); return l
        }
        let changed = new.indices.filter { !same || from[$0] == nil }, all = s.effect == .wave || s.effect == .glint || changed.isEmpty
        for i in new.indices where new[i] != " " {
            let u = Double(i) / Double(max(1, new.count - 1)), fresh = !same || from[i] == nil, tint = s.saturation > 0.03 ? EffectView.color(s, base, u - 0.5) : .systemBlue
            let l = letter(new[...], i, left, base); addSubview(l)
            if !settled {
                if fresh || calm { add(l.layer, "opacity", [0, 1], delay: calm ? 0 : move * 0.35, dur: move * 0.8); if !calm { add(l.layer, "transform.translation.y", [5 * part, 0], delay: move * 0.35, dur: move * 0.8) } }
                else if same, let k = from[i] { let d = oldLeft + width(was[..<k], font) - l.frame.minX; if abs(d) > 0.3 { add(l.layer, "transform.translation.x", [d, 0], dur: move) } }
            }
            guard fresh || all else { continue }
            // цвет: вторая такая же буква поверх, она проступает и тает
            let c = UILabel(frame: l.bounds); c.text = l.text; c.font = font; c.textColor = tint; c.clipsToBounds = false; c.alpha = 0; l.addSubview(c)
            let sweep = s.effect == .glint || s.effect == .wave ? u * T * 0.4 : 0, long = T - sweep - (s.effect == .glint ? T * 0.2 : 0)
            add(c.layer, "opacity", [0, 1, 1, 0], [0, 0.25, 0.5, 1], delay: sweep, dur: long)
            if s.effect == .glow || s.effect == .glint {
                c.layer.shadowColor = tint.cgColor; c.layer.shadowOffset = .zero; c.layer.shadowRadius = (2 + 5 * s.glowSize) * part; c.layer.shadowOpacity = 0.55
            }
            if s.effect == .wave, !calm { add(l.layer, "transform.translation.y", [0, -3.5 * part, 0], delay: sweep, dur: T * 0.45) }
        }
        // лишние буквы: тают на своём месте; у «духа» всплывает всё старое слово
        if !settled || s.effect == .ghost {
            let used = Set(same ? from.compactMap { $0 } : []), up: CGFloat = calm ? 0 : s.effect == .ghost ? -11 * part : settled ? 0 : 3 * part
            for i in was.indices where was[i] != " " && (s.effect == .ghost || !used.contains(i)) {
                let g = letter(was[...], i, oldLeft, base); addSubview(g); let d = s.effect == .ghost ? T * 0.6 : move * 0.6
                add(g.layer, "opacity", [s.effect == .ghost ? 0.5 : 0.8, 0], dur: d); if up != 0 { add(g.layer, "transform.translation.y", [0, up], dur: d) }
            }
        }
        if s.effect == .sparks, !calm {
            for i in 0..<12 {
                let k = changed.isEmpty ? new.indices.randomElement()! : changed[i % changed.count], x = left + width(new[..<k], font) + width(new[k...k], font) / 2, d = CGFloat.random(in: 1.5...3) * part
                let v = UIView(frame: CGRect(x: x, y: bounds.midY, width: d, height: d)); v.layer.cornerRadius = d / 2; v.backgroundColor = s.saturation > 0.03 ? EffectView.color(s, base, Double(i) / 12 - 0.5) : .systemBlue; addSubview(v)
                UIView.animate(withDuration: T * Double.random(in: 0.5...0.9), delay: 0, options: .curveEaseOut) { v.transform = CGAffineTransform(translationX: .random(in: -22...22) * part, y: .random(in: -11...11) * part); v.alpha = 0 }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + T) { [weak self] in guard let self, self.token == mine else { return }; self.finish() }
    }
}
