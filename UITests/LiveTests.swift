import XCTest
import UIKit

/// Весь путь пользователя: включить клавиатуру в Настройках, выбрать глобусом, печатать по одной букве.
final class LiveTests: XCTestCase {
    let app = XCUIApplication(bundleIdentifier: "com.klava.keys"), prefs = XCUIApplication(bundleIdentifier: "com.apple.Preferences"), home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
    private var n = 0

    private func shot(_ name: String) {
        n += 1; let d = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHOTS"] ?? NSTemporaryDirectory())
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: d.appendingPathComponent("live-\(n)-\(name).png"))
    }
    private func tree(_ a: XCUIApplication, _ why: String) { print("TREE \(why)\n\(a.debugDescription)\nENDTREE") }
    private func find(_ a: XCUIApplication, _ words: [String], _ types: [XCUIElement.ElementType] = [.any], wait: Double = 6) -> XCUIElement? {
        let p = NSPredicate(format: "label IN %@ OR identifier IN %@", words, words), end = Date().addingTimeInterval(wait)
        repeat { for t in types { let e = a.descendants(matching: t).matching(p).firstMatch; if e.exists { return e } }; usleep(300_000) } while Date() < end
        return nil
    }
    private func press(_ e: XCUIElement) { e.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }

    private var ours: Bool { app.buttons["Переводчик"].exists  }
    private func key(_ k: String) -> XCUIElement { app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] %@ AND elementType != %d", k, XCUIElement.ElementType.staticText.rawValue)).firstMatch }
    private func type(_ s: String) {
        for c in s { let k = key(c == " " ? "Пробел" : String(c)); guard k.waitForExistence(timeout: 3) else { return XCTFail("нет клавиши «\(c)»") }; press(k) }
    }
    private var text: String { let f = app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch; return f.value as? String ?? "" }
    private func expect(_ want: String) {
        let end = Date().addingTimeInterval(3); while text != want, Date() < end { usleep(200_000) }
        XCTAssertEqual(text, want)
    }

    /// Строка по началу названия, с прокруткой списка.
    private func open(_ words: [String], _ step: String) -> Bool {
        let p = NSCompoundPredicate(orPredicateWithSubpredicates: words.map { NSPredicate(format: "label BEGINSWITH %@ OR identifier == %@", $0, $0) })
        for i in 0..<4 {
            for t in [XCUIElement.ElementType.button, .cell, .staticText] {
                let e = prefs.descendants(matching: t).matching(p).firstMatch
                if e.waitForExistence(timeout: i == 0 ? 3 : 1), e.isHittable { press(e); sleep(2); return true }
            }
            prefs.swipeUp(); sleep(1)
        }
        tree(prefs, "не найдено: \(step)"); shot("нет-\(step)"); return false
    }
    private func enableInSettings() {
        prefs.launch(); sleep(3)
        guard open(["com.apple.settings.general", "Основные", "General"], "general"), open(["Клавиатура", "Keyboard"], "keyboard"), open(["Клавиатуры", "Keyboards"], "keyboards"),
              open(["Новая клавиатура", "Новые клавиатуры", "Add New Keyboard"], "add") else { return }
        shot("list"); guard open(["Клава", "Klava"], "klava") else { return }
        shot("added"); guard open(["Клава", "Klava"], "klava-row") else { return }
        let s = prefs.switches.firstMatch; guard s.waitForExistence(timeout: 4) else { tree(prefs, "нет полного доступа"); return }
        for i in 0..<4 where s.value as? String != "1" {   // первое касание на медленной машине иногда пропадает
            if i % 2 == 0 { s.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.5)).tap() } else { s.switches.firstMatch.exists ? s.switches.firstMatch.tap() : s.tap() }
            sleep(2); if i == 0 { shot("access") }
            for a in [prefs, home] { if let ok = find(a, ["Разрешить", "Allow"], [.button], wait: 2) { press(ok); sleep(3); break } }
        }
        XCTAssertEqual(s.value as? String, "1", "полный доступ не включился")
        print("LIVE полный доступ:", s.value ?? "-"); shot("enabled")
    }

    private func skipIntro() { if let c = find(app, ["Продолжить", "Continue"], [.button], wait: 3) { press(c); sleep(2) } }

    /// Скопировали в другом приложении — над клавишами появилась вставка. iOS при первом чтении спрашивает разрешение.
    private func paste() {
        UIPasteboard.general.string = "из буфера"
        guard let b = find(app, ["Вставить скопированное"], [.button], wait: 6) else { shot("нет-вставки"); return XCTFail("скопированное не предложено") }
        let seen = Date().addingTimeInterval(8); while b.value as? String != "есть текст", Date() < seen { usleep(200_000) }; print("LIVE \(clock) скопированное: \(b.value ?? "-")")
        shot("clip"); press(b); sleep(2); shot("clip-ask"); print("LIVE \(clock) нажали вставку")
        for a in text.contains("из буфера") ? [] : [home, app] { if let ok = find(a, ["Разрешить вставку", "Allow Paste"], [.button], wait: 12) { print("LIVE \(clock) iOS спросила о вставке"); press(ok); sleep(2); break } }
        let end = Date().addingTimeInterval(8); while !text.contains("из буфера"), Date() < end { usleep(300_000) }
        shot("clip-done"); print("LIVE вставка:", text); XCTAssertTrue(text.hasSuffix("из буфера"), "не вставилось: \(text)"); type(" ")
    }

    /// Переводчик в самом расширении: настоящая сеть и настоящий Google.
    private func translate() {
        guard let b = find(app, ["Переводчик"], [.button], wait: 3) else { return XCTFail("нет кнопки переводчика") }
        press(b)
        // Перевод должен встать в поле сам, а потом обновиться, когда допечатали ещё слово.
        func arrives(_ w: String) -> Bool { let end = Date().addingTimeInterval(15); while !text.lowercased().contains(w), Date() < end { usleep(300_000) }; return text.lowercased().contains(w) }
        let ok = arrives("how are you"); shot("translate"); print("LIVE перевод:", text); XCTAssertTrue(ok, "перевод не встал в поле: \(text)"); guard ok else { tree(app, "нет перевода"); return }
        type(" собака"); let more = arrives("dog"); sleep(1); shot("translated"); print("LIVE перевод дальше:", text)
        XCTAssertTrue(more, text); XCTAssertFalse(text.contains { ("а"..."я").contains($0) }, "русский текст остался в поле: \(text)")
        if let x = find(app, ["Закрыть переводчик"], [.button], wait: 2) { press(x); sleep(1) }
    }

    /// Где стоит клавиатура, от низа экрана: верх всей панели, верхнего ряда и пробела.
    private struct Place { var panel: CGFloat, top: CGFloat, bottom: CGFloat }
    private func place(_ who: String) -> Place? {
        let a = key("й"), b = app.descendants(matching: .any).matching(NSPredicate(format: "label ==[c] 'Пробел' OR identifier == 'space'")).firstMatch
        guard a.waitForExistence(timeout: 4), b.exists, let s = try? app.snapshot() else { print("LIVE \(who): клавиш не видно"); tree(app, "нет клавиш: \(who)"); return nil }
        let W = s.frame.width, H = s.frame.height; var top = H
        func go(_ e: XCUIElementSnapshot) { let f = e.frame; if f.width > W * 0.9, abs(f.maxY - H) < 2, f.minY > H * 0.25 { top = min(top, f.minY) }; e.children.forEach(go) }
        s.children.dropFirst().forEach(go)   // первое окно — само приложение, дальше окна клавиатуры
        // У Apple в рамку клавиши входит и промежуток под ней, поэтому сравниваем верх клавиш, а не середину.
        let p = Place(panel: H - top, top: H - a.frame.minY, bottom: H - b.frame.minY)
        print("LIVE \(who): экран \(s.frame.size), панель \(p.panel), «й» \(a.frame), пробел \(b.frame)"); return p
    }
    /// «Клава» должна стоять там же, где родная клавиатура, и быть такой же высоты.
    /// Ряды сверяем точно. Верх панели стоя бывает на 7 pt ниже или на 10 выше: систему со стеклом и без него «Клава» не различает, см. Brain.roof.
    /// Лёжа Apple сообщает рамку внутреннего вида, она на 4 pt ниже видимого края: на снимках верх панелей совпадает.
    private func compare(_ how: String, _ apple: Place?, _ ours: Place?, panel: CGFloat = 10.5) {
        guard let a = apple, let k = ours else { return XCTFail("\(how): не с чем сравнить") }
        XCTAssertEqual(k.panel, a.panel, accuracy: panel, "\(how): высота панели не как у Apple"); XCTAssertEqual(k.top, a.top, accuracy: 1.5, "\(how): верхний ряд"); XCTAssertEqual(k.bottom, a.bottom, accuracy: 1.5, "\(how): нижний ряд")
    }
    private func lying(_ who: String) -> Place? { XCUIDevice.shared.orientation = .landscapeLeft; sleep(3); shot("lying"); defer { XCUIDevice.shared.orientation = .portrait; sleep(2) }; return place(who + " лёжа") }
    /// Открыть «Клаву» касанием по иконке. app.launch() ставит приложение заново, и симулятор на этом срывается.
    private func openApp() -> Bool {
        XCUIDevice.shared.press(.home); sleep(2); let icon = home.icons.matching(identifier: "Клава").firstMatch
        for _ in 0..<4 where !(icon.exists && icon.isHittable) { home.swipeLeft(); sleep(1) }
        guard icon.exists, icon.isHittable else { tree(home, "нет иконки"); shot("нет-иконки"); return false }
        press(icon); guard app.wait(for: .runningForeground, timeout: 30) else { shot("не-открылась"); return false }
        // На медленной машине поле появляется не сразу, а какого оно вида, видно только тогда.
        let line = app.textFields.firstMatch, area = app.textViews.firstMatch; for _ in 0..<30 where !line.exists && !area.exists { sleep(1) }
        sleep(1); let f = line.exists ? line : area; guard f.exists else { tree(app, "нет поля"); shot("нет-поля"); return false }
        press(f); sleep(3); return true
    }
    private var clock: String { let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f.string(from: Date()) }
    /// Касания ровно между клавишами. Система отдаёт их расширению, только если фон там не прозрачный.
    private func gaps() {
        func at(_ x: CGFloat, _ y: CGFloat) { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)).tap() }
        var got = 0, taps = 0
        for (a, b, under) in [("п", "р", "и"), ("в", "а", "с"), ("о", "л", "ь"), ("е", "н", "п")] {
            let l = key(a).frame, r = key(b).frame, d = key(under).frame, x = (l.maxX + r.minX) / 2, y = (l.maxY + d.minY) / 2
            for p in [(x, l.midY), (l.midX, y), (x, y)] { let was = text.count; at(p.0, p.1); let end = Date().addingTimeInterval(2); while text.count == was, Date() < end { usleep(100_000) }; got += text.count > was ? 1 : 0; taps += 1; type(" ") }
        }
        sleep(1); shot("gaps"); print("LIVE между клавишами:", got, "из", taps); XCTAssertEqual(got, taps, "нажатия между клавишами теряются")
    }

    /// Родное меню эмодзи: снимки и рамки, по ним сделано меню «Клавы».
    private func appleEmoji() {
        func frames(_ why: String) {
            guard let s = try? app.snapshot() else { return }; let H = s.frame.height; var left = 70
            func go(_ e: XCUIElementSnapshot, _ d: Int) { let f = e.frame
                if f.minY > H * 0.35, f.width > 0, left > 0 { left -= 1; print("LIVE рамка \(why) \(d) т\(e.elementType.rawValue) «\(e.label.prefix(28))» \(e.identifier.prefix(24)) \((f.minX * 10).rounded() / 10) \((f.minY * 10).rounded() / 10) \((f.width * 10).rounded() / 10) \((f.height * 10).rounded() / 10)") }
                e.children.forEach { go($0, d + 1) } }
            s.children.dropFirst().forEach { go($0, 0) }
        }
        func at(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate { app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x, dy: y)) }
        guard let e = find(app, ["Эмодзи", "эмодзи", "Emoji", "emoji"], [.key, .button], wait: 4) else { return tree(app, "нет клавиши эмодзи") }
        press(e); sleep(3); skipIntro()
        if e.exists, app.keys["Q"].exists || key("й").exists { press(e); sleep(3); skipIntro() }   // первое касание ушло на подсказку системы
        shot("emoji-1"); frames("начало")
        let W = app.frame.width, H = app.frame.height
        at(W * 0.8, H - 200).press(forDuration: 0.05, thenDragTo: at(W * 0.2, H - 200)); sleep(2); shot("emoji-2"); frames("дальше")
        at(W * 0.8, H - 200).press(forDuration: 0.05, thenDragTo: at(W * 0.5, H - 200)); sleep(2); shot("emoji-3")
        for (i, x) in [0.25, 0.42, 0.58, 0.74].enumerated() { at(W * x, H - 88).tap(); sleep(2); shot("emoji-part-\(i)") }
        XCUIDevice.shared.appearance = .light; sleep(2); shot("emoji-light"); XCUIDevice.shared.appearance = .dark; sleep(1)
        XCUIDevice.shared.orientation = .landscapeLeft; sleep(3); shot("emoji-lying"); frames("лёжа"); XCUIDevice.shared.orientation = .portrait; sleep(2)
        if let f = app.searchFields.firstMatch.exists ? app.searchFields.firstMatch : find(app, ["Поиск эмодзи", "Найти эмодзи", "Search Emoji"], [.any], wait: 2) { press(f); sleep(2); shot("emoji-search"); frames("поиск"); press(e); sleep(1) }
        if let b = find(app, ["АБВ", "ABC", "Следующая клавиатура", "Русский"], [.key, .button], wait: 2) { press(b); sleep(2) }; shot("emoji-back")
    }

    /// Выбрать «Клаву» глобусом. По одному касанию с паузами iOS прыгает между двумя последними раскладками, поэтому, если не вышло, берём её из меню долгого нажатия.
    private func choose() {
        for i in 0..<6 where !ours {
            if i % 2 == 1, menu() { continue }
            guard let g = find(app, ["Следующая клавиатура", "Next keyboard"], [.button, .key], wait: 2) else { app.coordinate(withNormalizedOffset: CGVector(dx: 0.105, dy: 0.954)).tap(); sleep(3); skipIntro(); continue }
            press(g); sleep(3); skipIntro(); shot("globe")
        }
    }
    private func menu() -> Bool {
        let at = find(app, ["Следующая клавиатура", "Next keyboard"], [.button, .key], wait: 2)?.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)) ?? app.coordinate(withNormalizedOffset: CGVector(dx: 0.105, dy: 0.954))
        at.press(forDuration: 1.2); sleep(1); shot("globe-menu"); let half = app.frame.height * 0.45
        for a in [app, home] {
            // Заголовок самого приложения тоже «Клава», но он вверху экрана.
            for e in a.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH 'Клава' OR label BEGINSWITH 'Klava'")).allElementsBoundByIndex where e.frame.minY > half && e.frame.height < 90 && e.frame.height > 10 { press(e); sleep(4); print("LIVE «Клава» из меню глобуса: \(ours)"); return true }
        }
        tree(app, "меню глобуса"); app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap(); sleep(1); return false
    }
    /// Как бы ни открыли «Клаву», она той же высоты, что родная, и ничего не прилипает к верхнему краю.
    /// iOS то рисует над чужой клавиатурой пустую полосу, то нет: смотря переключились на неё или открыли заново.
    func testPlacement() throws {
        continueAfterFailure = true; enableInSettings(); guard openApp() else { return XCTFail("приложение не открылось") }
        skipIntro(); let apple = place("Apple"); choose(); XCTAssertTrue(ours, "система не показала «Клаву»"); guard ours else { return }
        func check(_ how: String) { if !key("й").waitForExistence(timeout: 10) { press(app.textFields.firstMatch.exists ? app.textFields.firstMatch : app.textViews.firstMatch); sleep(2) }; print("LIVE \(clock) \(how)"); compare(how, apple, place(how)); shot("place") }
        func emoji(_ how: String) { press(key("Эмодзи")); sleep(2); shot("place-emoji"); if let s = try? app.snapshot() { print("LIVE \(how) эмодзи"); func go(_ e: XCUIElementSnapshot) { if e.label == "Поиск эмодзи" || e.frame.width == s.frame.width && e.frame.minY > 300 { print("LIVE рамка \(how) \(e.label) \(e.frame)") }; e.children.forEach(go) }; go(s) } }
        check("переключились"); emoji("переключились"); if let b = find(app, ["АБВ"], [.button], wait: 3) { press(b); sleep(1) }; check("из эмодзи")
        XCUIDevice.shared.press(.home); sleep(2); app.activate(); sleep(3); check("вернулись")
        emoji("вернулись"); XCUIDevice.shared.press(.home); sleep(2); app.activate(); sleep(3); check("свернули в эмодзи")
        if let g = find(app, ["Следующая клавиатура", "Next keyboard"], [.button, .key], wait: 2) { press(g); sleep(3); shot("other"); choose(); check("туда и обратно") }
        prefs.activate(); sleep(3); app.activate(); sleep(3); check("после другого приложения")
        app.terminate(); sleep(1); if openApp() { if !ours { print("LIVE после перезапуска iOS открыла не «Клаву», выбираем снова"); choose() }; check("приложение запустили заново"); type("да "); paste(); emoji("в конце") }
    }

    /// Яркость точек в полосе клавиш. Для сравнения двух снимков одной и той же раскладки.
    private func pixels(_ r: CGRect) -> [UInt8] {
        guard let c = XCUIScreen.main.screenshot().image.cgImage else { return [] }; let k = CGFloat(c.width) / app.frame.width
        guard let p = c.cropping(to: CGRect(x: r.minX * k, y: r.minY * k, width: r.width * k, height: r.height * k)) else { return [] }
        let w = Int(r.width), h = Int(r.height); var d = [UInt8](repeating: 0, count: w * h)
        d.withUnsafeMutableBytes { b in CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)?.draw(p, in: CGRect(x: 0, y: 0, width: w, height: h)) }
        return d
    }
    /// После переключения с родной клавиатуры на «Клаву» и обратно под клавишами ничего не просвечивает.
    func testLeftovers() throws {
        let bare = ProcessInfo.processInfo.environment["BARE"] == "1"
        continueAfterFailure = true; enableInSettings(); guard openApp() else { return XCTFail("приложение не открылось") }
        skipIntro(); choose(); XCTAssertTrue(ours, "система не показала «Клаву»"); guard ours else { return }
        for look in [XCUIDevice.Appearance.dark, .light] {
            XCUIDevice.shared.appearance = look; let name = look == .dark ? "темно" : "светло"; sleep(2)
            guard let b = find(app, ["Проверка полей"], [.button], wait: 5) else { tree(app, "нет экрана проверки"); return XCTFail("нет экрана проверки") }
            press(b); sleep(4); if !ours { choose() }; guard ours else { return XCTFail("«Клава» не открылась на экране проверки") }
            let a = key("й").frame, z = key("Пробел").frame, area = CGRect(x: 6, y: a.minY, width: app.frame.width - 12, height: z.maxY - a.minY)
            shot("clean-\(look == .dark ? "dark" : "light")"); let clean = pixels(area); XCTAssertFalse(clean.isEmpty)
            // Ровный сдвиг тона допустим, фигуры — нет: вычитаем средний сдвиг и смотрим, что осталось.
            func foreign(_ how: String) -> Double? {
                let now = pixels(area); guard now.count == clean.count else { XCTFail("клавиши сместились"); return nil }
                let d = zip(now, clean).map { Int($0) - Int($1) }, mid = d.sorted()[d.count / 2], bad = d.filter { abs($0 - mid) > 12 }.count
                let part = Double(bad) / Double(d.count) * 100; print("LIVE следы \(name) \(how): сдвиг \(mid), чужого \((part * 100).rounded() / 100)%, больше всего \(d.map { abs($0 - mid) }.max() ?? 0)"); return part
            }
            for i in 1...3 {
                guard let g = find(app, ["Следующая клавиатура", "Next keyboard"], [.button, .key], wait: 3) else { return XCTFail("нет глобуса") }
                press(g); sleep(2); if i == 1 { shot("apple") }; choose(); sleep(2); guard ours else { return XCTFail("«Клава» не вернулась") }
                shot("back-\(look == .dark ? "dark" : "light")-\(i)"); guard let part = foreign("\(i)") else { return }
                if !bare { XCTAssertLessThan(part, 1, "под «Клавой» просвечивают клавиши Apple") }
            }
            // Симулятор сам клавиши почти не забывает. Кладём их под «Клаву» нарочно: без подложки их обязано быть видно, с ней — нет.
            guard let put = find(app, ["Подложить"], [.button], wait: 3) else { return XCTFail("нет кнопки «Подложить»") }
            press(put); sleep(2); let how = "\(put.value ?? "?")"; print("LIVE подложили \(how)"); XCTAssertTrue(how.hasPrefix("есть"), "некуда подложить: проверка ничего не проверяет"); shot("put-\(look == .dark ? "dark" : "light")"); guard let part = foreign("подложено") else { return }
            if bare { XCTAssertGreaterThan(part, 1, "без подложки чужие клавиши не видны: проверка ничего не проверяет") } else { XCTAssertLessThan(part, 1, "подложенные клавиши видны сквозь «Клаву»") }
            if let n = app.navigationBars.buttons.firstMatch.exists ? app.navigationBars.buttons.firstMatch : nil { press(n); sleep(2) }
        }
        XCUIDevice.shared.appearance = .dark
    }

    func testRealKeyboard() throws {
        continueAfterFailure = true
        enableInSettings()
        guard openApp() else { return XCTFail("приложение не открылось") }
        skipIntro(); shot("start"); let apple = ours ? nil : place("Apple"), appleLying = ours ? nil : lying("Apple")
        if !ours { appleEmoji(); if !key("й").waitForExistence(timeout: 2) { guard openApp() else { return XCTFail("приложение не открылось после эмодзи") } } }
        choose(); shot("klava")
        if !ours { tree(app, "«Клава» не открылась") }
        XCTAssertTrue(ours, "система не показала «Клаву»"); guard ours else { return }; print("LIVE «Клава» открыта")
        compare("стоя", apple, place("Клава"))

        type("прмвет"); sleep(1); shot("typo"); type(" "); expect("привет "); shot("fixed")
        type("какдела "); expect("привет, как дела "); shot("split")
        type("что то случилось "); expect("привет, как дела что-то случилось "); shot("hyphen")
        paste()
        translate()
        gaps()
        press(key("Эмодзи")); sleep(2); shot("our-emoji-1")
        if let f = find(app, ["Поиск эмодзи"], [.button], wait: 3) { press(f); sleep(2); type("серд"); sleep(1); shot("our-emoji-search"); press(key("Эмодзи")); sleep(1) } else { XCTFail("нет поиска эмодзи"); tree(app, "эмодзи") }
        if let b = find(app, ["АБВ"], [.button], wait: 3) { press(b); sleep(1) }; XCTAssertTrue(key("й").waitForExistence(timeout: 3), "из эмодзи нет пути назад к буквам")
        let sp = key("Пробел")
        sp.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(forDuration: 0.02, thenDragTo: sp.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))); usleep(300_000); shot("english")
        XCTAssertTrue(key("q").waitForExistence(timeout: 2), "свайп по пробелу не сменил язык")
        // обратно на русский и сравнить лёжа
        let e = key("Пробел"); e.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).press(forDuration: 0.02, thenDragTo: e.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5))); usleep(500_000)
        compare("лёжа", appleLying, lying("Клава"), panel: 5)
        if ours { tree(app, "готово") }
    }
}
