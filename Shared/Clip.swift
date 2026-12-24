import UIKit

/// Скопированное, которое можно сразу вставить, как в родной клавиатуре. Сам текст iOS без спроса не отдаёт, поэтому сначала
/// узнаём только, что он есть, а читаем по касанию. Если человек разрешил вставку насовсем, показываем и сам текст.
final class Clip {
    struct Source { var count: () -> Int, has: () -> Bool, read: () -> String?
        static let system = Source(count: { UIPasteboard.general.changeCount }, has: { let b = UIPasteboard.general; return b.hasStrings || b.hasURLs }, read: { let b = UIPasteboard.general; return b.string ?? b.url?.absoluteString })
    }
    struct Offer: Equatable { let count: Int, text: String? }
    static let life = 180.0, asked = 0.35   // сколько секунд предлагать; чтение дольше этого значит, что iOS спрашивала разрешение
    var source = Source.system, now: () -> Double = { Date().timeIntervalSince1970 }, onChange: (() -> Void)?
    private(set) var offer: Offer? { didSet { if offer != oldValue { onChange?() } } }
    private let queue = DispatchQueue(label: "klava.clip", qos: .userInitiated), saved = UserDefaults.standard
    private var busy = false
    private var seen: Int? { get { saved.object(forKey: "clipSeen") as? Int } set { saved.set(newValue, forKey: "clipSeen") } }
    private var done: Int? { get { saved.object(forKey: "clipDone") as? Int } set { saved.set(newValue, forKey: "clipDone") } }
    private var since: Double { get { saved.double(forKey: "clipSince") } set { saved.set(newValue, forKey: "clipSince") } }
    /// Вставка разрешена насовсем: читается сразу, без вопроса.
    private(set) var free: Bool { get { saved.bool(forKey: "clipFree") } set { saved.set(newValue, forKey: "clipFree") } }

    /// Буфер спрашиваем в стороне, чтобы не держать набор.
    func check() {
        guard !busy else { return }; busy = true; let s = source, free = self.free, known = seen, over = done, held = offer?.count
        queue.async { [weak self] in
            let n = s.count(), fresh = n != over && n != held, has = fresh && s.has(); var text: String?, slow = false
            if has, free, n != known || held == nil { let t = CACurrentMediaTime(); text = s.read(); slow = CACurrentMediaTime() - t > Clip.asked }
            DispatchQueue.main.async { self?.saw(n, fresh: fresh, has: has, text: text, slow: slow) }
        }
    }
    private func saw(_ n: Int, fresh: Bool, has: Bool, text: String?, slow: Bool) {
        busy = false; if slow { free = false }
        if n != seen { seen = n; since = now() }
        if now() - since > Clip.life || now() < since { done = n }
        if n == done { offer = nil } else if fresh { if has { offer = Offer(count: n, text: text.flatMap(Clip.usable)) } else { done = n; offer = nil } }
    }
    private static func usable(_ s: String) -> String? { s.contains { !$0.isWhitespace } ? s : nil }
    /// Прочитать и отдать. nil — iOS не разрешила.
    func take(_ f: @escaping (String?) -> Void) {
        guard let o = offer else { return }; done = o.count; offer = nil
        if let t = o.text { return f(t) }
        let s = source; busy = true
        queue.async { [weak self] in
            let t = CACurrentMediaTime(), x = s.read(), d = CACurrentMediaTime() - t
            DispatchQueue.main.async { self?.busy = false; self?.free = x != nil && d < Clip.asked; f(x.flatMap(Clip.usable)) }
        }
    }
    static func reset() { for k in ["clipSeen", "clipDone", "clipSince", "clipFree"] { UserDefaults.standard.removeObject(forKey: k) } }
}
