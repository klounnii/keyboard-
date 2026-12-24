import UIKit
import KlavaCore

final class EmojiPanel: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    var onPick: ((String) -> Void)?, onClose: (() -> Void)?, onDelete: (() -> Void)?
    private let grid: UICollectionView, abc = UIButton(type: .system), del = UIButton(type: .system)
    private var list: [String] = []
    static let all = "😀 😃 😄 😁 😆 😅 😂 🤣 🥲 ☺️ 😊 😇 🙂 🙃 😉 😌 😍 🥰 😘 😗 😚 😋 😛 😝 😜 🤪 🤨 🧐 🤓 😎 🥸 🤩 🥳 😏 😒 😞 😔 😟 😕 🙁 ☹️ 😣 😖 😫 😩 🥺 😢 😭 😤 😠 😡 🤬 🤯 😳 🥵 🥶 😱 😨 😰 😥 😓 🫣 🤗 🫡 🤔 🫢 🤭 🤫 🤥 😶 😐 😑 😬 🫠 🙄 😯 😦 😧 😮 😲 🥱 😴 🤤 😪 😵 🤐 🥴 🤢 🤮 🤧 😷 🤒 🤕 🤑 🤠 😈 👿 👻 💀 👽 🤖 🎃 😺 😸 😹 😻 😼 😽 🙀 😿 😾 👋 🤚 🖐️ ✋ 🖖 🫶 👌 🤌 🤏 ✌️ 🤞 🫰 🤟 🤘 🤙 👈 👉 👆 🖕 👇 ☝️ 👍 👎 ✊ 👊 🤛 🤜 👏 🙌 👐 🤲 🤝 🙏 ✍️ 💅 🤳 💪 👀 👁️ 👅 👄 🧠 🫀 👶 👦 👧 👨 👩 🧑‍💻 🤷 🤷‍♂️ 🤷‍♀️ 🤦 🤦‍♂️ 🤦‍♀️ 💃 🕺 ❤️ 🧡 💛 💚 💙 💜 🖤 🤍 🤎 💔 ❤️‍🔥 ❤️‍🩹 💕 💞 💓 💗 💖 💘 💝 💯 💢 💥 💫 💦 💨 💬 💤 🔥 ✨ ⭐️ 🌟 ⚡️ ☀️ 🌤️ ⛅️ 🌧️ ⛈️ ❄️ ☃️ 🌈 🌙 🌊 🐶 🐱 🐭 🐹 🐰 🦊 🐻 🐼 🐨 🐯 🦁 🐮 🐷 🐸 🐵 🙈 🙉 🙊 🐔 🐧 🐦 🦆 🦉 🐺 🐴 🦄 🐝 🦋 🐌 🐞 🐢 🐍 🐙 🐬 🐳 🦈 🌸 🌹 🌺 🌻 🌷 🌱 🌲 🌳 🌴 🌵 🍀 🍁 🍎 🍊 🍋 🍌 🍉 🍇 🍓 🍒 🍑 🥭 🍍 🥝 🍅 🥑 🥦 🥒 🌶️ 🌽 🥕 🍞 🥐 🧀 🥚 🍳 🥞 🥓 🍔 🍟 🍕 🌭 🥪 🌮 🌯 🥗 🍝 🍜 🍣 🍤 🍚 🍦 🍩 🍪 🎂 🍰 🍫 🍬 🍭 ☕️ 🍵 🥤 🍺 🍻 🥂 🍷 🥃 🍸 🍹 🍾 ⚽️ 🏀 🏈 🎾 🏐 🎱 🏓 🥊 🎯 🎮 🎲 🎸 🎹 🎤 🎧 🎬 🎨 🚗 🚕 🚌 🚓 🚑 🚀 ✈️ 🚁 ⛵️ 🚲 🏠 🏢 🏝️ 🗽 ⌚️ 📱 💻 ⌨️ 📷 📺 💡 🔋 💰 💵 💳 💎 🔧 🔨 🔑 🔒 🎁 🎈 🎉 🎊 📦 ✉️ 📌 📎 ✏️ 📚 📅 ✅ ❌ ❗️ ❓ ‼️ ⚠️ 🚫 ♻️ ➕ ➖ ➡️ ⬅️ ⬆️ ⬇️ 🔴 🟠 🟡 🟢 🔵 🟣 ⚫️ ⚪️ 🏳️ 🏴 🇷🇺 🇺🇸 🇺🇦 🇰🇿 🇧🇾 🇬🇪 🇹🇷 🇩🇪 🇫🇷 🇮🇹 🇪🇸 🇬🇧 🇨🇳 🇯🇵 🇰🇷".components(separatedBy: " ")
    override init(frame: CGRect) {
        let l = UICollectionViewFlowLayout(); l.itemSize = CGSize(width: 42, height: 42); l.minimumLineSpacing = 2; l.minimumInteritemSpacing = 0; l.sectionInset = UIEdgeInsets(top: 4, left: 6, bottom: 4, right: 6)
        grid = UICollectionView(frame: .zero, collectionViewLayout: l); super.init(frame: frame)
        grid.backgroundColor = .clear; grid.dataSource = self; grid.delegate = self; grid.register(UICollectionViewCell.self, forCellWithReuseIdentifier: "e"); addSubview(grid)
        abc.setTitle("АБВ", for: .normal); abc.titleLabel?.font = .systemFont(ofSize: 16); abc.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside); addSubview(abc)
        del.setImage(UIImage(systemName: "delete.left"), for: .normal); del.addAction(UIAction { [weak self] _ in self?.onDelete?() }, for: .touchUpInside); addSubview(del); reload()
    }
    required init?(coder: NSCoder) { fatalError() }
    func reload() { let r = UserDefaults.standard.stringArray(forKey: "emoji") ?? []; list = r + Self.all.filter { !r.contains($0) }; grid.reloadData(); grid.contentOffset = .zero }
    override func tintColorDidChange() { super.tintColorDidChange(); abc.tintColor = tintColor; del.tintColor = tintColor }
    override func layoutSubviews() { super.layoutSubviews(); let h = bounds.height; grid.frame = CGRect(x: 0, y: 0, width: bounds.width, height: h - 40); abc.frame = CGRect(x: 8, y: h - 40, width: 60, height: 40); del.frame = CGRect(x: bounds.width - 68, y: h - 40, width: 60, height: 40) }
    func collectionView(_ c: UICollectionView, numberOfItemsInSection s: Int) -> Int { list.count }
    func collectionView(_ c: UICollectionView, cellForItemAt i: IndexPath) -> UICollectionViewCell {
        let x = c.dequeueReusableCell(withReuseIdentifier: "e", for: i); let l = x.contentView.subviews.first as? UILabel ?? { let l = UILabel(frame: x.contentView.bounds); l.autoresizingMask = [.flexibleWidth, .flexibleHeight]; l.font = .systemFont(ofSize: 31); l.textAlignment = .center; x.contentView.addSubview(l); return l }()
        l.text = list[i.item]; return x
    }
    func collectionView(_ c: UICollectionView, didSelectItemAt i: IndexPath) {
        let e = list[i.item]; onPick?(e)
        var r = UserDefaults.standard.stringArray(forKey: "emoji") ?? []; r.removeAll { $0 == e }; r.insert(e, at: 0); UserDefaults.standard.set(Array(r.prefix(24)), forKey: "emoji")
    }
}

