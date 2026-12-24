import UIKit
import KlavaCore

/// Быстрые настройки прямо в клавиатуре (долгое нажатие на 123). Работают при любой подписи приложения.
final class QuickPanel: UIView {
    var onChange: ((Settings) -> Void)?, onClose: (() -> Void)?
    private var settings = Settings(), style = KeyStyle(dark: false), chips: [(button: UIButton, on: (Settings) -> Bool)] = []
    private let scroll = UIScrollView(), done = UIButton(type: .system)
    private static let toggles: [(String, WritableKeyPath<Settings, Bool>)] = [("Пауза", \.paused), ("Запятые", \.commas), ("С большой буквы", \.sentence), ("Опечатки", \.typos), ("Раскладка", \.layout), ("Слипшиеся слова", \.split), ("Имена и города", \.names), ("Окончания", \.endings), ("Буква ё", \.yo), ("Подсказки", \.hints), ("Сокращения", \.readyShortcuts), ("Звук", \.keySound), ("Вибрация", \.haptics), ("Эконом-режим", \.eco), ("Клавиша языка", \.globeKey)]
    override init(frame: CGRect) {
        super.init(frame: frame); addSubview(scroll)
        done.setTitle("Готово", for: .normal); done.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold); done.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .touchUpInside); addSubview(done)
        for (l, t) in [(Settings.Level.careful, "Бережно"), (.balance, "Баланс"), (.bold, "Смело")] { chip(t, { $0.level == l }) { $0.level = l } }
        for (t, k) in Self.toggles { chip(t, { $0[keyPath: k] }) { $0[keyPath: k].toggle() } }
    }
    required init?(coder: NSCoder) { fatalError() }
    private func chip(_ t: String, _ on: @escaping (Settings) -> Bool, _ change: @escaping (inout Settings) -> Void) {
        let b = UIButton(type: .custom); b.setTitle(t, for: .normal); b.titleLabel?.font = .systemFont(ofSize: 15); b.layer.cornerRadius = 9
        b.addAction(UIAction { [weak self] _ in guard let self else { return }; change(&self.settings); self.paint(); self.onChange?(self.settings) }, for: .touchUpInside)
        scroll.addSubview(b); chips.append((b, on))
    }
    func show(_ s: Settings, _ style: KeyStyle) { settings = s; self.style = style; paint(); setNeedsLayout() }
    private func paint() {
        for (b, on) in chips { let o = on(settings); b.setTitleColor(o ? .white : style.text, for: .normal); b.backgroundColor = o ? .systemBlue : style.key; b.accessibilityTraits = o ? [.button, .selected] : .button }
        done.tintColor = style.text
    }
    /// Для проверки в тестах: нажать всё по очереди.
    func pressAll() { for (b, _) in chips { b.sendActions(for: .touchUpInside) } }
    override func layoutSubviews() {
        super.layoutSubviews(); scroll.frame = CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height - 40); done.frame = CGRect(x: bounds.width / 2 - 50, y: bounds.height - 40, width: 100, height: 40)
        var x: CGFloat = 8, y: CGFloat = 6
        for (b, _) in chips { let w = b.intrinsicContentSize.width + 24; if x + w > bounds.width - 8 { x = 8; y += 42 }; b.frame = CGRect(x: x, y: y, width: w, height: 35); x += w + 7 }
        scroll.contentSize = CGSize(width: bounds.width, height: y + 42)
    }
}
