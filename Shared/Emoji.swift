import UIKit
import KlavaCore

/// Эмодзи по разделам в порядке родного меню, слова для поиска и часто используемые.
enum EmojiBook {
    /// Байты файла не копируются: меню открывается сразу и почти не занимает память.
    struct Item {
        let text: String; var variants: ArraySlice<UInt8> = [], words: ArraySlice<UInt8> = []
        var tones: [String] { variants.split(separator: 32).map { String(decoding: $0, as: UTF8.self) } }
        /// Место, где слово начинается с этих букв. whole — слово целиком.
        func has(_ q: [UInt8], whole: Bool = false) -> Bool {
            words.withUnsafeBufferPointer { w in
                guard let b = w.baseAddress, w.count >= q.count else { return false }; var from = 0
                while from + q.count <= w.count, let f = memmem(b + from, w.count - from, q, q.count) {
                    let i = UnsafeRawPointer(f) - UnsafeRawPointer(b), e = i + q.count; if (i == 0 || w[i - 1] == 32) && (!whole || e == w.count || w[e] == 32) { return true }; from = i + 1
                }
                return false
            }
        }
    }
    struct Section { let title: String, icon: String; var items: [Item] }
    private static let names: [String: (String, String)] = ["people": ("Смайлики и люди", "face"), "nature": ("Животные и природа", "dog"), "food": ("Еда и напитки", "apple"), "activity": ("Активность", "ball"),
        "travel": ("Путешествия и места", "city"), "objects": ("Предметы", "bulb"), "symbols": ("Символы", "heart"), "flags": ("Флаги", "flag")]
    /// Какая версия эмодзи уже нарисована в этой iOS: незнакомые показались бы пустыми рамками.
    private static let version: Double = { if #available(iOS 26.4, *) { return 17 }; if #available(iOS 18.4, *) { return 16 }; if #available(iOS 17.4, *) { return 15.1 }; if #available(iOS 16.4, *) { return 15 }; return 14 }()
    static func load() -> [Section] {
        guard let raw = Store.emoji() else { return [] }
        var r: [Section] = []
        for l in raw.split(separator: 10) {
            if l.first == 35, l.count > 1, let n = names[String(decoding: l.dropFirst(), as: UTF8.self)] { r.append(Section(title: n.0, icon: n.1, items: [])); continue }
            let p = l.split(separator: 9, maxSplits: 3, omittingEmptySubsequences: false); guard p.count == 4, !r.isEmpty, (Double(String(decoding: p[1], as: UTF8.self)) ?? 0) <= version else { continue }
            r[r.count - 1].items.append(Item(text: String(decoding: p[0], as: UTF8.self), variants: p[2], words: p[3]))
        }
        return r
    }
    // MARK: часто используемые
    private static let usual = "😂 ❤️ 😍 😊 👍 😘 🥰 😭 🔥 🙏 😁 🤣 😅 👌 😎 🤔 🌹 🎉 💪 👏 😉 🤗 💔 😢 🙈 🥺 😋 😡 💯 ✨ 😏 🙄 🤝 😴 🤷‍♂️ 💋".split(separator: " ").map(String.init)
    private static var scores: [String: Double] {
        get { UserDefaults.standard.dictionary(forKey: "emojiScores") as? [String: Double] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "emojiScores") }
    }
    static func frequent(_ limit: Int) -> [String] {
        let s = scores, mine = s.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }.map(\.key)
        return Array((mine + usual.filter { s[$0] == nil }).prefix(limit))
    }
    /// Каждое нажатие весит чуть больше предыдущих, поэтому свежие любимцы поднимаются сами.
    static func used(_ e: String) {
        var s = scores.mapValues { $0 * 0.97 }; s[e, default: 0] += 1
        if s.count > 60, let low = s.min(by: { $0.value < $1.value }) { s[low.key] = nil }
        scores = s
    }
    /// Выбранный тон кожи запоминается для каждого эмодзи отдельно, как у родной клавиатуры.
    static var tones: [String: String] {
        get { UserDefaults.standard.dictionary(forKey: "emojiTones") as? [String: String] ?? [:] }
        set { UserDefaults.standard.set(newValue, forKey: "emojiTones") }
    }
    /// Из подходящих к слову — тот, что человек ставит чаще, и с его тоном кожи.
    static func favorite(_ e: [String]) -> String? {
        let s = scores, t = tones; guard let first = e.first else { return nil }
        let best = e.dropFirst().reduce(first) { (s[$1] ?? 0) > (s[$0] ?? 0) + 1 ? $1 : $0 }; return t[best] ?? best
    }
    static func find(_ q: String, in book: [Section], limit: Int = 60) -> [Item] {
        let ws = q.lowercased().replacingOccurrences(of: "ё", with: "е").split(separator: " ").map { Array($0.utf8) }; guard !ws.isEmpty else { return [] }
        // Слово целиком, потом любимые эмодзи (на «серд» первым идёт ❤️, а не 😠), потом остальные. Любимые впереди и среди точных.
        let mine = Dictionary(frequent(30).enumerated().map { ($1, $0) }) { a, _ in a }; var found: [(Item, Int)] = []
        for s in book { for e in s.items where ws.allSatisfy({ e.has($0) }) {
            let rank = mine[e.text] ?? 100, group = e.has(ws[0], whole: true) ? 0 : rank < 100 ? 1 : e.words.starts(with: ws[0]) ? 2 : 3; found.append((e, group * 1_000_000 + rank * 10_000 + found.count))
        } }
        return found.sorted { $0.1 < $1.1 }.prefix(limit).map(\.0)
    }
}

