// Замер качества: klava-eval <Resources> <файл с фразами> [careful|balance|bold] [touch|shift|clean|next|hyphen|learn] [подробно]
// shift: то же, что touch, но палец ещё и постоянно смещён вправо-вниз; видно, как клавиатура к этому привыкает.
// touch: пальцы промахиваются (нормальный разброс вокруг клавиши) и иногда пропускают, удваивают или переставляют буквы. clean: без ошибок, видно порчу верного текста.
// Запятые и заглавные из фраз убираются: клавиатура должна вернуть их сама.
import Foundation
import KlavaCore
let a = CommandLine.arguments, touch = a.count > 4 ? a[4] != "clean" : true, shift: (Float, Float) = a.count > 4 && a[4] == "shift" ? (0.18, 0.14) : (0, 0)
var st = Settings(); st.level = .init(rawValue: a.count > 3 ? a[3] : "balance")!; st.names = false
let c = Corrector(ru: Lexicon(path: a[1] + "/ru.klx", lang: .ru, grams: a[1] + "/ru.grams")!, en: Lexicon(path: a[1] + "/en.klx", lang: .en)!, commas: Commas(path: a[1] + "/commas.bin"), tsya: Commas(path: a[1] + "/tsya.bin"), slang: Slang(path: a[1] + "/slang.bin"), settings: st)
let lang: Lang = ProcessInfo.processInfo.environment["KLAVA_LANG"] == "en" ? .en : .ru   // язык, на котором печатают пальцы
struct RNG: RandomNumberGenerator { var s: UInt64 = 42; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s } }
var g = RNG()
func gauss() -> Float { let u = Double.random(in: 1e-9..<1, using: &g), v = Double.random(in: 0..<1, using: &g); return Float((-2 * log(u)).squareRoot() * cos(2 * .pi * v)) }
func norm(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "ё", with: "е") }
let smartAim = ProcessInfo.processInfo.environment["KLAVA_AIM"] != "0", sx = Float(ProcessInfo.processInfo.environment["SX"] ?? "0.25")!, sy = Float(ProcessInfo.processInfo.environment["SY"] ?? "0.2")!   // KLAVA_AIM=0: буквы строго по границам клавиш
func press(_ ch: Character, _ before: String) -> (Character, Tap) {
    guard let m = Keys.centers[lang]![ch] else { return (ch, Tap(x: 9, y: 0)) }
    if ch == "ъ" { return (ch, m) }
    let t = Tap(x: min(0.999, max(0, m.x + (gauss() * sx + shift.0) / (lang == .ru ? 11 : 10))), y: min(2.99, max(0, m.y + gauss() * sy + shift.1))); return (smartAim ? c.pick(t, lang, next: c.nextLetters(before, lang: lang)) ?? Keys.nearest(t, lang) : Keys.nearest(t, lang), t)
}
func finger(_ w: String, _ before: String) -> (String, [Tap]) {
    var x = Array(w.replacingOccurrences(of: "ё", with: "е"))
    if x.count > 3, Int.random(in: 0..<100, using: &g) < 5 { let i = Int.random(in: 1..<x.count, using: &g)
        switch Int.random(in: 0..<4, using: &g) { case 0, 1: x.remove(at: i); case 2: x.insert(x[i], at: i); default: x.swapAt(i, i - 1) } }
    var s = "", taps: [Tap] = []; for ch in x { let (k, t) = press(ch, before + s); s.append(k); taps.append(t) }; return (s, taps)
}
func words(_ s: String) -> [(w: String, comma: Bool)] { s.split(separator: " ").map { t in (norm(t.trimmingCharacters(in: CharacterSet(charactersIn: ",.!?"))), t.hasSuffix(",")) }.filter { !$0.w.isEmpty } }
func lcs(_ a: [String], _ b: [String]) -> [(Int, Int)] {
    var d = [[Int]](repeating: [Int](repeating: 0, count: b.count + 1), count: a.count + 1)
    for i in stride(from: a.count - 1, through: 0, by: -1) { for j in stride(from: b.count - 1, through: 0, by: -1) { d[i][j] = a[i] == b[j] ? d[i + 1][j + 1] + 1 : max(d[i + 1][j], d[i][j + 1]) } }
    var i = 0, j = 0, r: [(Int, Int)] = []; while i < a.count, j < b.count { if a[i] == b[j] { r.append((i, j)); i += 1; j += 1 } else if d[i + 1][j] >= d[i][j + 1] { i += 1 } else { j += 1 } }; return r
}
if a.count > 4, a[4] == "hyphen" {   // строка с пробелом вместо дефиса, табуляция, слово с дефисом; без табуляции дефис не нужен
    var need = 0, ok = 0, clean = 0, bad = 0, notes: [String] = []
    for line in try! String(contentsOfFile: a[2], encoding: .utf8).split(separator: "\n") {
        let q = line.split(separator: "\t").map(String.init); var t = ""
        for w in q[0].split(separator: " ") { let tail = w.reversed().prefix { !$0.isLetter }.reversed(); t += w.dropLast(tail.count); if let l = t.last, l.isLetter, let e = c.commit(t) { t = String(t.dropLast(e.delete)) + e.insert }; t += String(tail) + " " }
        if q.count > 1 { need += 1; if norm(t).replacingOccurrences(of: ",", with: "").contains(norm(q[1]).replacingOccurrences(of: ",", with: "")) { ok += 1 } else { notes.append("НЕТ " + t + "  ← " + q[1]) } }
        else { clean += 1; if t.filter({ $0 == "-" }).count > q[0].filter({ $0 == "-" }).count { bad += 1; notes.append("ЗРЯ " + t) } }
    }
    print("дефис поставлен в \(ok) из \(need), лишний в \(bad) из \(clean)"); if a.count > 5 { print(notes.shuffled().prefix(40).joined(separator: "\n")) }; exit(0)
}
if a.count > 4, a[4] == "fix" {   // слово на строке: знает ли его клавиатура и на что меняет
    for w in try! String(contentsOfFile: a[2], encoding: .utf8).split(separator: "\n").map(String.init) { let e = c.commit(w, keepLower: true); print(w, c.isKnown(w, .ru) ? 1 : 0, e.map { String(w.dropLast($0.delete)) + $0.insert } ?? "=", separator: "\t") }
    exit(0)
}
if a.count > 4, a[4] == "next" {   // подсказки: угадано ли слово до первой буквы и после двух букв (три варианта на полоске), верен ли серый хвост
    var n = 0, zero = 0, two = 0, m = 0, g1 = 0, g2 = 0, shy = 0
    for line in try! String(contentsOfFile: a[2], encoding: .utf8).split(separator: "\n") { var h = ""
        for tok in line.split(separator: " ") { let w = norm(tok.trimmingCharacters(in: CharacterSet(charactersIn: ",.!?"))); if w.isEmpty { continue }
            func hit(_ s: Suggestions) -> Bool { s.items.contains { norm($0.text) == w } }
            n += 1; if hit(c.suggest(h, lang: .ru)) { zero += 1 }
            if w.count > 2 { let s = c.suggest(h + w.prefix(2), lang: .ru); m += 1; if hit(s) { two += 1 }; if let x = s.ghost { g1 += 1; if norm(w.prefix(2) + x) == w { g2 += 1 } } else { shy += 1 } }
            h += tok + " " } }
    print(String(format: "подсказки: до первой буквы %.1f%%, после двух букв %.1f%%; серый хвост показан в %.1f%%, верен %.1f%%", 100 * Double(zero) / Double(n), 100 * Double(two) / Double(m), 100 * Double(g1) / Double(m), 100 * Double(g2) / Double(max(1, g1)))); exit(0)
}
if a.count > 4, a[4] == "learn" {   // человек четыре раза пишет одно и то же и сам поправляет ошибки: чему клавиатура научилась
    var n = [0, 0, 0, 0], bad = n, rare = n, rareBad = n, typo = n, left = n, spoiled = n, notes: [String] = []
    let lines = try! String(contentsOfFile: a[2], encoding: .utf8).split(separator: "\n").map { words(String($0)).map(\.w) }
    for pass in 0..<4 { for (row, line) in lines.enumerated() { var t = ""
        for (col, core) in line.enumerated() { let head = t; let unknown = c.ru.find(core) == nil; n[pass] += 1; if unknown { rare[pass] += 1 }
            for turn in 0..<3 {   // промахи не зависят от того, что было раньше: две версии сравниваем на одних и тех же
                var z = UInt64(pass) &* 1_000_003 &+ UInt64(row) &* 10_007 &+ UInt64(col) &* 31 &+ UInt64(turn) &+ 0x9E3779B97F4A7C15; z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9; z = (z ^ (z >> 27)) &* 0x94D049BB133111EB; g.s = (z ^ (z >> 31)) | 1
                let (w, taps) = turn < 2 ? finger(core, head) : (core, core.map { Keys.centers[.ru]![$0] ?? Tap(x: 9, y: 0) }); t = head + w
                let before = t, e = c.commit(t, taps: taps); if let e { t = String(t.dropLast(e.delete)) + e.insert }
                if e == nil || !e!.fixes.contains(where: Corrector.rewrites.contains) { let x = norm(t).split { !($0.isLetter || $0 == "-") }.suffix(2).map(String.init); if let l = x.last, l.count > 1 { c.memory.learn(word: l, after: x.count > 1 ? x[0] : nil) } }
                let ok = (" " + norm(t).replacingOccurrences(of: ",", with: "")).hasSuffix(" " + core)
                if turn == 0 { if w != core { typo[pass] += 1 }; if !ok { bad[pass] += 1; if unknown { rareBad[pass] += 1 }; if w != core { left[pass] += 1 } else { spoiled[pass] += 1 }; if pass == 3 { notes.append("\(core):\(w)→\(norm(t).split(separator: " ").last ?? "")") } } }
                if ok || turn == 2 { break }
                c.erasing(t + " ")
                if let e, e.fixes.contains(where: Corrector.rewrites.contains) { t = before; c.memory.reject(e.keys); c.memory.accept(e.original) }
                while t.count > head.count { c.erasing(t); t.removeLast() }; t = head
            }
            t += " " } } }
    for p in 0..<4 { print(String(format: "%d-й раз: ошибок с первой попытки %.2f%%, в словах не из словаря %.1f%% (%d); опечаток исправлено %.1f%%, верных испорчено %.2f%%", p + 1, 100 * Double(bad[p]) / Double(n[p]), 100 * Double(rareBad[p]) / Double(max(1, rare[p])), rare[p], 100 - 100 * Double(left[p]) / Double(max(1, typo[p])), 100 * Double(spoiled[p]) / Double(n[p] - typo[p]))) }
    if a.count > 5 { print(notes.prefix(120).joined(separator: " | ")) }; exit(0)
}
var pauses: [String: [String: Int]] = [:]   // слово → запятая перед ним: нужна, поставлена
var total = 0, typos = 0, left = 0, spoiled = 0, mended = 0, cWant = 0, cGot = 0, cRight = 0, worst = 0.0, spent = 0.0, calls = 0, notes: [String] = [], splitN = 0, splitOK = 0
for line in try! String(contentsOfFile: a[2], encoding: .utf8).split(separator: "\n") {
    let truth = words(String(line)); var t = "", typed: [String] = [], k = 0
    for tok in line.split(separator: " ") {
        let core = norm(tok.trimmingCharacters(in: CharacterSet(charactersIn: ",.!?"))); if core.isEmpty { continue }
        let end = tok.last.flatMap { ".!?".contains($0) ? String($0) : nil } ?? ""
        let (w, taps) = touch ? finger(core, t) : (core, []); typed.append(w); t += w
        let s = DispatchTime.now().uptimeNanoseconds; let e = c.commit(t, taps: touch ? taps : nil); let d = Double(DispatchTime.now().uptimeNanoseconds - s) / 1e6; worst = max(worst, d); spent += d; calls += 1
        if let e { t = String(t.dropLast(e.delete)) + e.insert }
        t += end + " "; k += 1
    }
    let got = words(t), al = lcs(truth.map(\.w), got.map(\.w)), ok = Set(al.map(\.0)); total += truth.count
    if typed.count == truth.count { for i in truth.indices { let wasOK = typed[i] == truth[i].w; if !wasOK { typos += 1; if ok.contains(i) { mended += 1 } else { left += 1; notes.append("\(truth[i].w):\(typed[i])") } } else if !ok.contains(i) { spoiled += 1; notes.append("ПОРЧА \(truth[i].w)") } } }
    cWant += truth.dropLast().filter(\.comma).count; cGot += got.dropLast().filter(\.comma).count; for (i, j) in al where truth[i].comma && got[j].comma { cRight += 1 }
    if a.count > 5 { for (i, j) in al where i + 1 < truth.count && j + 1 < got.count && (truth[i].comma || got[j].comma) { let k = "\(truth[i].comma ? 1 : 0)\(got[j].comma ? 1 : 0)"; pauses[truth[i + 1].w, default: [:]][k, default: 0] += 1 } }
    if !touch { let q = truth.map(\.w); for i in stride(from: 1, to: q.count, by: 3) where !truth[i - 1].comma && !c.isKnown(q[i - 1] + q[i], .ru) { splitN += 1; let h = q[..<(i - 1)].joined(separator: " ") + (i > 1 ? " " : ""); let was = splitOK; if let e = c.commit(h + q[i - 1] + q[i]) { let r = String((h + q[i - 1] + q[i]).dropLast(e.delete)) + e.insert; if norm(r).replacingOccurrences(of: ",", with: "").hasSuffix(q[i - 1] + " " + q[i]) { splitOK += 1 } }; if was == splitOK { notes.append("СЛИП " + q[i - 1] + "|" + q[i]) } } }
}
func pct(_ x: Int, _ y: Int) -> String { String(format: "%.1f%%", 100 * Double(x) / Double(max(1, y))) }
print("\(st.level.rawValue) \(touch ? "пальцами" : "без ошибок"): слов \(total), с ошибкой набрано \(typos) (\(pct(typos, total))), исправлено \(pct(mended, typos)); испорчено верных \(pct(spoiled, total - typos)); итог с ошибкой \(pct(left + spoiled, total)); запятые: найдено \(pct(cRight, cWant)), верных \(pct(cRight, cGot))\(splitN > 0 ? "; слипшиеся \(pct(splitOK, splitN)) из \(splitN)" : ""); мс \(String(format: "%.2f макс %.1f", spent / Double(calls), worst))")
if a.count > 5 { print(notes.shuffled(using: &g).prefix(150).joined(separator: " | ")) }
if a.count > 5 { print("запятые, лишние и пропущенные:", pauses.sorted { ($0.value["01"] ?? 0) + ($0.value["10"] ?? 0) > ($1.value["01"] ?? 0) + ($1.value["10"] ?? 0) }.prefix(45).map { "\($0.key) +\($0.value["01"] ?? 0) −\($0.value["10"] ?? 0) =\($0.value["11"] ?? 0)" }.joined(separator: "; ")) }
