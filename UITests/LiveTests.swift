import XCTest

/// Клавиатура запускается системой как расширение, буквы нажимаются по одной.
final class LiveTests: XCTestCase {
    let app = XCUIApplication()
    private func shot(_ n: String) {
        let d = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHOTS"] ?? NSTemporaryDirectory()); try? XCUIScreen.main.screenshot().pngRepresentation.write(to: d.appendingPathComponent("live-\(n).png"))
    }
    private var ours: Bool { app.buttons["Переводчик"].exists || app.buttons["Перевести с помощью Google"].exists }
    private func tap(_ k: String) { let e = app.keys[k]; XCTAssertTrue(e.waitForExistence(timeout: 3), "нет клавиши \(k)"); if e.exists { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() } }
    private func type(_ s: String) { for c in s { tap(c == " " ? "Пробел" : String(c)) } }

    func testRealKeyboard() throws {
        continueAfterFailure = true
        app.launchArguments = ["-try", ""]; app.launch(); sleep(4); shot("1-start")
        for i in 0..<3 where !ours {
            app.coordinate(withNormalizedOffset: CGVector(dx: 0.105, dy: 0.954)).tap(); sleep(3); shot("2-switch\(i)")
        }
        if !ours { print("LIVE", app.debugDescription.suffix(6000)) }
        XCTAssertTrue(ours, "система не показала «Клаву»"); guard ours else { return }
        let field = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch
        type("прмвет"); sleep(1); shot("3-typo"); type(" "); shot("4-fixed")
        XCTAssertEqual(field.value as? String, "Привет ")
        type("какдела "); sleep(1); shot("5-split"); XCTAssertEqual(field.value as? String, "Привет как дела ")
        let space = app.keys["Пробел"]
        space.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(forDuration: 0.02, thenDragTo: space.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))); usleep(400_000); shot("6-english")
        XCTAssertTrue(app.keys["q"].waitForExistence(timeout: 2)); print("LIVE value:", field.value ?? "-")
    }
}
