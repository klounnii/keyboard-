import Foundation

/// Живые слова из чатов, которых нет в словаре: сленг, мат, ники, названия. Их не «чиним» и не предлагаем.
/// В файле только отсортированные хеши: собран из частот форума, где слово встречается слишком часто, чтобы быть опечаткой.
public final class Slang: @unchecked Sendable {
    private let hashes: [UInt32]
    public init?(path: String) {
        guard let d = FileManager.default.contents(atPath: path), d.count >= 4 else { return nil }
        hashes = d.withUnsafeBytes { b in (0..<d.count / 4).map { UInt32(littleEndian: b.loadUnaligned(fromByteOffset: $0 * 4, as: UInt32.self)) } }
    }
    public func contains(_ w: String) -> Bool {
        let h = w.unicodeScalars.reduce(2166136261 as UInt32) { ($0 ^ ($1 == "ё" ? 0x435 : $1.value)) &* 16777619 }
        var a = 0, b = hashes.count; while a < b { let m = (a + b) / 2; if hashes[m] < h { a = m + 1 } else { b = m } }
        return a < hashes.count && hashes[a] == h
    }
}