/// Колонки сверху вниз, разделы слева направо: так листается родное меню.
final class EmojiLayout: UICollectionViewLayout {
    var rows = 5, cell = CGSize(width: 45, height: 40), top: CGFloat = 0, side: CGFloat = 8, between: CGFloat = 16
    private(set) var starts: [CGFloat] = [], counts: [Int] = []; private var width: CGFloat = 0
    override func prepare() {
        super.prepare(); guard let c = collectionView else { return }
        starts = []; counts = []; var x = side
        for s in 0..<c.numberOfSections { let n = c.numberOfItems(inSection: s); starts.append(x); counts.append(n); x += CGFloat((n + rows - 1) / rows) * cell.width + between }
        width = x - between + side
    }
    override var collectionViewContentSize: CGSize { CGSize(width: width, height: collectionView?.bounds.height ?? 0) }
    func end(_ s: Int) -> CGFloat { starts[s] + CGFloat((counts[s] + rows - 1) / rows) * cell.width }
    override func layoutAttributesForItem(at i: IndexPath) -> UICollectionViewLayoutAttributes? {
        let a = UICollectionViewLayoutAttributes(forCellWith: i)
        a.frame = CGRect(x: starts[i.section] + CGFloat(i.item / rows) * cell.width, y: top + CGFloat(i.item % rows) * cell.height, width: cell.width, height: cell.height); return a
    }
    override func layoutAttributesForElements(in r: CGRect) -> [UICollectionViewLayoutAttributes]? {
        var out: [UICollectionViewLayoutAttributes] = []
        for s in starts.indices where starts[s] < r.maxX && end(s) > r.minX && counts[s] > 0 {
            let a = max(0, Int((r.minX - starts[s]) / cell.width)) * rows, b = min(counts[s], (Int((r.maxX - starts[s]) / cell.width) + 1) * rows)
            if a < b { for i in a..<b { if let x = layoutAttributesForItem(at: IndexPath(item: i, section: s)) { out.append(x) } } }
        }
        return out
    }
    override func shouldInvalidateLayout(forBoundsChange b: CGRect) -> Bool { b.size != collectionView?.bounds.size }
}

final class EmojiCell: UICollectionViewCell {
    let label = UILabel()
    override init(frame: CGRect) { super.init(frame: frame); label.textAlignment = .center; label.frame = contentView.bounds; label.autoresizingMask = [.flexibleWidth, .flexibleHeight]; contentView.addSubview(label); isAccessibilityElement = true }
    required init?(coder: NSCoder) { fatalError() }
}

