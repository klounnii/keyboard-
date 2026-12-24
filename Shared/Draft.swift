import Foundation

/// Черновик переводчика: пока он открыт, клавиши печатают сюда, а в поле приложения сам встаёт перевод.
final class Draft: TextTarget {
    var before = "", after = ""
    var selected: String? { nil }
    var text: String { before + after }
    func insert(_ s: String) { before += s }
    func deleteBackward() { if !before.isEmpty { before.removeLast() } }
    func move(_ n: Int) {
        if n > 0 { let k = min(n, after.count); before += after.prefix(k); after = String(after.dropFirst(k)) }
        else { let k = min(-n, before.count); after = before.suffix(k) + after; before = String(before.dropLast(k)) }
    }
}
