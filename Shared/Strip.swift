import UIKit
import KlavaCore

/// Полоска над клавишами: подсказки, отмена, анимация исправления и переводчик.
final class Strip: UIView {
    enum Tap { case typed, item(Int), undo, translate, closeTranslate, applyTranslation, pasteTranslate, clip, language(String) }
    var onTap: ((Tap) -> Void)?
    var style = KeyStyle(dark: false) { didSet { recolor() } }
    var showsTranslate = true { didSet { translate.isHidden = !showsTranslate || translating; setNeedsLayout() } }
    /// Вставка скопированного, значок справа. nil — выключена, свежее скопированное значок показывает ярче.
    var clip: Clip.State? { didSet { guard clip != oldValue else { return }; showPaste(from: oldValue) } }
    /// iOS не отдала скопированное. Вместо подсказок показываем её собственную кнопку «Вставить»: ей разрешение не нужно.
    var asks = false { didSet { if asks != oldValue { askSystem() } } }
    var onPasted: ((String) -> Void)?
    private let systemPaste = UIView()
    private(set) var translating = false
    private let translate = UIButton(type: .system), insert = UIButton(type: .system), slots = (0..<3).map { _ in UIButton(type: .custom) }, lines = (0..<2).map { _ in UIView() }
    private let back = UIView(), effect = EffectView()
    private var actions: [Tap?] = [nil, nil, nil], marked = -1, drawn = ["", "", ""]   // drawn: что уже нарисовано, чтобы не перекладывать кнопки зря
    // переводчик
    private let bar = UIView(), langButton = UIButton(type: .system), result = UIButton(type: .custom), paste = UIButton(type: .system), close = UIButton(type: .system), langs = UIScrollView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        back.layer.cornerRadius = KeyStyle.modern ? 9 : 6; back.isHidden = true; addSubview(back)
        for (i, s) in slots.enumerated() {
            s.titleLabel?.font = .systemFont(ofSize: 17); s.titleLabel?.lineBreakMode = .byTruncatingMiddle; s.titleLabel?.adjustsFontSizeToFitWidth = true; s.titleLabel?.minimumScaleFactor = 0.7
            s.addAction(UIAction { [weak self] _ in if let a = self?.actions[i] { self?.onTap?(a) } }, for: .touchUpInside); addSubview(s)
        }
        lines.forEach(addSubview); effect.isUserInteractionEnabled = false; addSubview(effect)
        systemPaste.isHidden = true; addSubview(systemPaste)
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
        paintPaste()
        langs.subviews.compactMap { $0 as? UIButton }.forEach { $0.tintColor = c }
        result.setTitleColor(c, for: .normal); result.backgroundColor = style.dark ? UIColor(white: 1, alpha: 0.12) : UIColor(white: 1, alpha: 0.7)
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        // Низкая полоска iOS 26: содержимое чуть выше середины, ближе к строке подсказок Apple. Касания ловит вся высота.
        let W = bounds.width, H = bounds.height - roof, low = H < 40, lift: CGFloat = low ? 3 : 0, C = H - lift, left: CGFloat = showsTranslate ? Strip.side : 0, right: CGFloat = clip == nil ? 0 : Strip.side
        // Оба значка на одном расстоянии от краёв, над серединами крайних клавиш.
        translate.frame = CGRect(x: 0, y: 0, width: Strip.side + 4, height: H); insert.frame = CGRect(x: W - Strip.side - 4, y: 0, width: Strip.side + 4, height: H)
        let tall = min(C, 32), broad = min(150, W - left - right - 12); systemPaste.frame = CGRect(x: left + (W - left - right - broad) / 2, y: (C - tall) / 2, width: broad, height: tall); systemPaste.subviews.first?.frame = systemPaste.bounds
        let w = (W - left - right) / 3
        for (i, s) in slots.enumerated() { s.frame = CGRect(x: left + w * CGFloat(i) + 5, y: 0, width: w - 10, height: H) }
        let line = low ? C - 4 : H * 0.48, pad: CGFloat = low ? 0 : 5
        for (i, l) in lines.enumerated() { l.frame = CGRect(x: left + w * CGFloat(i + 1), y: (C - line) / 2, width: 1, height: line) }
        back.frame = CGRect(x: left + w + 3, y: pad, width: w - 6, height: C - pad * 2); effect.frame = CGRect(x: left + w, y: 0, width: w, height: C)
        (slots + [translate, insert, langButton, close, paste]).forEach { $0.contentEdgeInsets = UIEdgeInsets(top: roof, left: 0, bottom: lift, right: 0); $0.frame.size.height = bounds.height }
        ([systemPaste, back, effect] + lines).forEach { $0.frame.origin.y += roof }; bar.frame = bounds
        langButton.frame = CGRect(x: 4, y: 0, width: 52, height: bounds.height); close.frame = insert.frame; paste.frame = CGRect(x: W - 84, y: 0, width: 36, height: bounds.height)
        result.frame = CGRect(x: 58, y: low ? 0 : 4, width: W - 146, height: low ? C : H - 8); fitResult(); langs.frame = CGRect(x: 58, y: (C - 40) / 2, width: W - 146, height: 40)
        result.frame.origin.y += roof; langs.frame.origin.y += roof
        result.titleEdgeInsets = UIEdgeInsets(top: 0, left: 8, bottom: 0, right: 8)
    }

    /// Столько места у края занимает значок; его середина в 23 pt от края.
    private static let side: CGFloat = 42
    /// Пустое место над содержимым, когда система не рисует своё стекло. Касания там тоже наши.
    var roof: CGFloat = 0 { didSet { if roof != oldValue { setNeedsLayout() } } }
    var sideIcons: [CGRect] { [translate.frame, insert.frame] }; var slotFrames: [CGRect] { slots.map(\.frame) }; var textMidY: CGFloat { back.frame.midY }
    private func paintPaste() { insert.tintColor = style.text.withAlphaComponent(clip == .fresh ? 1 : clip == .old ? 0.75 : 0.3) }
    private func showPaste(from old: Clip.State?) {
        insert.isHidden = clip == nil || translating; insert.accessibilityValue = clip == .empty ? "пусто" : "есть текст"; paintPaste(); if (old == nil) != (clip == nil) { setNeedsLayout() }
        guard clip == .fresh, old != nil, !insert.isHidden else { return }   // только что скопировали: значок один раз подпрыгивает
        insert.transform = CGAffineTransform(scaleX: 1.35, y: 1.35); UIView.animate(withDuration: 0.5, delay: 0, usingSpringWithDamping: 0.45, initialSpringVelocity: 0, options: .allowUserInteraction) { self.insert.transform = .identity }
    }

    private func askSystem() {
        #if canImport(os)
        systemPaste.subviews.forEach { $0.removeFromSuperview() }
        if asks {
            let f = UIPasteControl.Configuration(); f.displayMode = .iconAndLabel; f.cornerStyle = .capsule; f.baseBackgroundColor = .systemBlue; f.baseForegroundColor = .white
            let b = UIPasteControl(configuration: f); pasteConfiguration = UIPasteConfiguration(forAccepting: NSString.self); b.target = self; b.frame = systemPaste.bounds; systemPaste.addSubview(b)
        }
        #endif
    }
    #if canImport(os)
    override func paste(itemProviders: [NSItemProvider]) {
        guard let p = itemProviders.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return }
        _ = p.loadObject(ofClass: NSString.self) { [weak self] x, _ in let s = x as? String; DispatchQueue.main.async { if let s { self?.onPasted?(s) } } }
    }
    #endif

    /// undo — слово, которое можно вернуть; ghost — хвост, который допишет касание.
    func show(_ s: Suggestions, undo: String?) {
        var titles: [NSAttributedString?] = [nil, nil, nil]; actions = [nil, nil, nil]; marked = -1; var ghost = false
        let f = UIFont.systemFont(ofSize: 17), c = style.text
        func t(_ x: String, _ a: CGFloat = 1) -> NSAttributedString { NSAttributedString(string: x, attributes: [.font: f, .foregroundColor: c.withAlphaComponent(a)]) }
        var items = Array(s.items.enumerated())
        if let undo { titles[0] = t("↩︎ " + undo); actions[0] = .undo }
        if let i = items.firstIndex(where: { $0.element.fix }) {
            if undo == nil || !s.typed.isEmpty { titles[0] = t("«" + s.typed + "»"); actions[0] = .typed }
            titles[1] = t(items[i].element.text); actions[1] = .item(items[i].offset); marked = 1; items.remove(at: i)
        } else if let g = s.ghost {
            let m = NSMutableAttributedString(attributedString: t(s.typed)); m.append(t(g, 0.45)); m.append(NSAttributedString(string: "  ⇥", attributes: [.font: UIFont.systemFont(ofSize: 13), .foregroundColor: c.withAlphaComponent(0.45)]))
            titles[1] = m; ghost = true
            if let i = items.firstIndex(where: { $0.element.text == s.typed + g }) { actions[1] = .item(items[i].offset); items.remove(at: i) } else { titles[1] = nil; ghost = false }
        }
        for k in [1, 0, 2] where actions[k] == nil && !items.isEmpty { let i = items.removeFirst(); titles[k] = t(i.element.text); actions[k] = .item(i.offset) }
        for (i, b) in slots.enumerated() { let k = titles[i].map { "\($0.string)|\(ghost && i == 1)|\(style.dark)" } ?? ""; if drawn[i] != k { drawn[i] = k; b.setAttributedTitle(titles[i], for: .normal) }; b.isHidden = translating || (i == 1 && effect.playing) }
        back.isHidden = marked < 0 || translating || effect.playing; lines.forEach { $0.isHidden = translating }
        let told = asks && !translating && !effect.playing; systemPaste.isHidden = !told
        if told { slots.forEach { $0.isHidden = true }; lines.forEach { $0.isHidden = true }; back.isHidden = true }
    }
    func celebrate(_ word: String, from old: String, _ s: Settings) {
        guard !translating, s.effect != .none, !s.eco else { return }
        systemPaste.isHidden = true; layoutIfNeeded(); slots[1].isHidden = true; back.isHidden = true
        effect.play(word, from: old, s, base: style.text) { [weak self] in guard let self else { return }; self.slots[1].isHidden = self.translating; self.back.isHidden = self.marked < 0 || self.translating }
    }
    func setTranslating(_ on: Bool, code: String) {
        translating = on; bar.isHidden = !on; systemPaste.isHidden = on || !asks; insert.isHidden = on || clip == nil; translate.isHidden = on || !showsTranslate; slots.forEach { $0.isHidden = on }; lines.forEach { $0.isHidden = on }; if on { back.isHidden = true; effect.stop() }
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

/// Анимации исправленного слова: блик, дух, волна, сияние, искры.
final class EffectView: UIView {
    private(set) var playing = false; private var token = 0
    static func color(_ s: Settings, _ base: UIColor, _ shift: Double = 0) -> UIColor {
        guard s.saturation > 0.03 else { return base }
        var h = (s.hue + shift * s.spread * 0.3).truncatingRemainder(dividingBy: 1); if h < 0 { h += 1 }
        return UIColor(hue: h, saturation: s.saturation, brightness: 1, alpha: 1)
    }
    func stop() { token += 1; playing = false; subviews.forEach { $0.removeFromSuperview() } }

    func play(_ word: String, from old: String, _ s: Settings, base: UIColor, fontSize: CGFloat = 17, done: (() -> Void)? = nil) {
        stop(); guard bounds.width > 20, bounds.height > 5, !word.isEmpty else { done?(); return }
        playing = true; let mine = token, T = max(0.25, s.speed), font = UIFont.systemFont(ofSize: fontSize, weight: .medium)
        let chars = word.map(String.init), sizes = chars.map { ($0 as NSString).size(withAttributes: [.font: font]).width }
        let total = sizes.reduce(0, +), scale = min(1, (bounds.width - 10) / max(1, total)); var x = (bounds.width - total * scale) / 2
        let radius = 3 + 14 * s.glowSize
        for (i, c) in chars.enumerated() {
            let l = UILabel(); l.text = c; l.font = font.withSize(fontSize * scale); l.frame = CGRect(x: x, y: 0, width: sizes[i] * scale + 1, height: bounds.height); x += sizes[i] * scale
            let u = Double(i) / Double(max(1, chars.count - 1)), tint = EffectView.color(s, base, u - 0.5); l.textColor = base; l.clipsToBounds = false; addSubview(l)
            func add(_ path: String, _ v: [Any], _ k: [NSNumber]? = nil, delay: Double = 0, dur: Double = 1) {
                let a = CAKeyframeAnimation(keyPath: path); a.values = v; a.keyTimes = k; a.duration = T * dur; a.beginTime = CACurrentMediaTime() + T * delay; a.fillMode = .both; l.layer.add(a, forKey: path)
            }
            func tinted(_ delay: Double, _ dur: Double) { guard s.saturation > 0.03 else { return }; UIView.transition(with: l, duration: T * dur * 0.3, options: .transitionCrossDissolve) { l.textColor = tint }
                DispatchQueue.main.asyncAfter(deadline: .now() + T * (delay + dur * 0.6)) { UIView.transition(with: l, duration: T * 0.35, options: .transitionCrossDissolve) { l.textColor = base } } }
            l.layer.shadowColor = tint.cgColor; l.layer.shadowOffset = .zero; l.layer.shadowRadius = radius
            switch s.effect {
            case .glow: add("shadowOpacity", [0, 1, 1, 0], [0, 0.2, 0.5, 1]); tinted(0, 1)
            case .glint: add("shadowOpacity", [0, 1, 0], nil, delay: u * 0.6, dur: 0.4); add("opacity", [0.55, 1, 1], nil, delay: u * 0.6, dur: 0.4)
                DispatchQueue.main.asyncAfter(deadline: .now() + T * u * 0.6) { tinted(0, 0.4) }
            case .wave: add("transform.translation.y", [0, -7, 2, 0], nil, delay: u * 0.45, dur: 0.5); tinted(u * 0.4, 0.6)
            case .ghost: add("opacity", [0, 1], nil, dur: 0.6); add("transform.translation.y", [9, 0], nil, dur: 0.6); tinted(0, 0.8)
            case .sparks, .none: add("transform.scale", [0.9, 1.06, 1], nil, dur: 0.4); tinted(0, 0.7)
            }
        }
        if s.effect == .ghost, old != word {
            let g = UILabel(frame: bounds); g.text = old; g.font = font; g.textAlignment = .center; g.textColor = base; addSubview(g)
            UIView.animate(withDuration: T * 0.6) { g.alpha = 0; g.transform = CGAffineTransform(translationX: 0, y: -14).scaledBy(x: 1.08, y: 1.08) }
        }
        if s.effect == .sparks {
            for i in 0..<14 {
                let d = CGFloat.random(in: 2...4), v = UIView(frame: CGRect(x: bounds.midX + CGFloat.random(in: -0.5...0.5) * total * scale, y: bounds.midY, width: d, height: d))
                v.layer.cornerRadius = d / 2; v.backgroundColor = EffectView.color(s, base, Double(i) / 14 - 0.5); addSubview(v)
                UIView.animate(withDuration: T * Double.random(in: 0.5...0.95), delay: 0, options: .curveEaseOut) { v.transform = CGAffineTransform(translationX: .random(in: -34...34), y: .random(in: -20...16)); v.alpha = 0 }
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + T * 1.08) { [weak self] in guard let self, self.token == mine else { return }; self.stop(); done?() }
    }
}
