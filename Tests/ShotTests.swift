import XCTest
import SwiftUI
import KlavaCore
@testable import Klava

final class ShotTests: XCTestCase {
    var brain: Brain!, field: FakeField!
    override func setUp() {
        brain = Brain(frame: CGRect(x: 0, y: 0, width: 393, height: Brain.height(width: 393, compact: false))); field = FakeField(); brain.target = field
        var s = Settings(); s.keySound = false; brain.settings = s; brain.memory = Memory(); brain.keys.lang = .ru; brain.contextChanged(external: true)
    }
    // Снимки экранов: CI складывает их в папку, чтобы вид можно было проверить глазами.
    private func save(_ v: UIView, _ name: String) {
        let img = UIGraphicsImageRenderer(bounds: v.bounds, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 2; return f }()).image { _ in v.drawHierarchy(in: v.bounds, afterScreenUpdates: true) }
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHOTS"] ?? NSTemporaryDirectory()); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? img.pngData()?.write(to: dir.appendingPathComponent(name + ".png"))
    }
    private func window() throws -> UIWindow { try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first) }
    func testKeyboardShots() throws {
        let w = try window(), host = UIView(frame: CGRect(x: 0, y: 200, width: w.bounds.width, height: Brain.height(width: w.bounds.width, compact: false))); w.addSubview(host); defer { host.removeFromSuperview() }
        brain.frame = host.bounds; host.addSubview(brain)
        for dark in [false, true] {
            host.backgroundColor = dark ? UIColor(white: 0.17, alpha: 1) : UIColor(red: 0.82, green: 0.835, blue: 0.86, alpha: 1); brain.systemDark = dark; let n = dark ? "dark" : "light"
            func snap(_ s: String) { brain.flush(); host.layoutIfNeeded(); brain.keys.layoutIfNeeded(); save(host, "kb-\(n)-\(s)") }
            field.before = "Добрый в"; brain.contextChanged(external: true); snap("ghost")
            field.before = "Ну прмвет"; brain.contextChanged(external: true); snap("fix")
            brain.keys.previewPopup("п"); snap("popup"); brain.keys.previewPopup("й"); snap("popup-top"); brain.keys.popup.isHidden = true; brain.keys.page = .numbers; snap("numbers"); brain.keys.page = .letters
            brain.keys.lang = .en; field.before = ""; brain.contextChanged(external: true); snap("en"); brain.keys.lang = .ru
        }
        brain.strip.setTranslating(true, code: "en"); brain.strip.setDraft("привет, как дела", "", done: true); host.layoutIfNeeded(); save(host, "kb-translate"); brain.strip.setDraft("привет, как дела, я думаю, что успею к семи, но не жди меня, если я опоздаю", "", done: true); host.layoutIfNeeded(); save(host, "kb-translate-long"); brain.strip.setTranslating(false, code: "en")
        brain.longPress(.page(.numbers)); host.layoutIfNeeded(); brain.layoutIfNeeded(); save(host, "kb-quick"); brain.closePanel()
        // скопированное: во всю полоску, с текстом и на месте первой подсказки
        Clip.reset(); defer { Clip.reset() }; UserDefaults.standard.set(true, forKey: "clipFree"); brain.strip.setTranslating(false, code: "en")
        func offered() { let end = Date().addingTimeInterval(3); while brain.clip.offer == nil, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }; RunLoop.main.run(until: Date().addingTimeInterval(0.2)); host.layoutIfNeeded() }
        field.before = ""; brain.clip.source = .init(count: { 1 }, has: { true }, read: { "Встречаемся в 19:00 у метро, не опаздывай пожалуйста" }); brain.watchClipboard(true); offered(); save(host, "kb-clip-text"); brain.watchClipboard(false)
        Clip.reset(); brain.clip.source = .init(count: { 2 }, has: { true }, read: { nil }); brain.clip.check(); RunLoop.main.run(until: Date().addingTimeInterval(0.3)); offered(); save(host, "kb-clip-ask"); brain.key("д", tap: nil); brain.press(.space, repeated: false); RunLoop.main.run(until: Date().addingTimeInterval(1.2)); brain.contextChanged(external: true); offered(); save(host, "kb-clip-slot")
        brain.clip.source = .init(count: { 2 }, has: { false }, read: { nil }); Clip.reset(); UserDefaults.standard.set(2, forKey: "clipDone"); brain.clip.check(); RunLoop.main.run(until: Date().addingTimeInterval(0.3)); field.before = ""; brain.contextChanged(external: true)
        for dark in [true, false] { brain.systemDark = dark; host.backgroundColor = dark ? UIColor(white: 0.12, alpha: 1) : UIColor(red: 0.82, green: 0.835, blue: 0.86, alpha: 1)
            let h = host.frame.size.height; brain.press(.emoji, repeated: false); host.frame.size.height = h + brain.extra; brain.frame = host.bounds; host.layoutIfNeeded(); brain.layoutIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.3)); save(host, "kb-emoji-\(dark ? "dark" : "light")")
            brain.closePanel(); host.frame.size.height = h; brain.frame = host.bounds; host.layoutIfNeeded() }
        brain.systemDark = true; host.backgroundColor = UIColor(white: 0.12, alpha: 1); brain.press(.emoji, repeated: false); let e = try XCTUnwrap(brain.panel as? EmojiPanel); e.onSearch?(); for c in "серд" { brain.key(String(c), tap: nil) }
        host.frame.size.height += brain.extra; brain.frame = host.bounds; host.layoutIfNeeded(); brain.layoutIfNeeded(); brain.keys.layoutIfNeeded(); save(host, "kb-emoji-search")
    }
    func testAppShots() throws {
        let w = try window(), old = w.rootViewController; defer { w.rootViewController = old }
        for i in 0..<5 {
            w.rootViewController = UIHostingController(rootView: RootView(tab: i).environmentObject(Model())); w.layoutIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.8)); save(w, "app-\(i)")
            // прокрутить каждый экран до конца: все строки, ползунки и анимация должны построиться
            for v in scrolls(w) where v.contentSize.height > v.bounds.height { for y in stride(from: 0, through: v.contentSize.height - v.bounds.height + 80, by: 240) { v.contentOffset.y = y; RunLoop.main.run(until: Date().addingTimeInterval(0.12)) } }
            save(w, "app-\(i)-end")
        }
    }
    private func scrolls(_ v: UIView) -> [UIScrollView] { ((v as? UIScrollView).map { [$0] } ?? []) + v.subviews.flatMap(scrolls) }
    /// Настройки меняются десятки раз подряд, пока ведут ползунок, и одновременно звучат клавиши.
    func testSettingsStorm() {
        let m = Model(), keep = m.settings; defer { m.settings = keep }
        for i in 0..<120 { m.settings.hue = Double(i) / 120; m.settings.saturation = 0.9; m.settings.pitch = Double(i % 10) / 10; m.settings.soundPreset = SoundEngine.presets[i % SoundEngine.presets.count].id; m.sound.play(.letter); m.sound.playFix() }
        RunLoop.main.run(until: Date().addingTimeInterval(1))
    }
}
