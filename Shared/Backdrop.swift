import UIKit

/// Тонкое матовое стекло под всеми клавишами.
///
/// iOS иногда забывает под чужой клавиатурой клавиши родной: переключился с английской Apple на «Клаву», а «q w e r t y» просвечивают
/// сквозь её полупрозрачные клавиши. Убрать их расширение не может, только закрыть. Глухая заливка заметна плитой на цветном фоне,
/// а сквозь самый тонкий материал остаётся ровный тон, почти как у стекла системы.
final class Backdrop: UIView {
    private let glass = UIVisualEffectView(effect: nil), shade = UIView()
    private var dark: Bool?, seen = CGSize.zero, whole = false, wide = true
    override init(frame: CGRect) {
        super.init(frame: frame); isUserInteractionEnabled = false; isAccessibilityElement = false
        glass.clipsToBounds = true; glass.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]; glass.contentView.addSubview(shade); addSubview(glass)
    }
    required init?(coder: NSCoder) { fatalError() }
    /// solid — тема «Клавы» не совпала с темой системы: стекло там чужого цвета, закрашиваем целиком.
    func paint(dark d: Bool, solid: UIColor?) {
        if d != dark { dark = d; glass.effect = UIBlurEffect(style: d ? .systemUltraThinMaterialDark : .systemUltraThinMaterialLight) }
        shade.backgroundColor = solid ?? .black; shade.alpha = solid != nil ? 1 : d ? 0.325 : 0.013   // материал светлее стекла системы: доводим до её тона
        if (solid != nil) != whole { whole = solid != nil; soften() }
    }
    override func layoutSubviews() {
        super.layoutSubviews(); guard bounds.size != seen, bounds.width > 4, bounds.height > 60 else { return }; seen = bounds.size
        // Ободок стекла шириной 1 pt рисует система, его не закрываем. Верхние углы — как у панели, низ прямой: дальше идёт ряд с глобусом.
        // Лёжа расширению достаётся только середина панели, без её углов.
        glass.frame = CGRect(x: 1, y: 1, width: bounds.width - 2, height: bounds.height - 1); shade.frame = glass.bounds
        let screen = UIScreen.main.bounds.size; wide = abs(bounds.width - screen.width) < 2 || abs(bounds.width - screen.height) < 2
        glass.layer.cornerRadius = wide ? 25 : 8; soften()
    }
    /// Края сходят на нет: у стекла системы своя граница, и вторая рядом с ней выглядела плитой на плите.
    private func soften() {
        let size = glass.bounds.size; guard !whole, size.width > 4, size.height > 60 else { glass.mask = nil; return }
        let side: CGFloat = wide ? 0 : 14, m = UIImageView(image: Backdrop.veil(size, top: 26, bottom: 9, side: side)); m.frame = glass.bounds; glass.mask = m
    }
    private static func veil(_ size: CGSize, top: CGFloat, bottom: CGFloat, side: CGFloat) -> UIImage {
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = false
        return UIGraphicsImageRenderer(size: size, format: f).image { x in
            let c = x.cgContext, clear = UIColor.clear.cgColor, full = UIColor.black.cgColor
            func fade(_ a: CGFloat, _ b: CGFloat, _ n: CGFloat, _ from: CGPoint, _ to: CGPoint) {
                guard let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [clear, full, full, clear] as CFArray, locations: [0, a / n, 1 - b / n, 1]) else { return }
                c.drawLinearGradient(g, start: from, end: to, options: [])
            }
            fade(top, bottom, size.height, .zero, CGPoint(x: 0, y: size.height))
            if side > 0 { c.setBlendMode(.destinationIn); fade(side, side, size.width, .zero, CGPoint(x: size.width, y: 0)) }
        }
    }
}