/// Поле «Поиск эмодзи»: серая капсула с лупой.
final class EmojiField: UIButton {
    let glass = UIImageView(image: UIImage(systemName: "magnifyingglass", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16))), words = UILabel(), caret = UIView()
    override init(frame: CGRect) {
        super.init(frame: frame); glass.contentMode = .center; words.font = .systemFont(ofSize: 17); caret.backgroundColor = .systemBlue; caret.isHidden = true
        for v in [glass, words, caret] as [UIView] { v.isUserInteractionEnabled = false; addSubview(v) }; show("", typing: false); accessibilityLabel = "Поиск эмодзи"
    }
    required init?(coder: NSCoder) { fatalError() }
    private var tint = UIColor.black, typed = ""
    func paint(_ s: KeyStyle) { tint = s.text; backgroundColor = UIColor(white: 1, alpha: s.dark ? 0.115 : 0.4); glass.tintColor = tint.withAlphaComponent(0.55); show(typed, typing: !caret.isHidden) }
    func show(_ s: String, typing: Bool) { typed = s; words.text = s.isEmpty ? "Поиск эмодзи" : s; words.textColor = tint.withAlphaComponent(s.isEmpty ? 0.55 : 1); caret.isHidden = !typing; setNeedsLayout() }
    override func layoutSubviews() {
        super.layoutSubviews(); let H = bounds.height; layer.cornerRadius = H / 2; glass.frame = CGRect(x: 9, y: 0, width: 24, height: H); words.frame = CGRect(x: 37, y: 0, width: max(0, bounds.width - 63), height: H)
        caret.frame = CGRect(x: 37 + (typed.isEmpty ? -2 : min(words.frame.width, words.intrinsicContentSize.width) + 1), y: H / 2 - 10, width: 2, height: 20)
    }
}

