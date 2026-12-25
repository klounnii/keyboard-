import UIKit

/// Тонкое матовое стекло под всеми клавишами.
///
/// iOS иногда забывает под чужой клавиатурой клавиши родной: переключился с английской Apple на «Клаву», а «q w e r t y» просвечивают
/// сквозь её полупрозрачные клавиши. Убрать их расширение не может, только закрыть. Глухая заливка заметна плитой на цветном фоне,
/// а сквозь самый тонкий материал остаётся ровный тон, почти как у стекла системы.
final class Backdrop: UIView {
    private let glass = UIVisualEffectView(effect: nil), shade = UIView()
    private var dark: Bool?, seen = CGSize.zero
    override init(frame: CGRect) {
        super.init(frame: frame); isUserInteractionEnabled = false; isAccessibilityElement = false
        glass.clipsToBounds = true; glass.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]; glass.contentView.addSubview(shade); addSubview(glass)
    }
    required init?(coder: NSCoder) { fatalError() }
    /// solid — тема «Клавы» не совпала с темой системы: стекло там чужого цвета, закрашиваем целиком.
    func paint(dark d: Bool, solid: UIColor?) {
        if d != dark { dark = d; glass.effect = UIBlurEffect(style: d ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight) }
        shade.backgroundColor = solid ?? .black; shade.alpha = solid != nil ? 1 : d ? 0.22 : 0   // тёмный материал светлее стекла системы
    }
    override func layoutSubviews() {
        super.layoutSubviews(); guard bounds.size != seen, bounds.width > 4, bounds.height > 60 else { return }; seen = bounds.size
        // Ободок стекла шириной 1 pt рисует система, его не закрываем. Верхние углы — как у панели, низ прямой: дальше идёт ряд с глобусом.
        // Лёжа расширению достаётся только середина панели, без её углов.
        glass.frame = CGRect(x: 1, y: 1, width: bounds.width - 2, height: bounds.height - 1); shade.frame = glass.bounds
        let screen = UIScreen.main.bounds.size, whole = abs(bounds.width - screen.width) < 2 || abs(bounds.width - screen.height) < 2
        glass.layer.cornerRadius = whole ? 25 : 8
    }
}
