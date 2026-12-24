import UIKit

/// Значки разделов в меню эмодзи: таких у системы для чужих клавиатур нет, поэтому рисуем. Обведены по родному меню на iPhone.
/// Запись: `f` залить, `s <толщина>` обвести, `cf` и `cs` то же, но вырезать. Дальше путь: M L H V C Q Z, O — овал (центр, радиусы), R — скруглённый прямоугольник.
/// Поле 390 единиц — это 26 pt. Здесь же значки полоски над клавишами: одна толщина линий, один размер.
enum EmojiIcons {
    static let paths: [String: String] = [
        "translate": "s 23 M 52 98 H 212 ; s 23 M 132 62 V 98 ; s 23 M 178 98 C 164 150 122 196 58 222 ; s 23 M 92 134 C 112 176 146 204 188 216 ; s 23 M 186 334 L 262 156 L 338 334 ; s 23 M 212 276 H 312",
        "paste": "s 23 M 140 84 H 122 Q 86 84 86 120 V 298 Q 86 334 122 334 H 268 Q 304 334 304 298 V 120 Q 304 84 268 84 H 250 ; s 23 R 140 56 110 56 18 ; s 23 M 140 190 H 250 ; s 23 M 140 246 H 210",
        "close": "f O 195 195 135 135 ; cs 25 M 148 148 L 242 242 M 242 148 L 148 242",
        "sticker": "s 19 M 162 86 C 112 100 85 147 85 195 C 85 259 136 310 200 310 C 250 310 292 280 309 236 Q 313 225 304 216 L 178 90 Q 170 83 162 86 Z ; s 18 M 161 92 C 162 172 215 228 304 230",
        "clock": "s 19 O 195 195 110.5 110.5 ; s 19 M 195 122 V 200 H 134",
        "face": "f O 195 195 120 120 ; cf O 158 166 13 18 O 231 166 13 18 ; cf M 116 203 Q 195 213 275 203 C 270 247 240 278 195 278 C 150 278 121 247 116 203 Z ; f M 132 217 Q 195 226 259 217 L 251 237 Q 195 243 140 237 Z",
        "dog": "f M 144 68 C 100 74 53 132 50 190 C 50 211 66 211 76 200 C 88 182 98 166 110 156 C 108 120 120 90 144 68 Z ; f M 256 68 C 300 74 347 132 350 190 C 350 211 334 211 324 200 C 312 182 302 166 290 156 C 292 120 280 90 256 68 Z ; cs 24 M 200 80 C 246 80 276 104 276 150 C 280 178 304 196 304 230 C 304 256 280 273 250 271 C 230 270 215 266 200 266 C 185 266 170 270 150 271 C 120 273 97 256 97 230 C 97 196 122 178 124 150 C 124 104 154 80 200 80 Z ; f M 200 68 C 252 68 283 98 285 150 C 288 178 316 194 316 230 C 316 262 285 285 250 283 C 230 281 216 275 200 275 C 184 275 170 281 150 283 C 115 285 85 262 85 230 C 85 194 113 178 116 150 C 118 98 148 68 200 68 Z ; cf M 236 144 C 264 144 281 175 281 204 C 281 228 262 240 242 240 C 216 240 205 220 205 194 C 205 164 216 144 236 144 Z ; f O 244 205 17 27 ; cf O 244 205 11 21 ; f O 244 192 4 6 ; cf O 155 204 14 23 ; f O 155 190 5 7 ; cf M 183 237 H 217 C 215 252 207 260 200 263 C 193 260 185 252 183 237 Z ; f M 175 289 Q 188 291 200 284 Q 212 291 226 289 V 300 C 226 314 215 321 201 321 C 187 321 175 314 175 300 Z ; cs 6 M 201 285 V 300",
        "apple": "s 19 M 195 139 C 175 139 160 128 135 128 C 105 128 80 160 80 205 C 80 260 110 319 142 319 C 162 319 175 310 195 310 C 215 310 228 319 248 319 C 280 319 310 260 310 205 C 310 160 285 128 255 128 C 230 128 215 139 195 139 Z ; s 17 M 193 136 C 189 113 177 92 158 82 ; f M 195 130 C 195 96 213 70 249 62 C 251 96 232 124 195 130 Z",
        "ball": "f O 196 194 117 117 ; cf M 155 145 L 215 140 L 228 195 L 185 230 L 139 196 Z ; cs 7 M 155 145 L 130 117 M 215 140 L 233 110 M 228 195 L 274 207 M 185 230 L 187 288 M 139 196 L 98 212 ; cf M 210 96 C 236 101 263 117 277 132 L 233 116 Z ; cf M 295 172 C 299 202 291 236 271 252 C 266 234 270 212 274 203 Z ; cf M 147 285 C 170 276 205 276 237 285 C 210 298 175 298 147 285 Z ; cf M 96 186 C 95 208 100 228 112 244 C 114 230 109 214 102 207 Z ; cf M 110 155 C 118 134 131 120 148 111 L 134 124 Z",
        "city": "s 17 M 76 290 H 54 Q 44 290 44 278 V 258 C 44 242 56 240 56 224 C 56 196 74 185 110 178 C 121 176 128 172 134 163 C 156 125 175 89 215 88 H 264 C 295 88 305 105 325 145 C 343 180 350 205 349 238 C 356 254 354 262 354 278 Q 354 290 344 290 H 328 M 148 290 H 252 ; s 21 O 111 275 28 28 O 289 275 28 28 ; f M 160 180 H 280 Q 291 180 290 168 C 290 145 284 126 278 114 Q 274 106 262 106 H 226 C 196 106 170 140 152 168 Q 147 180 160 180 Z ; s 10 M 297 92 L 306 79 ; f M 52 222 C 52 205 70 192 88 190 C 92 205 80 220 56 226 Z ; f M 334 188 H 344 L 350 212 H 332 Z ; s 10 M 164 255 H 236",
        "bulb": "s 18 M 164 262 C 162 215 129 180 129 130 C 129 90 160 67 198 67 C 236 67 267 90 267 130 C 267 180 236 215 234 262 Z ; s 14 M 163 290 H 235 ; f M 165 307 H 232 C 230 322 215 331 198 331 C 182 331 167 322 165 307 Z",
        "heart": "s 19 M 198 303 C 140 255 90 200 90 148 C 90 112 115 89 145 89 C 170 89 188 105 198 128 C 208 105 226 89 251 89 C 281 89 306 112 306 148 C 306 200 256 255 198 303 Z",
        "flag": "s 18 M 99 302 V 108 C 99 90 120 89 145 91 C 190 95 225 115 270 108 Q 289 104 289 116 V 225 Q 289 238 270 241 C 225 246 190 222 150 222 C 125 222 110 224 99 227",
        "memoji": "f M 88 130 C 90 85 135 60 185 60 C 252 60 304 95 304 160 C 304 185 298 207 285 225 C 278 290 240 331 190 331 C 140 331 118 290 110 230 C 90 205 84 165 88 130 Z ; cs 7 M 115 175 C 118 160 130 152 145 148 C 156 144 166 136 171 127 ; cs 7 M 146 157 C 188 164 246 164 262 130 C 269 115 268 105 264 98 ; cs 7 M 267 135 C 276 150 279 160 279 175 ; cf M 150 251 C 120 241 99 225 101 199 C 103 182 125 178 137 190 C 145 174 168 170 177 188 C 187 210 170 236 150 251 Z ; cf M 231 251 C 261 241 282 225 280 199 C 278 182 256 178 244 190 C 236 174 213 170 204 188 C 194 210 211 236 231 251 Z ; cs 7 M 179 252 Q 191 264 204 252 ; cs 7 M 163 284 Q 190 302 218 284",
    ]
    /// На сколько единиц сдвинуть, чтобы середина рисунка стояла там же, где у Apple.
    private static let shift: [String: CGFloat] = ["sticker": -5, "dog": -4, "ball": -5, "city": -5, "bulb": -7, "heart": -7, "flag": 5, "memoji": -5]
    private static var made: [String: UIImage] = [:]
    static func image(_ name: String, side: CGFloat = 26) -> UIImage? {
        if let x = made[name] { return x }
        guard let s = paths[name] else { return nil }
        let x = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { r in
            let c = r.cgContext; c.scaleBy(x: side / 390, y: side / 390); c.translateBy(x: shift[name] ?? 0, y: 0); UIColor.black.set()
            for part in s.components(separatedBy: " ; ") { draw(part.split(separator: " ").map(String.init), c) }
        }.withRenderingMode(.alwaysTemplate)
        made[name] = x; return x
    }
    private static func draw(_ w: [String], _ c: CGContext) {
        guard let kind = w.first else { return }
        let stroke = kind.hasSuffix("s"), p = path(Array(w.dropFirst(stroke ? 2 : 1))); c.setBlendMode(kind.hasPrefix("c") ? .clear : .normal)
        if stroke { p.lineWidth = CGFloat(Double(w[1]) ?? 10); p.lineJoinStyle = .round; p.lineCapStyle = .round; p.stroke(with: kind.hasPrefix("c") ? .clear : .normal, alpha: 1) } else { p.fill(with: kind.hasPrefix("c") ? .clear : .normal, alpha: 1) }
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
