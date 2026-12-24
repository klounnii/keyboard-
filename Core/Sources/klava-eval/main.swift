// Замер качества: klava-eval <Resources> <файл с фразами> [careful|balance|bold] [touch|clean] [подробно]
// touch: пальцы промахиваются (нормальный разброс вокруг клавиши) и иногда пропускают, удваивают или переставляют буквы. clean: без ошибок, видно порчу верного текста.
// Запятые и заглавные из фраз убираются: клавиатура должна вернуть их сама.
import Foundation
import KlavaCore
let a = CommandLine.arguments, touch = a.count > 4 ? a[4] == "touch" : true
var st = Settings(); st.level = .init(rawValue: a.count > 3 ? a[3] : "balance")!; st.names = false
let c = Corrector(ru: Lexicon(path: a[1] + "/ru.klx", lang: .ru)!, en: Lexicon(path: a[1] + "/en.klx", lang: .en)!, commas: Commas(path: a[1] + "/commas.bin"), settings: st)
struct RNG: RandomNumberGenerator { var s: UInt64 = 42; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s } }
var g = RNG()
func gauss() -> Float { let u = Double.random(in: 1e-9..<1, using: &g), v = Double.random(in: 0..<1, using: &g); return Float((-2 * log(u)).squareRoot() * cos(2 * .pi * v)) }
func norm(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "ё", with: "е") }
func press(_ ch: Character) -> (Character, Tap) {
    guard let m = Keys.centers[.ru]![ch] else { return (ch, Tap(x: 9, y: 0)) }
    if ch == "ъ" { return (ch, m) }
    let t = Tap(x: min(0.999, max(0, m.x + gauss() * 0.25 / 11)), y: min(2.99, max(0, m.y + gauss() * 0.2))); return (Keys.nearest(t, .ru), t)
}
func finger(_ w: String) -> (String, [Tap]) {
    var x = Array(w.replacingOccurrences(of: "ё", with: "е"))
    if x.count > 3, Int.random(in: 0..<100, using: &g) < 5 { let i = Int.random(in: 1..<x.count, using: &g)
        switch Int.random(in: 0..<4, using: &g) { case 0, 1: x.remove(at: i); case 2: x.insert(x[i], at: i); default: x.swapAt(i, i - 1) } }
    let p = x.map(press); return (String(p.map(\.0)), p.map(\.1))
}
func words(_ s: String) -> [(w: String, comma: Bool)] { s.split(separator: " ").map { t in (norm(t.trimmingCharacters(in: CharacterSet(charactersIn: ",.!?"))), t.hasSuffix(",")) }.filter { !$0.w.isEmpty } }
func lcs(_ a: [String], _ b: [String]) -> [(Int, Int)] {
    var d = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
    for i in stride(from: a.count - 1, through: 0, by: -1) { for j in stride(from: b.count - 1, through: 0, by: -1) { d[i][j] = a[i] == b[j] ? d[i + 1][j + 1] + 1 : max(d[i + 1][j], d[i][j + 1]) } }
    var i = 0, j = 0, r: [(Int, Int)] = []; while i < a.count, j < b.count { if a[i] == b[j] { r.append((i, j)); i += 1; j += 1 } else if d[i + 1][j] >= d[i][j + 1] { i += 1 } else { j += 1 } }; return r
}
var total = 0, typos = 0, left = 0, spoiled = 0, mended = 0, cWant = 0, cGot = 0, cRight = 0, worst = 0.0, spent = 0.0, calls = 0, notes: [String] = [], splitN = 0, splitOK = 0
for line in try! String(contentsOfFile: a[2], encoding: .utf8).split(separator: "\n") {
    let truth = words(String(line)); var t = "", typed: [String] = [], k = 0
    for tok in line.split(separator: " ") {
        let core = norm(tok.trimmingCharacters(in: CharacterSet(charactersIn: ",.!?"))); if core.isEmpty { continue }
        let end = tok.last.flatMap { ".!?".contains($0) ? String($0) : nil } ?? ""
        let (w, taps) = touch ? finger(core) : (core, []); typed.append(w); t += w
        let s = DispatchTime.now().uptimeNanoseconds; let e = c.commit(t, taps: touch ? taps : nil); let d = Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6; worst = max(worst, d); spent += d; calls += 1
        if let e { t = String(t.dropLast(e.delete)) + e.insert }
        t += end + " "; k += 1
    }
    let got = words(t), al = lcs(truth.map(\.w), got.map(\.w)), ok = Set(al.map(\.0)); total += truth.count
    if typed.count == truth.count { for i in truth.indices { let wasOK = typed[i] == truth[i].w; if !wasOK { typos += 1; if ok.contains(i) { mended += 1 } else { left += 1; notes.append("\(truth[i].w):\(typed[i])") } } else if !ok.contains(i) { spoiled += 1; notes.append("ПОРЧА \(truth[i].w)") } } }
    cWant += truth.dropLast().filter(\.comma).count; cGot += got.dropLast().filter(\.comma).count; for (i, j) in al where truth[i].comma && got[j].comma { cRight += 1 }
    if !touch { let q = truth.map(\.w); for i in stride(from: 1, to: q.count, by: 3) where !truth[i - 1].comma && !c.isKnown(q[i - 1] + q[i], .ru) { splitN += 1; let h = q[..<(i - 1)].joined(separator: " ") + (i > 1 ? " " : ""); if let e = c.commit(h + q[i - 1] + q[i]) { let r = String((h + q[i - 1] + q[i]).dropLast(e.delete)) + e.insert; if norm(r).replacingOccurrences(of: ",", with: "").hasSuffix(q[i - 1] + " " + q[i]) { splitOK += 1 } } } }
}
func pct(_ x: Int, _ y: Int) -> String { String(format: "%.1f%%", 100 * Double(x) / Double(max(1, y))) }
print("\(st.level.rawValue) \(touch ? "пальцами" : "без ошибок"): слов \(total), с ошибкой набрано \(typos) (\(pct(typos, total))), исправлено \(pct(mended, typos)); испорчено верных \(pct(spoiled, total - typos)); итог с ошибкой \(pct(left + spoiled, total)); запятые: найдено \(pct(cRight, cWant)), верных \(pct(cRight, cGot))\(splitN > 0 ? "; слипшиеся \(pct(splitOK, splitN)) из \(splitN)" : ""); мс \(String(format: "%.2f макс %.1f", spent / Double(calls), worst))")
if a.count > 5 { print(notes.shuffled(using: &g).prefix(70).joined(separator: " | ")) }
