import XCTest
import SwiftUI
import KlavaCore
@testable import Klava

final class FakeField: TextTarget {
    var before = "", after = "", selected: String?
    func insert(_ s: String) { before += s }
    func deleteBackward() { if !before.isEmpty { before.removeLast() } }
    func move(_ n: Int) { if n > 0 { let k = min(n, after.count); before += after.prefix(k); after = String(after.dropFirst(k)) } else { let k = min(-n, before.count); after = before.suffix(k) + after; before = String(before.dropLast(k)) } }
}

final class KeyboardTests: XCTestCase {
    var brain: Brain!, field: FakeField!
    override func setUp() {
        brain = Brain(frame: CGRect(x: 0, y: 0, width: 393, height: 261)); field = FakeField(); brain.target = field
        var s = Settings(); s.keySound = false; brain.settings = s; brain.memory = Memory(); brain.corrector?.memory = Memory(); brain.keys.lang = .ru; brain.contextChanged(external: true)
    }
    func type(_ s: String) { for c in s { c == " " ? brain.press(.space, repeated: false) : brain.key(brain.keys.shift != .off ? c.uppercased() : String(c), tap: Keys.centers[brain.keys.lang]?[c]) } }

    func testDictionariesAreBundled() { XCTAssertNotNil(brain.corrector) }
    func testTypingLikeInTheVideo() { type("прмвет какдела"); type(" "); XCTAssertEqual(field.before, "Привет как дела ") }
    func testLayoutSwitchesKeyboard() { brain.keys.lang = .en; type("ghbdtn "); XCTAssertEqual(field.before, "Привет "); XCTAssertEqual(brain.keys.lang, .ru) }
    func testDoubleShiftUndo() { type("поехалиии"); brain.key("!", tap: nil); XCTAssertEqual(field.before, "Поехали!"); brain.doubleShift(); XCTAssertEqual(field.before, "Поехалиии!"); type(" поехалиии "); XCTAssertEqual(field.before, "Поехалиии! Поехалиии ") }
    func testBackspaceUndo() { type("прмвет "); brain.press(.backspace, repeated: false); XCTAssertEqual(field.before, "Прмвет") }
    func testBackspaceIsPlainAfterComma() { type("думаю что "); XCTAssertEqual(field.before, "Думаю, что "); brain.press(.backspace, repeated: false); XCTAssertEqual(field.before, "Думаю, что") }
    func testDoubleSpaceMakesPeriod() { type("да  "); XCTAssertEqual(field.before, "Да. "); XCTAssertEqual(brain.keys.shift, .on) }
    func testRawFieldIsUntouched() { brain.raw = true; brain.capitalization = .none; brain.contextChanged(external: true); type("прмвет "); XCTAssertEqual(field.before, "прмвет ") }
    func testManualLowercaseIsKept() { brain.press(.shift, repeated: false); type("да "); XCTAssertEqual(field.before, "да ") }
    func testSwipeOnSpaceSwitchesLanguage() { brain.swipeSpace(); XCTAssertEqual(brain.keys.lang, .en); brain.swipeSpace(); XCTAssertEqual(brain.keys.lang, .ru); XCTAssertEqual(field.before, "") }
    func testCapsLockWithoutFix() { brain.doubleShift(); XCTAssertEqual(brain.keys.shift, .locked) }

    // Снимки экранов: CI складывает их в папку, чтобы вид можно было проверить глазами.
    private func save(_ v: UIView, _ name: String) {
        let img = UIGraphicsImageRenderer(bounds: v.bounds, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 2; return f }()).image { _ in v.drawHierarchy(in: v.bounds, afterScreenUpdates: true) }
        let dir = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHOTS"] ?? NSTemporaryDirectory()); try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? img.pngData()?.write(to: dir.appendingPathComponent(name + ".png"))
    }
    private func window() throws -> UIWindow { try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.windows.first }.first) }
    func testKeyboardShots() throws {
        let w = try window(), host = UIView(frame: CGRect(x: 0, y: 200, width: w.bounds.width, height: Brain.stripHeight + KeyboardView.height(width: w.bounds.width, compact: false))); w.addSubview(host); defer { host.removeFromSuperview() }
        brain.frame = host.bounds; host.addSubview(brain)
        for dark in [false, true] {
            host.backgroundColor = dark ? UIColor(white: 0.17, alpha: 1) : UIColor(red: 0.82, green: 0.835, blue: 0.86, alpha: 1); brain.systemDark = dark; let n = dark ? "dark" : "light"
            func snap(_ s: String) { host.layoutIfNeeded(); brain.keys.layoutIfNeeded(); save(host, "kb-\(n)-\(s)") }
            field.before = "Добрый в"; brain.contextChanged(external: true); snap("ghost")
            field.before = "Ну прмвет"; brain.contextChanged(external: true); snap("fix")
            brain.keys.previewPopup("п"); snap("popup"); brain.keys.refresh(); brain.keys.page = .numbers; snap("numbers"); brain.keys.page = .letters
            brain.keys.lang = .en; field.before = ""; brain.contextChanged(external: true); snap("en"); brain.keys.lang = .ru
        }
        brain.strip.setTranslating(true, code: "en"); brain.strip.setTranslation("Hi! How are you? I think I will make it.", ready: true); host.layoutIfNeeded(); save(host, "kb-translate"); brain.strip.setTranslating(false, code: "en")
        brain.longPress(.page(.numbers)); host.layoutIfNeeded(); brain.layoutIfNeeded(); save(host, "kb-quick")
    }
    func testAppShots() throws {
        let w = try window(), old = w.rootViewController; defer { w.rootViewController = old }
        for i in 0..<5 { w.rootViewController = UIHostingController(rootView: RootView(tab: i).environmentObject(Model())); w.layoutIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.8)); save(w, "app-\(i)") }
    }
    func testSoundsAreAudible() {
        for p in SoundEngine.presets where p.id != "apple" { let x = SoundEngine.synth(p.voice, pitch: 1, length: 1); XCTAssertGreaterThan(x.map(abs).max()!, 0.2, p.id); XCTAssertFalse(x.contains { $0.isNaN }) }
    }
}
