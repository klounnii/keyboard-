import UIKit
import KlavaCore

enum KeyKind: Equatable { case char(String), shift, backspace, page(KeyboardView.Page), globe, emoji, space, enter }

/// Цвета и размеры родной клавиатуры iOS.
struct KeyStyle {
    var dark: Bool
    static let modern: Bool = { if #available(iOS 26, *) { return true }; return false }()
    /// В iOS 27 родная клавиатура стоя на 7 pt ниже, а лёжа у неё крупнее клавиши.
    static let latest: Bool = { if #available(iOS 27, *) { return true }; return false }()
    var key: UIColor { dark ? UIColor(white: 1, alpha: KeyStyle.modern ? 0.18 : 0.3) : .white }
    var special: UIColor { KeyStyle.modern ? key : dark ? UIColor(white: 1, alpha: 0.13) : UIColor(red: 0.671, green: 0.694, blue: 0.729, alpha: 1) }
    var pressed: UIColor { dark ? UIColor(white: 1, alpha: 0.42) : KeyStyle.modern ? UIColor(white: 0.82, alpha: 1) : .white }
    var specialPressed: UIColor { dark ? UIColor(white: 1, alpha: 0.42) : KeyStyle.modern ? UIColor(white: 0.82, alpha: 1) : .white }
    var popup: UIColor { dark ? UIColor(white: 0.42, alpha: 1) : .white }
    var text: UIColor { dark ? .white : .black }
    var shadow: UIColor { dark ? UIColor(white: 0, alpha: KeyStyle.modern ? 0 : 0.35) : KeyStyle.modern ? UIColor(white: 0, alpha: 0.12) : UIColor(red: 0.537, green: 0.541, blue: 0.553, alpha: 1) }
    var radius: CGFloat { KeyStyle.modern ? 8.5 : 5 }
    /// Почти невидимая заливка в цвет системной подложки. Касания по полностью прозрачным местам iOS расширению не отдаёт:
    /// с фоном .clear пропадало каждое нажатие, попавшее между клавишами.
    var touchable: UIColor { dark ? UIColor(white: 0.17, alpha: 0.02) : UIColor(red: 0.82, green: 0.835, blue: 0.86, alpha: 0.02) }
}

final class KeyCap: UIView {
    /// Всё, что видно на клавише. Перерисовываем, только когда что-то поменялось.
    struct Look: Equatable {
        var text: String?, size: CGFloat = 16, symbol: String?, points: CGFloat = 19, corner: String?, name = ""
        var back = UIColor.clear, tint = UIColor.black, shadow = UIColor.clear
    }
    let kind: KeyKind; let label = UILabel(), icon = UIImageView()
    let corner = UILabel()   // «РУ» в углу пробела
    var hit = CGRect.zero
    private var look: Look?, drawn = CGRect.null
    init(_ k: KeyKind) {
        kind = k; super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.shadowOffset = CGSize(width: 0, height: 1); layer.shadowRadius = 0; layer.shadowOpacity = 1
        label.textAlignment = .center; label.adjustsFontSizeToFitWidth = true; label.minimumScaleFactor = 0.6; label.baselineAdjustment = .alignCenters
        icon.contentMode = .center
        addSubview(label); addSubview(icon)
        if k == .space { corner.textAlignment = .right; corner.font = .systemFont(ofSize: 14, weight: .regular, width: .compressed); addSubview(corner) }
        isAccessibilityElement = true; accessibilityTraits = .keyboardKey
    }
    required init?(coder: NSCoder) { fatalError() }
    private static var images: [String: UIImage] = [:]
    private static func image(_ n: String, _ s: CGFloat) -> UIImage? {
        if n == "grin" { return KeyboardView.grin }
        let k = "\(n)/\(s)"; if let i = images[k] { return i }
        let i = UIImage(systemName: n, withConfiguration: UIImage.SymbolConfiguration(pointSize: s, weight: .regular)); images[k] = i; return i
    }
    func apply(_ l: Look) {
        let old = look; guard l != old else { return }; look = l
        if l.text != old?.text { label.text = l.text; setNeedsLayout() }
        if l.size != old?.size { label.font = .systemFont(ofSize: l.size) }
        if l.symbol != old?.symbol || l.points != old?.points { icon.image = l.symbol.flatMap { KeyCap.image($0, l.points) } }
        if l.corner != old?.corner { corner.text = l.corner }
        if l.tint != old?.tint { label.textColor = l.tint; icon.tintColor = l.tint; corner.textColor = l.tint.withAlphaComponent(0.4) }
        if l.shadow != old?.shadow { layer.shadowColor = l.shadow.cgColor }
        if l.name != old?.name { accessibilityLabel = l.name }
        backgroundColor = l.back
    }
    /// Палец убрали: вернуть обычный цвет.
    func release() { if let l = look { backgroundColor = l.back } }
    override func layoutSubviews() {
        super.layoutSubviews()
        label.frame = bounds.insetBy(dx: 2, dy: 0); icon.frame = bounds; corner.frame = CGRect(x: 0, y: bounds.height - 20, width: bounds.width - 6, height: 16)
        if case .char(let c) = kind, c.lowercased() == c, c.first?.isLetter == true, label.text == c { label.frame.origin.y -= KeyStyle.modern ? 0.7 : 1.5 }
        if KeyStyle.modern { switch kind { case .page, .emoji, .enter: label.frame.origin.y -= 0.6; icon.frame.origin.y -= 0.6; default: break } }   // сверено по пикселям с родной
        if bounds != drawn { drawn = bounds; layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath }
    }
}

/// Всплывающая буква над клавишей, форма как у системной.
final class PopupView: UIView {
    private let shape = CAShapeLayer(); private var labels: [UILabel] = []; private let mark = UIView()
    private(set) var options: [String] = [], selected = 0
    private var cellFrames: [CGRect] = []
    private(set) var head = CGRect.zero
    /// Сколько места есть над клавишами: буква верхнего ряда ложится поверх полоски подсказок.
    var room: CGFloat = 44
    override init(frame: CGRect) {
        super.init(frame: frame); isUserInteractionEnabled = false; layer.addSublayer(shape); addSubview(mark)
        mark.backgroundColor = .systemBlue; mark.layer.cornerRadius = 6
        shape.shadowColor = UIColor.black.cgColor; shape.shadowOpacity = 0.28; shape.shadowRadius = 4; shape.shadowOffset = CGSize(width: 0, height: 1)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ opts: [String], over key: CGRect, in bounds: CGRect, style: KeyStyle) {
        let many = opts.count > 1, leftward = key.midX > bounds.midX, opts = leftward ? opts.reversed() : opts
        options = opts; labels.forEach { $0.removeFromSuperview() }; labels = []; cellFrames = []
        let cell = max(key.width + (many ? 4 : 0), many ? 36 : 0), pad: CGFloat = many ? 8 : 13
        // Над верхним рядом места мало: там буква не сжимается, а заходит на саму клавишу, её всё равно закрывает палец.
        let headH = min(key.height + 11, max(key.minY + room - 2, 46)), width = many ? cell * CGFloat(opts.count) + pad * 2 : key.width + pad * 2
        var x = many ? (leftward ? key.maxX - width + pad : key.minX - pad) : key.midX - width / 2
        x = min(max(1, x), bounds.width - width - 1)
        head = CGRect(x: x, y: max(-room, key.minY - headH - 9), width: width, height: headH)
        let r: CGFloat = 10, kr = style.radius, p = UIBezierPath()
        let l = max(key.minX, head.minX), rr = min(key.maxX, head.maxX), neck = min(max(key.minY + 3, head.maxY + 4), key.maxY - kr - 8)
        p.move(to: CGPoint(x: head.minX + r, y: head.minY))
        p.addLine(to: CGPoint(x: head.maxX - r, y: head.minY))
        p.addArc(withCenter: CGPoint(x: head.maxX - r, y: head.minY + r), radius: r, startAngle: -.pi / 2, endAngle: 0, clockwise: true)
        p.addLine(to: CGPoint(x: head.maxX, y: head.maxY - r))
        p.addCurve(to: CGPoint(x: rr, y: neck + 6), controlPoint1: CGPoint(x: head.maxX, y: head.maxY + 2), controlPoint2: CGPoint(x: rr, y: head.maxY))
        p.addLine(to: CGPoint(x: rr, y: key.maxY - kr))
        p.addArc(withCenter: CGPoint(x: rr - kr, y: key.maxY - kr), radius: kr, startAngle: 0, endAngle: .pi / 2, clockwise: true)
        p.addLine(to: CGPoint(x: l + kr, y: key.maxY))
        p.addArc(withCenter: CGPoint(x: l + kr, y: key.maxY - kr), radius: kr, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        p.addLine(to: CGPoint(x: l, y: neck + 6))
        p.addCurve(to: CGPoint(x: head.minX, y: head.maxY - r), controlPoint1: CGPoint(x: l, y: head.maxY), controlPoint2: CGPoint(x: head.minX, y: head.maxY + 2))
        p.addLine(to: CGPoint(x: head.minX, y: head.minY + r))
        p.addArc(withCenter: CGPoint(x: head.minX + r, y: head.minY + r), radius: r, startAngle: .pi, endAngle: -.pi / 2, clockwise: true)
        p.close()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        shape.path = p.cgPath; shape.shadowPath = p.cgPath; shape.fillColor = style.popup.cgColor
        CATransaction.commit()
        for (i, o) in opts.enumerated() {
            let f = many ? CGRect(x: head.minX + pad + cell * CGFloat(i), y: head.minY + 4, width: cell, height: head.height - 8) : head
            let t = UILabel(frame: f); t.text = o; t.textAlignment = .center; t.textColor = style.text
            t.font = .systemFont(ofSize: many ? 24 : min(36, head.height * 0.68), weight: many ? .regular : .light); t.adjustsFontSizeToFitWidth = true
            addSubview(t); labels.append(t); cellFrames.append(f)
        }
        mark.isHidden = !many
        if many { select(leftward ? opts.count - 1 : 0, style) }   // первый вариант всегда под пальцем
        isHidden = false
    }
    func track(_ x: CGFloat, _ style: KeyStyle) { if options.count > 1, let i = cellFrames.enumerated().min(by: { abs($0.element.midX - x) < abs($1.element.midX - x) })?.offset { select(i, style) } }
    private func select(_ i: Int, _ style: KeyStyle) { selected = i; mark.frame = cellFrames[i]; for (k, l) in labels.enumerated() { l.textColor = k == i ? .white : style.text } }
    var value: String? { options.indices.contains(selected) ? options[selected] : nil }
}

protocol KeyboardViewDelegate: AnyObject {
    func key(_ s: String, tap: Tap?)
    /// Буква, в которую целились, с учётом начала слова; " " — пробел, nil — решает место касания.
    func aim(_ t: Tap, space: ClosedRange<Float>) -> Character?
    func press(_ k: KeyKind, repeated: Bool)
    func doubleShift()
    func swipeSpace()
    func touchDown(_ k: KeyKind)
    func moveCursor(_ n: Int)
    func longPress(_ k: KeyKind)
}

/// Область клавиш. Высота и сетка как у родной клавиатуры iPhone.
final class KeyboardView: UIView {
    enum Page: Equatable { case letters, numbers, symbols }
    enum Shift { case off, on, locked }
    weak var delegate: KeyboardViewDelegate?
    var lang = Lang.ru { didSet { if lang != oldValue { rebuild() } } }
    var page = Page.letters { didSet { if page != oldValue { rebuild() } } }
    var shift = Shift.off { didSet { if shift != oldValue { refresh() } } }
    var style = KeyStyle(dark: false) { didSet { if style.dark != oldValue.dark { refresh() } } }
    var enterTitle = "ввод" { didSet { if enterTitle != oldValue { refresh() } } }
    var enterBlue = false { didSet { if enterBlue != oldValue { refresh() } } }
    var showsPopups = true
    var showsGlobe = false { didSet { if showsGlobe != oldValue { rebuild() } } }
    private(set) var caps: [KeyCap] = []
    let popup = PopupView()
    private var active: UITouch?, current: KeyCap?, start = CGPoint.zero, downAt: TimeInterval = 0, cursorX: CGFloat = 0
    private var timer: Timer?, holdTimer: Timer?, trackpad = false, consumed = false, repeats = 0
    private var lastShift: TimeInterval = 0

    /// Ряды: шаг, зазор между клавишами и отступ под последним рядом. Для iOS 26 снято с родной клавиатуры:
    /// клавиша 43 pt, зазор 11, снизу 3 — дальше сразу начинается системная панель с глобусом.
    struct Grid { var pitch: CGFloat, gap: CGFloat, foot: CGFloat; var height: CGFloat { pitch * 4 - gap / 2 + foot } }
    static func grid(width: CGFloat, compact: Bool) -> Grid {
        if compact { return KeyStyle.latest ? Grid(pitch: 40, gap: 8, foot: 3) : KeyStyle.modern ? Grid(pitch: 35.33, gap: 8, foot: 4) : Grid(pitch: 40.5, gap: 7, foot: 3.5) }
        if width >= 700 { return Grid(pitch: 65, gap: 11, foot: 5.5) }
        guard KeyStyle.modern else { return Grid(pitch: width >= 410 ? 56.5 : 54, gap: 11, foot: 5.5) }
        // iOS 27: на обычных экранах родной ряд с пробелом заходит на 3 pt ниже, чем пускают чужую клавиатуру. Ряды ставим как у Apple, а нижний на 2 pt короче.
        if KeyStyle.latest { return width >= 410 ? Grid(pitch: 56, gap: 11, foot: 8) : Grid(pitch: 54, gap: 11, foot: -2) }
        return width >= 410 ? Grid(pitch: 56, gap: 11, foot: 5) : Grid(pitch: 54, gap: 11, foot: 3)
    }
    static func height(width: CGFloat, compact: Bool) -> CGFloat { grid(width: width, compact: compact).height }
    private var pitch: CGFloat { let g = Self.grid(width: bounds.width, compact: bounds.height < 180); return max(1, (bounds.height + g.gap / 2 - g.foot) / 4) }

    override init(frame: CGRect) { super.init(frame: frame); isMultipleTouchEnabled = true; clipsToBounds = false; rebuild() }
    required init?(coder: NSCoder) { fatalError() }

    // MARK: раскладка
    private static let numbers = [Array("1234567890"), Array("-/:;()₽&@\""), Array(".,?!'")], symbols = [Array("[]{}#%^*+="), Array("_\\|~<>$€£•"), Array(".,?!'")]
    private func rows() -> [[KeyKind]] {
        func ch(_ a: [Character]) -> [KeyKind] { a.map { .char(String($0)) } }
        var r: [[KeyKind]]
        switch page {
        case .letters: let k = Keys.rows(lang); r = [ch(k[0]), ch(k[1]), [.shift] + ch(k[2]) + [.backspace]]
        case .numbers: r = [ch(Self.numbers[0]), ch(Self.numbers[1]), [.page(.symbols)] + ch(Self.numbers[2]) + [.backspace]]
        case .symbols: r = [ch(Self.symbols[0]), ch(Self.symbols[1]), [.page(.numbers)] + ch(Self.symbols[2]) + [.backspace]]
        }
        r.append([.page(page == .letters ? .numbers : .letters), .emoji] + (showsGlobe ? [.globe] : []) + [.space, .enter])
        return r
    }
    private func rebuild() {
        cancel(); caps.forEach { $0.removeFromSuperview() }
        caps = rows().flatMap { $0 }.map(KeyCap.init); caps.forEach(addSubview)
        addSubview(popup); popup.isHidden = true
        refresh(); setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let W = bounds.width, H = bounds.height; guard W > 0, H > 0 else { return }
        popup.frame = bounds; if seen != bounds.size { seen = bounds.size; refresh() }
        let gap = keyGap, rowH = pitch, vgap = Self.grid(width: W, compact: H < 180).gap
        let cols = page == .letters ? CGFloat(Keys.rows(lang)[0].count) : 10, side = self.side, unit = (W - side * 2) / cols
        var it = caps.makeIterator()
        for (y, row) in rows().enumerated() {
            var x = side
            var widths = [CGFloat](repeating: unit, count: row.count)
            if y == 3 {
                // как у родной: ввод занимает две с половиной английские клавиши, 123 и смайлик делят такую же ширину
                let letter = (W - side * 2) / 10 - gap, enter = KeyStyle.modern && H < 180 ? letter * 2 + gap : letter * 2.5 + gap * 1.5, small = (enter + gap) / 2, n = row.count
                for i in 0..<(n - 2) { widths[i] = small }
                widths[n - 1] = enter + gap; widths[n - 2] = 0; widths[n - 2] = W - side * 2 - widths.reduce(0, +)
            } else if y == 2, page == .letters {
                let n = CGFloat(row.count - 2), free = W - side * 2 - n * unit
                if free / 2 > unit * 1.35 { widths[0] = unit * 1.32; widths[row.count - 1] = widths[0] } else { widths[0] = free / 2; widths[row.count - 1] = free / 2 }
            } else if y == 2 {
                widths = [unit * 1.32] + [CGFloat](repeating: unit * 1.4, count: 5) + [unit * 1.32]
            } else { x += (W - side * 2 - unit * CGFloat(row.count)) / 2 }
            let spare = y == 2 ? (W - side * 2 - widths.reduce(0, +)) / 2 : 0
            for (i, w) in widths.enumerated() {
                guard let c = it.next() else { return }
                if y == 2, i == 1 || i == row.count - 1 { x += spare }
                c.layer.cornerRadius = min(style.radius, (rowH - vgap) / 4)
                c.frame = CGRect(x: x + gap / 2, y: CGFloat(y) * rowH + vgap / 2, width: w - gap, height: min(rowH - vgap, H - CGFloat(y) * rowH - vgap / 2))
                c.hit = CGRect(x: i == 0 ? -10 : x, y: CGFloat(y) * rowH, width: w + (i == 0 ? x + 10 : 0) + (i == row.count - 1 ? 60 : 0), height: rowH + (y == 3 ? 30 : 0))
                x += w; c.setNeedsLayout()
            }
        }
    }
    private var low: Bool { bounds.height > 0 && bounds.height < 180 }
    /// На узких клавишах русской раскладки у Apple стрелки Shift и «Удалить» мельче.
    private var arrows: CGFloat { KeyStyle.modern && lang == .ru && page == .letters && !low && bounds.width < 600 ? 14.3 : 19 }
    private var seen = CGSize.zero
    func refresh() { let upper = shift != .off && page == .letters; for c in caps { c.apply(look(c.kind, upper)) } }
    private func look(_ k: KeyKind, _ upper: Bool) -> KeyCap.Look {
        var l = KeyCap.Look(); l.tint = style.text; l.shadow = style.shadow; l.back = style.special
        switch k {
        case .char(let s): l.back = style.key; l.text = upper ? s.uppercased() : s; l.name = s; l.size = page != .letters || upper ? 22.5 : KeyStyle.modern || lang == .en ? 25 : 24
        case .shift: l.points = arrows; l.symbol = shift == .locked ? "capslock.fill" : shift == .on ? "shift.fill" : "shift"; l.name = "Shift"
            if shift != .off, !KeyStyle.modern { l.back = style.dark ? UIColor(white: 1, alpha: 0.85) : .white; l.tint = .black }
        case .backspace: l.points = arrows; l.symbol = "delete.left"; l.name = "Удалить"
        case .globe: l.symbol = "globe"; l.name = "Язык"
        case .emoji: l.symbol = KeyStyle.modern ? "grin" : "face.smiling"; l.points = 20; l.name = "Эмодзи"
        case .page(let p): l.text = p == .numbers ? "123" : p == .symbols ? "#+=" : lang == .ru ? "АБВ" : "ABC"; l.size = !KeyStyle.modern ? 16 : low ? 15.3 : 18; l.name = l.text ?? ""
        case .space: l.back = style.key; l.corner = lang == .ru ? "РУ" : "EN"; l.name = "Пробел"
            l.text = naming ? (lang == .ru ? "Русский" : "English") : KeyStyle.modern ? nil : lang == .ru ? "пробел" : "space"
        case .enter: l.name = enterTitle
            if KeyStyle.modern, enterTitle == "ввод" || enterTitle == "return" { l.symbol = "return"; l.points = 19 } else { l.text = enterTitle }
            if enterBlue { l.back = .systemBlue; l.tint = .white }
        }
        return l
    }
    /// Смайлик с открытой улыбкой, как на родной клавише.
    static let grin: UIImage = UIGraphicsImageRenderer(size: CGSize(width: 19, height: 19)).image { r in
        let c = r.cgContext, s: CGFloat = 19
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: s * x, y: s * y) }
        UIColor.black.setFill(); c.fillEllipse(in: CGRect(x: 0, y: 0, width: s, height: s)); c.setBlendMode(.clear)
        for x in [0.355, 0.65] { c.fillEllipse(in: CGRect(x: s * x - 1.15, y: s * 0.315, width: 2.3, height: 2.75)) }
        let m = UIBezierPath(); m.move(to: p(0.18, 0.525)); m.addQuadCurve(to: p(0.83, 0.525), controlPoint: p(0.505, 0.62))   // рот
        m.addCurve(to: p(0.18, 0.525), controlPoint1: p(0.82, 0.945), controlPoint2: p(0.19, 0.945)); m.fill(with: .clear, alpha: 1)
        c.setBlendMode(.normal)
        let t = UIBezierPath(); t.move(to: p(0.23, 0.59)); t.addQuadCurve(to: p(0.78, 0.59), controlPoint: p(0.505, 0.665))   // зубы
        t.addLine(to: p(0.74, 0.65)); t.addQuadCurve(to: p(0.265, 0.65), controlPoint: p(0.505, 0.705)); t.close(); t.fill()
    }.withRenderingMode(.alwaysTemplate)
    private var naming = false, nameToken = 0
    /// Ненадолго показать на пробеле выбранный язык.
    func announceLanguage() {
        nameToken += 1; let t = nameToken; naming = true; refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak self] in guard let self, self.nameToken == t else { return }; self.naming = false; self.refresh() }
    }
    private func highlight(_ c: KeyCap?, _ on: Bool) {
        guard let c else { return }
        if !on { popup.isHidden = true; c.release(); return }
        if case .char(let s) = c.kind, showsPopups, UIDevice.current.userInterfaceIdiom == .phone { popup.show([shift != .off && page == .letters ? s.uppercased() : s], over: c.frame, in: bounds, style: style); bringSubviewToFront(popup) }
        else { if case .char = c.kind { c.backgroundColor = style.dark ? style.pressed : UIColor(white: 0.8, alpha: 1) } else { c.backgroundColor = c.kind == .space ? (style.dark ? UIColor(white: 1, alpha: 0.15) : UIColor(white: 0.75, alpha: 1)) : style.specialPressed } }
    }

    // MARK: касания
    private func cap(at p: CGPoint) -> KeyCap? {
        caps.first { $0.hit.contains(p) } ?? caps.min { d($0.frame, p) < d($1.frame, p) }
    }
    /// Родная клавиатура незаметно расширяет зоны вероятных букв. Здесь так же: спорное касание у края отдаём букве,
    /// которая подходит к слову. Shift, удаление, ввод и цифры выбираются только по месту.
    private func aimed(at p: CGPoint) -> KeyCap? {
        guard let c = cap(at: p), page == .letters else { return cap(at: p) }
        switch c.kind { case .char, .space: break; default: return c }
        guard let s = caps.first(where: { $0.kind == .space }), let k = delegate?.aim(tap(p), space: tap(CGPoint(x: s.hit.minX, y: 0)).x...tap(CGPoint(x: s.hit.maxX, y: 0)).x) else { return c }
        return k == " " ? s : caps.first { $0.kind == .char(String(k)) } ?? c
    }
    private var side: CGFloat { (!KeyStyle.modern ? 3 : bounds.height < 180 ? 4 : 6.5) - keyGap / 2 }
    private var keyGap: CGFloat { KeyStyle.modern ? 6 : lang == .ru && page == .letters && bounds.width < 700 ? 5 : 6 }
    private func tap(_ p: CGPoint) -> Tap { Tap(x: Float(min(1, max(0, (p.x - side) / max(1, bounds.width - side * 2)))), y: Float(max(0, min(3.99, p.y / pitch)))) }
    private func d(_ r: CGRect, _ p: CGPoint) -> CGFloat { let x = max(r.minX - p.x, 0, p.x - r.maxX), y = max(r.minY - p.y, 0, p.y - r.maxY); return x * x + y * y }
    override func point(inside p: CGPoint, with event: UIEvent?) -> Bool { bounds.insetBy(dx: 0, dy: 0).contains(p) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for t in touches.sorted(by: { $0.timestamp < $1.timestamp }) {
            if active != nil { finish(at: t.timestamp) }              // быстрый набор двумя пальцами: предыдущая клавиша засчитывается
            layoutIfNeeded()                           // она могла сменить страницу или язык, а новые клавиши ещё не расставлены
            let p = t.location(in: self); guard let c = aimed(at: p) else { continue }
            active = t; current = c; start = p; downAt = t.timestamp; cursorX = p.x; consumed = false; trackpad = false; tapPoint = p; slid = false
            delegate?.touchDown(c.kind); highlight(c, true)
            switch c.kind {
            case .shift:
                consumed = true; let now = t.timestamp
                if now - lastShift < 0.32 { lastShift = 0; delegate?.doubleShift() } else { lastShift = now; delegate?.press(.shift, repeated: false) }
            case .backspace:
                consumed = true; repeats = 0; delegate?.press(.backspace, repeated: false)
                timer = Timer.scheduledTimer(withTimeInterval: 0.42, repeats: false) { [weak self] _ in self?.repeatDelete() }
            case .page, .globe:
                hold(0.5) { [weak self] in guard let self, let c = self.current else { return }; self.consumed = true; self.delegate?.longPress(c.kind) }
            case .space:
                hold(0.4) { [weak self] in guard let self, !self.slid else { return }   // палец уже ведут: это медленный свайп языка, а не курсор
                    self.trackpad = true; self.consumed = true; self.cursorX = self.tapPoint.x; UIView.animate(withDuration: 0.15) { self.caps.forEach { $0.label.alpha = 0; $0.icon.alpha = 0 } } }
            case .char(let s):
                let alts = Self.alternates(s, shift != .off && page == .letters)
                if !alts.isEmpty { hold(0.38) { [weak self] in guard let self, let c = self.current else { return }; self.popup.show(alts, over: c.frame, in: self.bounds, style: self.style); self.bringSubviewToFront(self.popup) } }
            default: break
            }
        }
    }
    private var tapPoint = CGPoint.zero, slid = false
    static let slop: CGFloat = 10
    private func hold(_ s: TimeInterval, _ f: @escaping () -> Void) { holdTimer?.invalidate(); holdTimer = Timer.scheduledTimer(withTimeInterval: s, repeats: false) { _ in f() } }
    private func repeatDelete() {
        repeats += 1; delegate?.press(.backspace, repeated: true)
        timer = Timer.scheduledTimer(withTimeInterval: repeats > 20 ? 0.12 : 0.09, repeats: false) { [weak self] _ in self?.repeatDelete() }
    }
    /// Сколько раз подряд сработало удаление: после 20 удаляем словами.
    var deleteStreak: Int { repeats }
    /// Палец ещё на клавише.
    var busy: Bool { active != nil }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = active, touches.contains(t) else { return }
        let p = t.location(in: self); 
        if trackpad {
            let step: CGFloat = 9; let n = Int((p.x - cursorX) / step)
            if n != 0 { cursorX += CGFloat(n) * step; delegate?.moveCursor(n) }
            return
        }
        if popup.options.count > 1, !popup.isHidden { popup.track(p.x, style); return }
        if !consumed, current?.kind == .space, abs(p.x - start.x) > 32 { consumed = true; holdTimer?.invalidate(); delegate?.swipeSpace(); return }
        // Палец чуть перекатывается, когда его отрывают. Это не переход на соседнюю клавишу.
        if !slid, hypot(p.x - start.x, p.y - start.y) < Self.slop { return }
        slid = true
        guard !consumed, let c = cap(at: p), c !== current else { tapPoint = p; return }
        if case .char = c.kind, case .char? = current?.kind { holdTimer?.invalidate(); highlight(current, false); current = c; highlight(c, true) }
        tapPoint = p
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { if let t = active, touches.contains(t) { finish(at: t.timestamp) } }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let t = active, touches.contains(t) else { return }
        // Система отобрала касание. Палец стоял на месте — это было нажатие, буква не должна пропасть; уехал — это был жест.
        let p = t.location(in: self), moved = hypot(p.x - start.x, p.y - start.y) > 12
        switch current?.kind { case .char, .space: if moved { consumed = true }; default: consumed = true }
        finish(at: t.timestamp)
    }

    /// at — когда палец убрали на самом деле. Если телефон подтормозил, удержание могло сработать на обычном коротком нажатии: отменяем его.
    private func finish(at end: TimeInterval) {
        if end - downAt < 0.3 { if trackpad { consumed = false }; if popup.options.count > 1 { popup.isHidden = true } }
        finish()
    }
    private func finish() {
        timer?.invalidate(); holdTimer?.invalidate(); active = nil
        let c = current; current = nil
        if trackpad { trackpad = false; UIView.animate(withDuration: 0.15) { self.caps.forEach { $0.label.alpha = 1; $0.icon.alpha = 1 } } }
        let alt = popup.options.count > 1 && !popup.isHidden ? popup.value : nil
        highlight(c, false)
        guard let c, !consumed else { return }
        if case .char(let s) = c.kind {
            if let alt { delegate?.key(alt, tap: nil) } else {
                delegate?.key(shift != .off && page == .letters ? s.uppercased() : s,
                              tap: page == .letters ? { Tap(x: $0.x, y: min(2.99, $0.y)) }(tap(tapPoint)) : nil)
            }
        } else { delegate?.press(c.kind, repeated: false) }
    }
    func cancel() { timer?.invalidate(); holdTimer?.invalidate(); consumed = true; if active != nil { finish() } }

    static func alternates(_ s: String, _ up: Bool) -> [String] {
        let m: [String: String] = ["е": "её", "ь": "ъь", "и": "иі", "г": "гґ", "a": "aàáâäæãå", "e": "eèéêë", "i": "iîïíì", "o": "oôöòóœø", "u": "uûüùú", "c": "cçć", "n": "nñń", "s": "sßś", "y": "yÿ", "l": "lł", "z": "zžź",
                                   "-": "-–—•", "/": "/\\", "₽": "₽$€£¥₴₸", "&": "&§", "\"": "\"«»„“”", ".": ".…", "?": "?¿", "!": "!¡", "'": "'’‘`", "%": "%‰", "=": "=≠≈", "0": "0°"]
        guard let a = m[s] else { return [] }
        return a.map { up ? String($0).uppercased() : String($0) }
    }
    /// Для проверки вида в тестах.
    func previewPopup(_ s: String) { if let c = caps.first(where: { $0.kind == .char(s) }) { highlight(c, true) } }
}
