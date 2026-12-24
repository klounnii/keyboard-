// Замер качества: klava-eval <Resources> <файл с фразами> [careful|balance|bold]
import Foundation
import KlavaCore
let a = CommandLine.arguments
var st = Settings(); st.level = .init(rawValue: a.count > 3 ? a[3] : "balance")!
let c = Corrector(ru: Lexicon(path: a[1] + "/ru.klx", lang: .ru)!, en: Lexicon(path: a[1] + "/en.klx", lang: .en)!, settings: st)
struct RNG: RandomNumberGenerator { var s: UInt64 = 42; mutating func next() -> UInt64 { s ^= s << 13; s ^= s >> 7; s ^= s << 17; return s } }
var g = RNG()
let lines = try! String(contentsOfFile: a[2], encoding: .utf8).split(separator: "\n").map(String.init)
func norm(_ s: String) -> String { s.lowercased().replacingOccurrences(of: "ё", with: "е") }
func typo(_ w: String) -> String {
    var x = Array(w); let i = Int.random(in: 1..<x.count, using: &g)
    switch Int.random(in: 0..<10, using: &g) {
    case 0..<5: // сосед
        let l = Corrector.script(w)!, me = Keys.centers[l]![x[i]] ?? Tap(x: 0.5, y: 1.5)
        x[i] = Keys.centers[l]!.filter { $0.key != x[i] && $0.key != "ъ" && $0.key != "ё" }.min { p, q in
            func d(_ t: Tap) -> Float { abs(t.x - me.x) * 11 + abs(t.y - me.y) * 1.6 }; return d(p.value) + Float((p.key.unicodeScalars.first!.value * 7 + UInt32(i)) % 5) * 0.12 < d(q.value) + Float((q.key.unicodeScalars.first!.value * 7 + UInt32(i)) % 5) * 0.12 }!.key
    case 5..<7: x.remove(at: i)
    case 7: x.insert(x[i], at: i)
    default: if x[i] != x[i - 1] { x.swapAt(i, i - 1) } else { x.remove(at: i) }
    }
    return String(x)
}
var words = 0, changed: [String: Int] = [:], bad: [String] = [], typos = 0, fixed = 0, wrong = 0, missed = 0, splits = 0, splitOK = 0, wrongs: [String] = [], commaOK = 0, commaTotal = 0, commaExtra = 0
var worst = 0.0, spent = 0.0, calls = 0
func timed(_ s: String) -> Edit? { let t = DispatchTime.now().uptimeNanoseconds; let r = c.commit(s); let d = Double(DispatchTime.now().uptimeNanoseconds - t) / 1e6; worst = max(worst, d); spent += d; calls += 1; return r }
for l in lines {
    let toks = l.split(separator: " ").map(String.init); var before = ""
    for (k, t) in toks.enumerated() {
        let core = t.trimmingCharacters(in: CharacterSet(charactersIn: ",.!?;:"))
        guard !core.isEmpty, core.allSatisfy({ $0.isLetter || $0 == "-" }) else { before += t + " "; continue }
        words += 1
        if let e = timed(before + core) {
            let r = String((before + core).dropLast(e.delete)) + e.insert
            if e.fixes == [.commas] { commaExtra += 1; if bad.count < 400 { bad.append("запятая: " + r.suffix(40)) } }
            else if norm(r) != norm(before + core) { for f in e.fixes { changed[f.rawValue, default: 0] += 1 }; bad.append("\(core)→\(e.shown) [\(e.fixes.map(\.rawValue).joined(separator: ","))]") }
            else { for f in e.fixes { changed["регистр/ё:" + f.rawValue, default: 0] += 1 } }
        }
        if before.hasSuffix(", ") { let h = String(before.dropLast(2)) + " "; if let e = c.commit(h + core), e.fixes.contains(.commas) { commaOK += 1 }; commaTotal += 1 }
        if core.count >= 4, core == core.lowercased(), c.isKnown(core, Corrector.script(core) ?? .ru), !core.contains("-"), k % 2 == 0 {
            let x = typo(core); if x != core, !c.isKnown(x, .ru) {
                typos += 1
                if let e = timed(before + x), e.fixes.contains(where: { [.typo, .split, .layout, .join].contains($0) }) { if norm(e.shown) == norm(core) { fixed += 1 } else { wrong += 1; wrongs.append("\(core):\(x)→\(e.shown)") } } else { missed += 1; wrongs.append("\(core):\(x)→∅") }
            }
            if k + 1 < toks.count { let n = toks[k + 1].trimmingCharacters(in: CharacterSet(charactersIn: ",.!?;:")); if t == core, n.count > 1, n == n.lowercased(), n.allSatisfy(\.isLetter), !c.isKnown(core + n, .ru) { splits += 1; if let e = c.commit(before + core + n), norm(e.shown) == norm(core + " " + n) { splitOK += 1 } } }
        }
        before += t + " "
    }
}
func pct(_ x: Int, _ y: Int) -> String { String(format: "%.1f%%", 100 * Double(x) / Double(max(1, y))) }
print("уровень \(st.level.rawValue): слов \(words); испорчено верных слов: \(changed.filter { !$0.key.hasPrefix("рег") }) = \(pct(bad.filter { !$0.hasPrefix("зап") }.count, words)); регистр/ё: \(changed.filter { $0.key.hasPrefix("рег") })")
print("опечатки \(typos): исправлено верно \(pct(fixed, typos)), неверно \(pct(wrong, typos)), пропущено \(pct(missed, typos)); слипшиеся: \(pct(splitOK, splits)) из \(splits)")
print("запятые: поставлено \(pct(commaOK, commaTotal)) из \(commaTotal), лишних \(commaExtra); мс на слово: средн \(spent / Double(calls)), макс \(worst)")
if a.count > 4 { print(bad.shuffled(using: &g).prefix(45).joined(separator: " | ")); print("---"); print(wrongs.shuffled(using: &g).prefix(40).joined(separator: " | ")) }
