import UIKit

/// Значки разделов в меню эмодзи: своих таких у системы для чужих клавиатур нет, поэтому рисуем. В тёмной теме залитые, в светлой контурные.
/// Запись: `f` залить, `s <толщина>` обвести, `cf` и `cs` то же, но вырезать. Дальше путь: M L H V C Q Z, O — овал (центр, радиусы), R — скруглённый прямоугольник.
/// Поле 296 единиц — это 22 pt.
enum EmojiIcons {
    static let dark: [String: String] = [
        "clock": "s 12 O 148 152 102 102 ; s 12 M 151 72 V 155 H 94",
        "face": "f O 148 152 108 108 ; cf O 111 121 13 15 O 183 121 13 15 ; cf M 76 160 Q 148 180 219 160 C 215 205 185 228 148 228 C 110 228 80 205 76 160 Z ; f M 91 175 Q 148 191 204 175 C 199 197 176 204 148 204 C 119 204 97 197 91 175 Z",
        "bear": "f O 91 91 46 46 ; f O 211 91 46 46 ; f M 88 112 C 100 76 125 62 150 62 C 176 62 202 76 214 112 C 224 132 258 150 258 185 C 258 216 235 238 205 239 C 195 253 175 261 150 261 C 125 261 107 253 97 239 C 65 238 42 216 42 185 C 42 150 78 132 88 112 Z ; cf O 110 156 12 14 O 191 156 12 14 ; cf M 130 183 H 170 C 172 196 160 208 150 210 C 140 208 128 196 130 183 Z ; cs 7 M 150 208 V 226 M 130 228 Q 141 239 150 227 Q 159 239 170 228",
        "food": "f M 40 94 H 153 L 150 134 C 105 136 82 152 80 188 V 258 H 57 Z ; s 11 M 127 96 L 139 52 L 182 67 ; f M 86 187 C 84 152 118 142 168 142 C 218 142 254 152 252 187 Z ; f R 85 199 171 30 9 ; cs 6 M 82 197 L 168 217 L 258 197 ; f R 84 237 170 24 11",
        "ball": "s 8 O 148 152 104 104 ; f M 130 97 L 160 78 L 193 92 L 192 128 L 163 143 L 133 127 Z M 98 150 L 128 132 L 162 150 L 162 183 L 130 202 L 98 185 Z M 137 212 L 163 194 L 194 200 L 190 232 L 165 240 L 135 230 Z M 92 66 L 120 53 L 160 56 L 158 68 L 125 84 L 97 82 Z M 205 91 L 222 92 L 244 130 L 246 147 L 225 152 L 204 135 Z M 50 135 L 75 130 L 88 150 L 85 195 L 72 205 L 52 172 Z M 244 166 L 236 197 L 212 228 L 202 222 L 203 195 L 230 168 Z M 54 120 L 81 75 L 88 82 L 78 105 L 58 122 Z M 104 243 L 130 237 L 158 245 L 148 252 L 122 250 Z",
        "city": "s 13 M 46 247 V 132 H 92 V 52 H 173 V 124 M 173 106 H 250 V 247 ; f R 112 72 14 14 0 R 139 72 14 14 0 R 112 99 14 14 0 R 139 99 14 14 0 R 215 126 14 14 0 R 215 153 14 14 0 R 67 153 14 14 0 ; s 12 M 101 192 C 101 152 114 141 148 141 C 183 141 197 152 197 192 ; f R 77 188 143 53 13 ; f R 81 228 26 32 8 ; f R 189 228 26 32 8 ; cf O 96 209 10 10 O 200 209 10 10 ; cs 7 M 114 224 H 183",
        "bulb": "f M 147 45 C 191 45 224 78 224 120 C 224 163 182 172 179 216 V 240 C 179 253 174 259 163 259 H 131 C 120 259 116 253 116 240 V 216 C 112 172 71 163 71 120 C 71 78 103 45 147 45 Z ; cf R 129 217 38 28 3 ; cs 6 M 128 148 L 147 165 L 166 148 M 147 165 V 203 ; cf O 128 147 9 9 O 166 147 9 9",
        "signs": "s 12 M 50 60 H 147 M 50 87 H 147 ; s 14 M 98 87 V 147 ; f O 181 131 20 15 ; s 12 M 201 46 V 131 ; f M 195 46 H 205 C 212 72 240 80 240 107 C 240 118 236 124 231 130 C 232 105 217 95 201 92 Z ; t & 95 213 ; t % 200 213",
        "flag": "s 13 M 83 62 V 251 ; f M 77 64 C 95 79 117 79 146 65 C 175 52 206 60 225 73 V 181 C 206 167 176 164 150 175 C 121 188 100 186 83 177 Z",
    ]
    static let light: [String: String] = [
        "clock": dark["clock"]!,
        "face": "s 11 O 148 152 103 103 ; f O 115 127 10 14 O 179 126 10 14 ; s 9 M 85 171 Q 148 186 211 171 C 207 209 180 227 148 227 C 115 227 88 209 85 171 Z ; f M 90 195 Q 148 213 206 195 C 197 219 175 230 148 230 C 120 230 99 219 90 195 Z",
        "bear": "s 11 M 78 124 C 38 104 46 50 90 50 C 107 50 120 58 127 72 ; s 11 M 222 124 C 262 104 254 50 210 50 C 193 50 180 58 173 72 ; s 11 M 80 124 C 92 88 118 70 150 70 C 182 70 208 88 220 124 C 226 142 252 154 252 186 C 252 214 232 232 203 232 C 194 246 174 254 150 254 C 126 254 106 246 97 232 C 68 232 48 214 48 186 C 48 154 74 142 80 124 Z ; f O 110 157 10 14 O 191 157 10 14 ; f M 130 184 H 170 C 172 197 160 208 150 210 C 140 208 128 197 130 184 Z ; s 7 M 150 208 V 226 M 130 224 Q 137 233 150 226 Q 163 233 170 224",
        "food": "s 11 M 147 136 L 150 99 H 46 L 63 254 H 92 ; s 11 M 127 96 L 139 52 L 182 67 ; s 10 M 83 168 C 83 146 125 141 167 141 C 210 141 251 146 251 168 C 251 179 243 183 232 183 H 102 C 91 183 83 179 83 168 Z ; s 7 M 78 190 H 256 ; f M 78 200 C 98 192 120 205 168 220 C 214 205 236 192 256 200 V 214 C 256 223 250 227 242 227 H 92 C 84 227 78 223 78 214 Z ; s 10 R 83 232 169 23 11",
        "ball": "f O 148 152 108 108 ; cf M 130 97 L 160 78 L 193 92 L 192 128 L 163 143 L 133 127 Z M 98 150 L 128 132 L 162 150 L 162 183 L 130 202 L 98 185 Z M 137 212 L 163 194 L 194 200 L 190 232 L 165 240 L 135 230 Z M 92 66 L 120 53 L 160 56 L 158 68 L 125 84 L 97 82 Z M 205 91 L 222 92 L 244 130 L 246 147 L 225 152 L 204 135 Z M 50 135 L 75 130 L 88 150 L 85 195 L 72 205 L 52 172 Z M 244 166 L 236 197 L 212 228 L 202 222 L 203 195 L 230 168 Z M 54 120 L 81 75 L 88 82 L 78 105 L 58 122 Z M 104 243 L 130 237 L 158 245 L 148 252 L 122 250 Z",
        "city": "s 11 M 46 247 V 132 H 92 V 52 H 173 V 124 M 173 106 H 250 V 247 ; f R 112 72 14 14 0 R 139 72 14 14 0 R 112 99 14 14 0 R 139 99 14 14 0 R 215 126 14 14 0 R 215 153 14 14 0 R 67 153 14 14 0 ; s 11 M 101 192 C 101 152 114 141 148 141 C 183 141 197 152 197 192 ; f R 73 188 150 52 13 ; f R 81 236 26 24 3 ; f R 189 236 26 24 3 ; cf O 96 208 11 11 O 200 208 11 11 ; cs 8 M 82 228 H 214",
        "bulb": "s 11 M 147 50 C 188 50 219 80 219 120 C 219 161 177 172 174 215 V 239 C 174 250 169 254 161 254 H 133 C 125 254 121 250 121 239 V 215 C 117 172 76 161 76 120 C 76 80 106 50 147 50 Z ; s 10 M 118 214 H 177 M 128 233 H 150 ; s 7 M 128 148 L 147 165 L 166 148 M 147 165 V 197 ; f O 128 147 9 9 O 166 147 9 9",
        "signs": dark["signs"]!,
        "flag": "s 12 M 79 62 V 251 ; s 10 M 79 70 C 97 84 119 82 146 69 C 173 57 198 63 215 74 V 175 C 198 162 173 159 148 170 C 121 182 98 180 82 169",
    ]
    private static var made: [String: UIImage] = [:]
    static func image(_ name: String, dark d: Bool, side: CGFloat = 22) -> UIImage? {
        let id = name + (d ? "d" : "l") + "\(side)"; if let x = made[id] { return x }
        guard let s = (d ? dark : light)[name] else { return nil }
        let x = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { r in
            let c = r.cgContext; c.scaleBy(x: side / 296, y: side / 296); UIColor.black.set()
            for part in s.components(separatedBy: " ; ") { draw(part.split(separator: " ").map(String.init), c) }
        }.withRenderingMode(.alwaysTemplate)
        made[id] = x; return x
    }
    private static func draw(_ w: [String], _ c: CGContext) {
        guard let kind = w.first else { return }
        if kind == "t" {   // знак шрифтом: какой и где середина
            guard w.count > 3, let x = Double(w[2]), let y = Double(w[3]) else { return }
            let t = NSAttributedString(string: w[1], attributes: [.font: UIFont.systemFont(ofSize: 128, weight: .medium), .foregroundColor: UIColor.black]), z = t.size(); t.draw(at: CGPoint(x: CGFloat(x) - z.width / 2, y: CGFloat(y) - z.height / 2)); return
        }
        let stroke = kind.hasSuffix("s"), p = path(Array(w.dropFirst(stroke ? 2 : 1))); c.setBlendMode(kind.hasPrefix("c") ? .clear : .normal)
        if stroke { p.lineWidth = CGFloat(Double(w[1]) ?? 10); p.lineJoinStyle = .miter; p.stroke(with: kind.hasPrefix("c") ? .clear : .normal, alpha: 1) } else { p.fill(with: kind.hasPrefix("c") ? .clear : .normal, alpha: 1) }
        c.setBlendMode(.normal)
    }
    private static func path(_ w: [String]) -> UIBezierPath {
        let p = UIBezierPath(); var i = 0, at = CGPoint.zero
        func n() -> CGFloat { defer { i += 1 }; return i < w.count ? CGFloat(Double(w[i]) ?? 0) : 0 }
        func pt() -> CGPoint { let x = n(); return CGPoint(x: x, y: n()) }
        while i < w.count {
            let k = w[i]; i += 1
            switch k {
            case "M": at = pt(); p.move(to: at)
            case "L": at = pt(); p.addLine(to: at)
            case "H": at.x = n(); p.addLine(to: at)
            case "V": at.y = n(); p.addLine(to: at)
            case "Q": let a = pt(); at = pt(); p.addQuadCurve(to: at, controlPoint: a)
            case "C": let a = pt(), b = pt(); at = pt(); p.addCurve(to: at, controlPoint1: a, controlPoint2: b)
            case "O": let o = pt(), r = pt(); p.append(UIBezierPath(ovalIn: CGRect(x: o.x - r.x, y: o.y - r.y, width: r.x * 2, height: r.y * 2)))
            case "R": let o = pt(), z = pt(), r = n(); p.append(UIBezierPath(roundedRect: CGRect(x: o.x, y: o.y, width: z.x, height: z.y), cornerRadius: r))
            case "Z": p.close()
            default: break
            }
        }
        return p
    }
}