/// Меню эмодзи: поиск, часто используемые, разделы, тона кожи. Настоящую клавиатуру эмодзи iOS чужим клавиатурам встроить не даёт.
final class EmojiPanel: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    var onPick: ((String) -> Void)?, onClose: (() -> Void)?, onDelete: ((Bool) -> Void)?, onSearch: (() -> Void)?, onApple: (() -> Void)?
    private(set) var book: [EmojiBook.Section] = []
    private var tones = EmojiBook.tones, style = KeyStyle(dark: false)
    private let layout = EmojiLayout(), grid: UICollectionView, field = EmojiField(), abc = UIButton(type: .system), del = UIButton(type: .system), mark = UIView()
    private var titles: [UILabel] = [], tabs: [UIButton] = [], outer: [UIButton] = [], section = 0, repeating: Timer?, bubble: ToneBubble?

    override init(frame: CGRect) {
        grid = UICollectionView(frame: .zero, collectionViewLayout: layout); super.init(frame: frame)
        grid.backgroundColor = .clear; grid.dataSource = self; grid.delegate = self; grid.showsHorizontalScrollIndicator = false; grid.alwaysBounceHorizontal = true
        grid.register(EmojiCell.self, forCellWithReuseIdentifier: "e"); addSubview(grid)
        field.addAction(UIAction { [weak self] _ in self?.onSearch?() }, for: .touchUpInside); addSubview(field)
        mark.isUserInteractionEnabled = false; addSubview(mark)
        abc.setTitle("АБВ", for: .normal); abc.titleLabel?.font = .systemFont(ofSize: 14.6); abc.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside); addSubview(abc)
        del.setImage(UIImage(systemName: "delete.left", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16)), for: .normal); del.accessibilityLabel = "Удалить"
        del.addAction(UIAction { [weak self] _ in self?.startDelete() }, for: .touchDown); for e in [UIControl.Event.touchUpInside, .touchUpOutside, .touchCancel] { del.addAction(UIAction { [weak self] _ in self?.repeating?.invalidate() }, for: e) }; addSubview(del)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:))); hold.minimumPressDuration = 0.35; grid.addGestureRecognizer(hold)
        book = EmojiBook.load(); book.insert(.init(title: "Часто используемые", icon: "clock", items: frequent()), at: 0)
        for (i, s) in book.enumerated() {
            let l = UILabel(); l.attributedText = NSAttributedString(string: s.title.uppercased(), attributes: [.font: UIFont.systemFont(ofSize: 13, weight: .semibold)]); grid.addSubview(l); titles.append(l)
            let b = UIButton(type: .system); b.accessibilityLabel = s.title
            b.addAction(UIAction { [weak self] _ in self?.go(i) }, for: .touchUpInside); addSubview(b); tabs.append(b)
        }
        // Свои стикеры и мимоджи Apple чужим клавиатурам не отдаёт: эти две кнопки переключают на родную клавиатуру.
        for (n, t) in [("sticker", "Стикеры"), ("memoji", "Мимоджи")] {
            let b = UIButton(type: .system); b.setImage(EmojiIcons.image(n), for: .normal); b.accessibilityLabel = t; b.addAction(UIAction { [weak self] _ in self?.onApple?() }, for: .touchUpInside); addSubview(b); outer.append(b)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    deinit { repeating?.invalidate() }
    private func frequent() -> [EmojiBook.Item] {
        var by: [String: EmojiBook.Item] = [:]; for s in book { for e in s.items where !e.variants.isEmpty { by[e.text] = e; for t in e.tones { by[t] = e } } }
        return EmojiBook.frequent(30).map { t in by[t].map { .init(text: t, variants: ArraySlice(Array($0.text.utf8) + [32]) + $0.variants) } ?? .init(text: t) }
    }
    func paint(_ s: KeyStyle) {
        style = s; tintColor = s.text; field.paint(s)
        titles.forEach { $0.textColor = UIColor(white: s.dark ? 0.69 : 0.61, alpha: 1) }; abc.tintColor = s.text.withAlphaComponent(0.9); del.tintColor = s.text.withAlphaComponent(0.78)
        outer.forEach { $0.tintColor = s.text }
        mark.backgroundColor = s.dark ? UIColor(white: 1, alpha: 0.13) : UIColor(red: 0.71, green: 0.72, blue: 0.77, alpha: 1); for (b, x) in zip(tabs, book) { b.setImage(EmojiIcons.image(x.icon), for: .normal) }; highlight()
    }
    private func highlight() { for b in tabs { b.tintColor = style.text }; if tabs.indices.contains(section) { mark.center = tabs[section].center } }

    /// Размеры родного меню: стоя по снимку с iPhone (390 pt), лёжа по симулятору. По вертикали всё отсчитано от низа клавиатуры до середины ряда.
    struct Shape {
        var tabs: CGFloat, last: CGFloat, pitch: CGFloat, rows: Int, head: CGFloat, find: CGFloat   // разделы, нижний ряд, шаг, рядов; заголовок над верхним рядом, поиск над заголовком
        var col: CGFloat, side: CGFloat, between: CGFloat, width: CGFloat? = nil                              // шаг колонок, поле слева, промежуток разделов; ширина, если меню уже экрана
        var top: CGFloat = 0, size: CGFloat = 32, titled = true
        var first: CGFloat { last + pitch * CGFloat(rows - 1) }
        var height: CGFloat { first + head + find + 20 + top }
    }
    static func shape(width: CGFloat, compact: Bool) -> Shape {
        // У Apple над полем поиска 10 pt. Свой отступ нужен всегда: симулятор рисует над меню стекло, а настоящий iPhone — нет, и поле прилипало к краю.
        let top: CGFloat = 10
        if compact { return KeyStyle.latest ? Shape(tabs: 21, last: 64, pitch: 45.33, rows: 3, head: 30.5, find: 37.5, col: 40, side: 3, between: 16, width: 626.7, top: top) : Shape(tabs: 19, last: 62.3, pitch: 45.33, rows: 3, head: 30, find: 37.5, col: 40, side: 3, between: 16, width: 626.7, top: top) }
        // Разделы у Apple на 2,7 pt ниже, но там кружок выбранного срезал бы край нашего окна.
        return Shape(tabs: 15, last: 71, pitch: 52, rows: 4, head: 13, find: 35, col: 52, side: 7.2, between: 14, top: top, size: 36, titled: false)
    }
    var compact = false { didSet { setNeedsLayout() } }
    override func layoutSubviews() {
        super.layoutSubviews(); let all = bounds.width, H = bounds.height; guard all > 0 else { return }
        let g = EmojiPanel.shape(width: all, compact: compact), W = min(all, g.width ?? all), X = (all - W) / 2, wide = g.width != nil, k = W / 390
        if size != g.size { size = g.size; grid.reloadData() }; titles.forEach { $0.isHidden = !g.titled }
        let one = H - g.first, title = one - g.head
        field.frame = CGRect(x: X + 9, y: title - g.find - 20, width: W - 18, height: 40)
        grid.frame = CGRect(x: X, y: title - 13, width: W, height: g.first - g.last + g.pitch / 2 + g.head + 13)
        layout.rows = g.rows; layout.cell = CGSize(width: g.col, height: g.pitch); layout.top = g.head + 13 - g.pitch / 2; layout.side = g.side; layout.between = g.between; layout.invalidateLayout()
        let y = H - g.tabs, start = wide ? 101.5 : 63.2 * k, step = wide ? 35.4 : 26.35 * k
        abc.bounds = CGRect(x: 0, y: 0, width: 52, height: 40); abc.center = CGPoint(x: X + (wide ? 36.5 : 26.9 * k), y: y)
        del.bounds = CGRect(x: 0, y: 0, width: 48, height: 40); del.center = CGPoint(x: X + (wide ? 592.7 : W - 23.0 * k), y: y)
        for (i, b) in ([outer[0]] + tabs + [outer[1]]).enumerated() { b.bounds = CGRect(x: 0, y: 0, width: step, height: 40); b.center = CGPoint(x: X + start + step * CGFloat(i), y: y) }
        mark.bounds = CGRect(x: 0, y: 0, width: 30, height: 30); mark.layer.cornerRadius = 15; highlight()
        titles.forEach { $0.sizeToFit() }; grid.layoutIfNeeded(); headings()
    }
    private var size: CGFloat = 32
    var fieldFrame: CGRect { field.frame }
    var tabFrames: [CGRect] { ([outer[0]] + tabs + [outer[1]]).map { CGRect(x: $0.center.x - $0.bounds.width / 2, y: $0.center.y - $0.bounds.height / 2, width: $0.bounds.width, height: $0.bounds.height) } }
    func cellFrame(_ item: Int, _ section: Int) -> CGRect { (layout.layoutAttributesForItem(at: IndexPath(item: item, section: section))?.frame ?? .zero).offsetBy(dx: grid.frame.minX - grid.contentOffset.x, dy: grid.frame.minY) }
    /// Название раздела едет вместе с ним и держится у левого края, пока раздел виден.
    private func headings() {
        guard layout.starts.count == titles.count else { return }; let inset = (layout.cell.width - 32) / 2 + 2, x = grid.contentOffset.x
        for (i, l) in titles.enumerated() { let a = layout.starts[i] + inset; l.frame.origin = CGPoint(x: min(max(a, x + layout.side + inset), max(a, layout.end(i) - l.bounds.width)), y: 13 - l.bounds.height / 2) }
    }
    func scrollViewDidScroll(_ s: UIScrollView) {
        headings(); dropBubble(); guard !jumping, let i = layout.starts.lastIndex(where: { $0 <= s.contentOffset.x + bounds.width * 0.4 }), i != section else { return }
        section = i; highlight()
    }
    private var jumping = false
    private func go(_ i: Int) {
        guard layout.starts.indices.contains(i) else { return }; section = i; highlight(); jumping = true
        grid.setContentOffset(CGPoint(x: min(layout.starts[i] - layout.side, max(0, layout.collectionViewContentSize.width - grid.bounds.width)), y: 0), animated: false); headings(); jumping = false
    }
    private func startDelete() {
        onDelete?(false); repeating?.invalidate(); var n = 0
        repeating = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in n += 1; if n > 4 { self?.onDelete?(true) } }
    }

    // MARK: сетка
    func numberOfSections(in c: UICollectionView) -> Int { book.count }
    func collectionView(_ c: UICollectionView, numberOfItemsInSection s: Int) -> Int { book[s].items.count }
    private func face(_ i: IndexPath) -> String { let e = book[i.section].items[i.item]; return i.section == 0 ? e.text : tones[e.text] ?? e.text }
    func collectionView(_ c: UICollectionView, cellForItemAt i: IndexPath) -> UICollectionViewCell {
        let x = c.dequeueReusableCell(withReuseIdentifier: "e", for: i); if let x = x as? EmojiCell { let t = face(i); x.label.font = .systemFont(ofSize: size); x.label.text = t; x.accessibilityLabel = t }; return x
    }
    func collectionView(_ c: UICollectionView, didSelectItemAt i: IndexPath) { if bubble != nil { return dropBubble() }; pick(face(i)) }
    func pick(_ e: String) { EmojiBook.used(e); onPick?(e) }

    // MARK: тон кожи
    @objc private func held(_ g: UILongPressGestureRecognizer) {
        switch g.state {
        case .began:
            guard let i = grid.indexPathForItem(at: g.location(in: grid)), let c = grid.cellForItem(at: i) else { return }
            let e = book[i.section].items[i.item], all = i.section == 0 ? e.tones : e.tones.isEmpty ? [] : [e.text] + e.tones; guard !all.isEmpty else { return }
            dropBubble(); let b = ToneBubble(all, style, size); b.place(over: c.convert(c.bounds, to: self), in: bounds); addSubview(b); bubble = b
            b.onPick = { [weak self] t in guard let self else { return }; self.tones[all[0]] = t; EmojiBook.tones = self.tones; self.dropBubble(); self.grid.reloadData(); self.pick(t) }
        case .changed: bubble?.track(g.location(in: bubble))
        case .ended: bubble?.release()
        default: break
        }
    }
    private func dropBubble() { bubble?.removeFromSuperview(); bubble = nil }
}

