import UIKit

/// Скопированное, которое вставляет значок над клавишами. Сам текст iOS без спроса не отдаёт, поэтому заранее
/// узнаём только, есть ли он, а читаем по касанию.
final class Clip {
    struct Source { var count: () -> Int, has: () -> Bool, read: () -> String?
        static let system = Source(count: { UIPasteboard.general.changeCount }, has: { let b = UIPasteboard.general; return b.hasStrings || b.hasURLs }, read: { let b = UIPasteboard.general; return b.hasStrings ? b.string : b.url?.absoluteString })
    }
    /// Пусто; есть текст; текст скопировали только что и ещё не вставляли.
    enum State { case empty, old, fresh }
    enum Got: Equatable { case text(String), none, denied }
    static let life = 180.0, quick = 0.35   // сколько секунд скопированное считается свежим; отказ быстрее этого iOS даёт не спрашивая
    var source = Source.system, now: () -> Double = { Date().timeIntervalSince1970 }, onChange: (() -> Void)?
    private(set) var state = State.empty { didSet { if state != oldValue { onChange?() } } }
    private let queue = DispatchQueue(label: "klava.clip", qos: .userInitiated), saved = UserDefaults.standard
    private var busy = false, reading = false
    private var seen: Int? { get { saved.object(forKey: "clipSeen") as? Int } set { saved.set(newValue, forKey: "clipSeen") } }
    private var done: Int? { get { saved.object(forKey: "clipDone") as? Int } set { saved.set(newValue, forKey: "clipDone") } }
    private var since: Double { get { saved.double(forKey: "clipSince") } set { saved.set(newValue, forKey: "clipSince") } }

    /// Буфер спрашиваем в стороне, чтобы не держать набор.
    func check() {
        guard !busy, !reading else { return }; busy = true; let s = source
        queue.async { [weak self] in let n = s.count(), has = s.has(); DispatchQueue.main.async { self?.saw(n, has) } }
    }
    private func saw(_ n: Int, _ has: Bool) {
        busy = false; if n != seen { seen = n; since = now() }; let age = now() - since
        state = !has ? .empty : n == done || age > Clip.life || age < 0 ? .old : .fresh
    }
    /// Прочитать и отдать. Пока она спрашивает, чтение ждёт ответа, поэтому не на главном потоке.
    /// Если отказ пришёл сразу и без вопроса, пробуем ещё раз с главного.
    func take(_ f: @escaping (Got) -> Void) {
        guard !reading else { return }; reading = true; let s = source
        queue.async { [weak self] in
            guard s.has() else { return DispatchQueue.main.async { self?.reading = false; self?.state = .empty; f(.none) } }
            let n = s.count(), t = CACurrentMediaTime(), x = s.read(), spent = CACurrentMediaTime() - t; Clip.log("в стороне", x, spent)
            DispatchQueue.main.async {
                guard let self else { return }; var x = x
                if x == nil, spent < Clip.quick { let t = CACurrentMediaTime(); x = s.read(); Clip.log("на главном", x, CACurrentMediaTime() - t) }
                self.reading = false; if x != nil { self.seen = n; self.done = n; self.state = .old }; f(x.map { .text($0) } ?? .denied)
            }
        }
    }
    /// Вставили кнопкой самой iOS.
    func took() { done = seen; if state == .fresh { state = .old } }
    private static func log(_ how: String, _ x: String?, _ t: Double) {
        #if DEBUG && canImport(os)
        let b = UIPasteboard.general; Store.probe("буфер \(how): \(x == nil ? "nil" : "есть"), \(t) с, счётчик \(b.changeCount), строка \(b.hasStrings), виды \(b.types)")
        #endif
    }
    static func reset() { for k in ["clipSeen", "clipDone", "clipSince"] { UserDefaults.standard.removeObject(forKey: k) } }
}
