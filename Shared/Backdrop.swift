import UIKit

/// Тонкое матовое стекло под всеми клавишами.
///
/// iOS иногда забывает под чужой клавиатурой клавиши родной: переключился с английской Apple на «Клаву», а «q w e r t y» просвечивают
/// сквозь её полупрозрачные клавиши. Убрать их расширение не может, только закрыть. Глухая заливка заметна плитой на цветном фоне,
/// а сквозь самый тонкий материал остаётся ровный тон, почти как у стекла системы.
final class Backdrop: UIView {
    private let glass = UIVisualEffectView(effect: nil), shade = UIView(), hole = UIView(), shape = CAShapeLayer()
    private var dark: Bool?, seen = CGSize.zero
    override init(frame: CGRect) {
        super.init(frame: frame); isUserInteractionEnabled = false; isAccessibilityElement = false
        hole.layer.addSublayer(shape); shape.fillColor = UIColor.black.cgColor; glass.mask = hole; glass.contentView.addSubview(shade); addSubview(glass)
    }
    required init?(coder: NSCoder) { fatalError() }
    /// solid — тема «Клавы» не совпала с темой системы: стекло там чужого цвета, закрашиваем целиком.
    func paint(dark d: Bool, solid: UIColor?) {
        if d != dark { dark = d; glass.effect = UIBlurEffect(style: d ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight) }
        shade.backgroundColor = solid ?? .black; shade.alpha = solid != nil ? 1 : d ? 0.22 : 0   // тёмный материал светлее стекла системы
    }
    override func layoutSubviews() {
        super.layoutSubviews(); guard bounds.size != seen, bounds.width > 4, bounds.height > 60 else { return }; seen = bounds.size
        // Ободок стекла шириной 1 pt рисует система, его не закрываем. Стоя низ прямой: дальше идёт ряд с глобусом. Лёжа панель доходит до скруглённого низа экрана.
        glass.frame = CGRect(x: 1, y: 1, width: bounds.width - 2, height: bounds.height - 1); shade.frame = glass.bounds; hole.frame = glass.bounds
        shape.path = Backdrop.outline(glass.bounds.size, top: 25, bottom: bounds.width > bounds.height * 2.4 ? 50 : 0).cgPath
    }
    static func outline(_ s: CGSize, top t: CGFloat, bottom b: CGFloat) -> UIBezierPath {
        let p = UIBezierPath(), w = s.width, h = s.height; p.move(to: CGPoint(x: 0, y: t))
        p.addArc(withCenter: CGPoint(x: t, y: t), radius: t, startAngle: .pi, endAngle: .pi * 1.5, clockwise: true)
        p.addArc(withCenter: CGPoint(x: w - t, y: t), radius: t, startAngle: .pi * 1.5, endAngle: .pi * 2, clockwise: true)
        if b > 0 {
            p.addArc(withCenter: CGPoint(x: w - b, y: h - b), radius: b, startAngle: 0, endAngle: .pi / 2, clockwise: true)
            p.addArc(withCenter: CGPoint(x: b, y: h - b), radius: b, startAngle: .pi / 2, endAngle: .pi, clockwise: true)
        } else { p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)) }
        p.close(); return p
    }
}