/// Шесть вариантов кожи над эмодзи.
final class ToneBubble: UIView {
    var onPick: ((String) -> Void)?
    private var cells: [UIButton] = [], all: [String], chosen: Int?
    init(_ a: [String], _ s: KeyStyle, _ size: CGFloat) {
        all = a; super.init(frame: CGRect(x: 0, y: 0, width: 44 * CGFloat(a.count) + 12, height: 52)); backgroundColor = s.dark ? UIColor(white: 0.28, alpha: 1) : .white; layer.cornerRadius = 26
        layer.shadowColor = UIColor.black.cgColor; layer.shadowOpacity = 0.25; layer.shadowRadius = 8; layer.shadowOffset = CGSize(width: 0, height: 2)
        for (i, t) in a.enumerated() {
            let b = UIButton(type: .custom); b.setTitle(t, for: .normal); b.titleLabel?.font = .systemFont(ofSize: size); b.layer.cornerRadius = 10; b.frame = CGRect(x: 6 + 44 * CGFloat(i), y: 4, width: 44, height: 44)
            b.addAction(UIAction { [weak self] _ in self?.onPick?(t) }, for: .touchUpInside); addSubview(b); cells.append(b)
        }
    }
    required init?(coder: NSCoder) { fatalError() }
    func place(over r: CGRect, in b: CGRect) { let y = r.minY - bounds.height - 2; frame.origin = CGPoint(x: min(max(4, r.midX - bounds.width / 2), b.width - bounds.width - 4), y: y >= 0 ? y : r.maxY + 2) }
    func track(_ p: CGPoint) { chosen = bounds.insetBy(dx: 0, dy: -14).contains(p) ? cells.firstIndex { $0.frame.minX <= p.x && p.x < $0.frame.maxX } : nil; for (i, c) in cells.enumerated() { c.backgroundColor = i == chosen ? .systemBlue : .clear } }
    /// Палец отпустили на варианте — берём его; отпустили мимо — варианты остаются на экране.
    func release() { if let i = chosen { onPick?(all[i]) } }
}