/// Быстрые настройки прямо в клавиатуре (долгое нажатие на 123). Работают при любой подписи приложения.
final class QuickPanel: UIView {
    var onChange: ((Settings) -> Void)?, onClose: (() -> Void)?
    private var settings = Settings(); private let scroll = UIScrollView(), done = UIButton(type: .system); private var chips: [UIButton] = []
    private static let toggles: [(String, WritableKeyPath<Settings, Bool>)] = [("Пауза", \.paused), ("Опечатки", \.typos), ("Раскладка", \.layout), ("Слипшиеся слова", \.split), ("Запятые", \.commas), ("Большие буквы", \.sentence), ("Имена и города", \.names), ("Окончания", \.endings), ("Буква ё", \.yo), ("Подсказки", \.hints), ("Сокращения", \.readyShortcuts), ("Звук", \.keySound), ("Вибрация", \.haptics), ("Эконом-режим", \.eco), ("Клавиша языка", \.globeKey)]
    override init(frame: CGRect) { super.init(frame: frame); addSubview(scroll); done.setTitle("Готово", for: .normal); done.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold); done.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside); addSubview(done) }
    required init?(coder: NSCoder) { fatalError() }
    func show(_ s: Settings, _ style: KeyStyle) {
        settings = s; chips.forEach { $0.removeFromSuperview() }; chips = []
        func chip(_ t: String, _ on: Bool, _ f: @escaping (inout Settings) -> Void) {
            let b = UIButton(type: .custom); b.setTitle(t, for: .normal); b.titleLabel?.font = .systemFont(ofSize: 15); b.setTitleColor(on ? .white : style.text, for: .normal); b.backgroundColor = on ? .systemBlue : style.key; b.layer.cornerRadius = 9
            b.accessibilityTraits = on ? [.button, .selected] : .button
            b.addAction(UIAction { [weak self] _ in guard let self else { return }; f(&self.settings); self.onChange?(self.settings); self.show(self.settings, style) }, for: .touchUpInside); scroll.addSubview(b); chips.append(b)
        }
        for (l, t) in [(Settings.Level.careful, "Бережно"), (.balance, "Баланс"), (.bold, "Смело")] { chip(t, s.level == l) { $0.level = l } }
        for (t, k) in Self.toggles { chip(t, s[keyPath: k]) { $0[keyPath: k].toggle() } }
        done.tintColor = style.text; setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews(); scroll.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 40); done.frame = CGRect(x: bounds.width / 2 - 50, y: bounds.height - 40, width: 100, height: 40)
        var x: CGFloat = 8, y: CGFloat = 6
        for b in chips { let w = b.intrinsicContentSize.width + 24; if x + w > bounds.width - 8 { x = 8; y += 42 }; b.frame = CGRect(x: x, y: y, width: w, height: 35); x += w + 7 }
        scroll.contentSize = CGSize(width: bounds.width, height: y + 42)
    }
}