/// Поиск эмодзи: поле и строка найденного над клавишами.
final class EmojiSearch: UIView {
    static let extra: CGFloat = 52
    var fieldFrame: CGRect { field.frame }
    var onPick: ((String) -> Void)?, onClose: (() -> Void)?
    private(set) var query = "", found: [EmojiBook.Item] = []
    private let book: [EmojiBook.Section], field = EmojiField(), close = UIButton(type: .system), row = UIScrollView(), none = UILabel(); private var buttons: [UIButton] = []
    init(_ b: [EmojiBook.Section]) {
        book = Array(b.dropFirst()); super.init(frame: .zero); [field, close, row, none].forEach(addSubview); row.showsHorizontalScrollIndicator = false
        none.text = "Ничего не найдено"; none.font = .systemFont(ofSize: 15); none.textAlignment = .center
        close.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 17)), for: .normal); close.accessibilityLabel = "Закрыть поиск"; close.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside); set("")
    }
    required init?(coder: NSCoder) { fatalError() }
    func paint(_ s: KeyStyle) { field.paint(s); close.tintColor = s.text.withAlphaComponent(0.55); none.textColor = s.text.withAlphaComponent(0.55) }
    func set(_ q: String) {
        query = q; field.show(q, typing: true); found = q.isEmpty ? EmojiBook.frequent(24).map { .init(text: $0) } : EmojiBook.find(q, in: book); none.isHidden = !found.isEmpty
        let t = EmojiBook.tones; buttons.forEach { $0.removeFromSuperview() }
        buttons = found.enumerated().map { i, e in
            let s = t[e.text] ?? e.text, b = UIButton(type: .custom); b.setTitle(s, for: .normal); b.titleLabel?.font = .systemFont(ofSize: 31); b.frame = CGRect(x: 6 + 44 * CGFloat(i), y: 0, width: 44, height: 42)
            b.addAction(UIAction { [weak self] _ in EmojiBook.used(s); self?.onPick?(s) }, for: .touchUpInside); row.addSubview(b); return b
        }
        row.contentSize = CGSize(width: 12 + 44 * CGFloat(buttons.count), height: 42); row.contentOffset = .zero
    }
    override func layoutSubviews() {
        super.layoutSubviews(); let W = bounds.width, H = bounds.height; let y = max(0, min(10, H - 80)); field.frame = CGRect(x: 8, y: y, width: W - 16, height: 34); close.frame = CGRect(x: W - 44, y: y, width: 34, height: 34)
        row.frame = CGRect(x: 0, y: H - 45, width: W, height: 42); none.frame = row.frame
    }
}
