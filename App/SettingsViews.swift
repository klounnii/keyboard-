import SwiftUI
import UniformTypeIdentifiers
import KlavaCore

struct Row: View {
    let title: String, note: String; @Binding var on: Bool
    init(_ t: String, _ n: String = "", _ b: Binding<Bool>) { title = t; note = n; _on = b }
    var body: some View { Toggle(isOn: $on) { VStack(alignment: .leading, spacing: 2) { Text(title); if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) } } } }
}

struct TextSettings: View {
    @EnvironmentObject var m: Model
    @State private var word = ""
    @State private var short = ""
    @State private var full = ""
    @State private var black = ""
    private var note: String { switch m.settings.level { case .careful: return "Только явные опечатки"; case .balance: return "Подходит почти всем"; case .bold: return "Исправляет больше, но чаще придётся отменять" } }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Как исправлять", selection: $m.settings.level) { Text("Бережно").tag(Settings.Level.careful); Text("Баланс").tag(Settings.Level.balance); Text("Смело").tag(Settings.Level.bold) }.pickerStyle(.segmented)
                    Row("Подсказки", "Дописывают слово, когда продолжение почти очевидно", $m.settings.hints)
                } header: { Text("Как исправлять") } footer: { Text(note) }
                Section("Что исправлять") {
                    Row("Опечатки", "прмвет → привет", $m.settings.typos); Row("Раскладка", "ghbdtn → привет", $m.settings.layout)
                    Row("Слипшиеся слова", "какдела → как дела", $m.settings.split); Row("Лишний пробел", "при вет → привет", $m.settings.join)
                }
                Section("Знаки и заглавные") {
                    Row("Имена и города", "саша → Саша, в москве → в Москве", $m.settings.names); Row("Начинать с большой буквы", "Первое слово и слова после точки. Выключено: пишет с маленькой", $m.settings.sentence)
                    Row("Две заглавные", "ПРивет → Привет", $m.settings.twoCaps); Row("Запятые", "Ставит сама: привет, как дела", $m.settings.commas); Row("Точка двойным пробелом", "Два быстрых пробела ставят точку", $m.settings.dotSpace)
                    Row("Окончания", "он приехала → он приехал, ихний → их", $m.settings.endings); Row("Буква ё", "еще → ещё, зеленый → зелёный", $m.settings.yo); Row("Слово дважды", "в в магазин → в магазин", $m.settings.doubles)
                }
                Section {
                    ForEach(m.settings.myWords, id: \.self) { Text($0) }.onDelete { m.settings.myWords.remove(atOffsets: $0) }
                    adder("Например, Аксель", $word) { m.settings.myWords.append(word); word = "" }
                } header: { Text("Мои слова") } footer: { Text("Клавиатура их не исправляет и пишет с твоими заглавными") }
                Section {
                    ForEach(m.settings.shortcuts) { s in HStack { Text(s.short); Image(systemName: "arrow.right").foregroundStyle(.secondary); Text(s.full) } }.onDelete { m.settings.shortcuts.remove(atOffsets: $0) }
                    HStack { TextField("кд", text: $short).frame(width: 70); Image(systemName: "arrow.right").foregroundStyle(.secondary); TextField("как дела", text: $full)
                        Button("Добавить") { let k = short.trimmingCharacters(in: .whitespaces).lowercased(); m.settings.shortcuts.removeAll { $0.short == k }; m.settings.shortcuts.append(Shortcut(k, full)); short = ""; full = "" }.disabled(short.isEmpty || full.isEmpty) }.autocorrectionDisabled().textInputAutocapitalization(.never)
                    Row("Готовые сокращения", "спс → спасибо, пж → пожалуйста и ещё \(Settings.ready.count - 2)", $m.settings.readyShortcuts)
                } header: { Text("Сокращения") } footer: { Text("Набери коротко и нажми пробел") }
                Section {
                    ForEach(m.settings.blacklist, id: \.self) { Text($0) }.onDelete { m.settings.blacklist.remove(atOffsets: $0) }
                    adder("Слово", $black) { m.settings.blacklist.append(black.lowercased()); black = "" }
                } header: { Text("Никогда не исправлять") }
                Section {
                    Row("Двойной Shift", "Сразу после исправления возвращает, как было", $m.settings.undoShift); Row("Удаление", "Первое нажатие ⌫ отменяет исправление", $m.settings.undoBackspace)
                } header: { Text("Отмена") } footer: { Text("Отменённое слово клавиатура больше не трогает") }
            }.navigationTitle("Текст")
        }
    }
    private func adder(_ p: String, _ t: Binding<String>, _ f: @escaping () -> Void) -> some View {
        HStack { TextField(p, text: t).autocorrectionDisabled().textInputAutocapitalization(.never); Button("Добавить", action: f).disabled(t.wrappedValue.trimmingCharacters(in: .whitespaces).isEmpty) }
    }
}

struct SoundSettings: View {
    @EnvironmentObject var m: Model
    @State private var picking = false
    @State private var error: String?
    private var synth: Bool { m.settings.soundPreset != "apple" }
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Row("Звук клавиш", "", $m.settings.keySound); Row("Звук исправления", "Стеклянный звон, когда слово исправлено", $m.settings.fixSound); Row("Вибрация", "Лёгкий отклик на каждое нажатие", $m.settings.haptics)
                } footer: { Text("Для звука и вибрации включи «Полный доступ»") }
                Section("Набор") {
                    ForEach(SoundEngine.presets, id: \.id) { p in choice(p.id, p.title, p.note) }
                    if m.settings.customSound != nil { choice("custom", "Свой звук", "Обрезается и выравнивается сам") }
                    Button(m.settings.customSound == nil ? "Загрузить свой звук" : "Заменить свой звук") { picking = true }
                    if let error { Text(error).font(.footnote).foregroundStyle(.red) }
                }
                if synth {
                    Section("Настройка") {
                        slider("Громкость", $m.settings.volume); slider("Высота", $m.settings.pitch); slider("Длина", $m.settings.length); slider("Живость: насколько нажатия разные", $m.settings.liveliness)
                        Row("Пробел и ввод звучат ниже", "", $m.settings.lowSpace)
                    }
                }
            }.navigationTitle("Звуки")
            .fileImporter(isPresented: $picking, allowedContentTypes: [.audio]) { r in
                guard case .success(let u) = r else { return }
                let ok = u.startAccessingSecurityScopedResource(); defer { if ok { u.stopAccessingSecurityScopedResource() } }
                guard SoundEngine.load(u) != nil else { error = "Не получилось прочитать файл. Подойдут WAV, MP3, M4A."; return }
                let name = "sound-\(Int(Date().timeIntervalSince1970)).\(u.pathExtension)"
                do { try FileManager.default.copyItem(at: u, to: Store.folder.appendingPathComponent(name)) } catch { self.error = "Не получилось сохранить файл."; return }
                if let old = m.settings.customSound { try? FileManager.default.removeItem(at: Store.folder.appendingPathComponent(old)) }
                error = nil; m.settings.customSound = name; m.settings.soundPreset = "custom"; play()
            }
        }
    }
    private func play() { for i in 0..<4 { DispatchQueue.main.asyncAfter(deadline: .now() + 0.15 + Double(i) * 0.13) { m.sound.play(i == 3 ? .low : .letter) } } }
    private func choice(_ id: String, _ t: String, _ n: String) -> some View {
        Button { m.settings.soundPreset = id; play() } label: { HStack { VStack(alignment: .leading, spacing: 2) { Text(t).foregroundStyle(.primary); Text(n).font(.footnote).foregroundStyle(.secondary) }; Spacer(); if m.settings.soundPreset == id { Image(systemName: "checkmark").foregroundStyle(.tint) } } }.tint(.primary)
    }
    private func slider(_ t: String, _ v: Binding<Double>) -> some View { VStack(alignment: .leading) { Text(t); Slider(value: v, in: 0...1) { if !$0 { play() } } } }
}

/// Пример анимации. Проигрывается, только когда поменяли её саму, и не на каждый шаг ползунка.
struct EffectPreview: UIViewRepresentable {
    let settings: Settings, tick: Int
    final class Memo { var key = ""; var work: DispatchWorkItem? }
    private var key: String { "\(settings.effect)|\(settings.hue)|\(settings.saturation)|\(settings.spread)|\(settings.speed)|\(settings.glowSize)|\(tick)" }
    func makeCoordinator() -> Memo { Memo() }
    func makeUIView(context: Context) -> EffectView { EffectView() }
    func updateUIView(_ v: EffectView, context: Context) {
        let c = context.coordinator; guard c.key != key else { return }
        c.key = key; c.work?.cancel()
        let s = settings, w = DispatchWorkItem { [weak v] in v?.play("прекрасно", from: "прекрассно", s, base: .label, fontSize: 26) }
        c.work = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: w)
    }
    static func dismantleUIView(_ v: EffectView, coordinator c: Memo) { c.work?.cancel(); v.stop() }
}

struct MoreSettings: View {
    @EnvironmentObject var m: Model
    @State private var tick = 0
    @State private var wipe = false
    @State private var crash: String?
    private let effects: [(Settings.Effect, String)] = [(.glint, "Блик"), (.ghost, "Дух"), (.wave, "Волна"), (.glow, "Сияние"), (.sparks, "Искры"), (.none, "Нет")]
    private let colors: [(String, Double)] = [("Небо", 0.6), ("Фиалка", 0.77), ("Маджента", 0.87), ("Малина", 0.96), ("Апельсин", 0.07), ("Трава", 0.33), ("Мята", 0.47)]
    var body: some View {
        NavigationStack {
            Form {
                Section("Вид") {
                    Picker("Тема", selection: $m.settings.theme) { Text("Как в iOS").tag(Settings.Theme.system); Text("Тёмная").tag(Settings.Theme.dark); Text("Светлая").tag(Settings.Theme.light) }
                    Row("Буква над клавишей", "", $m.settings.popups); Row("Клавиша языка", "Без неё РУ и EN переключаются свайпом по пробелу", $m.settings.globeKey); Row("Эконом-режим", "Без анимации и обучения", $m.settings.eco); Row("Пауза", "Просто клавиатура, без исправлений", $m.settings.paused)
                }
                Section {
                    Row("Вставка скопированного", "Появляется над клавишами на 3 минуты. Чтобы iOS не спрашивала разрешение каждый раз: Настройки → Клава → Вставка из других приложений → Разрешить", $m.settings.clipboard)
                    Row("Умные эмодзи", "Пишешь «кинжал», справа появляется 🗡️: сразу он заменит слово, после пробела встанет рядом. К фразе эмодзи подбирает нейросеть прямо на телефоне, текст никуда не уходит", $m.settings.emojiHints)
                    Row("Переводчик Google", "Кнопка слева над клавишами", $m.settings.translator)
                    Picker("Переводить на", selection: $m.settings.translateTo) { ForEach(Translator.languages.filter { $0.code != "ru" }, id: \.code) { Text($0.name).tag($0.code) } }
                    SecureField("Свой ключ Google Cloud (не обязательно)", text: $m.settings.googleKey).textInputAutocapitalization(.never).autocorrectionDisabled()
                } header: { Text("Переводчик") } footer: { Text("Открой его кнопкой слева над клавишами, печатай как обычно: перевод сам встанет в поле, а набранное видно над клавишами. Для интернета клавиатуре нужен «Полный доступ». Русский переводится на выбранный язык, любой другой на русский. Пока переводчик открыт, набранный текст отправляется в Google. Всё остальное остаётся на телефоне.") }
                Section("Анимация исправления") {
                    Picker("Когда слово исправлено", selection: $m.settings.effect) { ForEach(effects, id: \.0) { Text($0.1).tag($0.0) } }
                    if m.settings.effect != .none {
                        EffectPreview(settings: m.settings, tick: tick).frame(height: 60).contentShape(Rectangle()).onTapGesture { tick += 1 }
                        HStack { ForEach(colors, id: \.0) { c in dot(Color(hue: c.1, saturation: 0.85, brightness: 1), m.settings.saturation > 0.03 && abs(m.settings.hue - c.1) < 0.01, c.0) { m.settings.hue = c.1; m.settings.saturation = 0.85 } }; dot(.primary, m.settings.saturation <= 0.03, "Без цвета") { m.settings.saturation = 0 } }
                        slider("Свой цвет", $m.settings.hue, 0...1); slider("Насыщенность", $m.settings.saturation, 0...1); slider("Перелив", $m.settings.spread, 0...1); slider("Размер сияния", $m.settings.glowSize, 0...1)
                        slider("Длительность: " + String(format: "%.1f с", m.settings.speed), $m.settings.speed, 0.3...2)
                    }
                }
                Section { Button("Забыть всё, чему научилась клавиатура", role: .destructive) { wipe = true }.confirmationDialog("Стереть выученные слова и отменённые исправления?", isPresented: $wipe, titleVisibility: .visible) { Button("Стереть", role: .destructive) { Store.save(Memory(), "memory"); Store.wiped = Date().timeIntervalSince1970 } } }
                    footer: { Text("Словари: OpenCorpora и wordfreq (CC BY-SA), ParaCrawl (CC0).") }
                if let crash {
                    Section { ShareLink("Отправить отчёт о сбое", item: crash); Button("Удалить отчёт", role: .destructive) { Store.crash = nil; self.crash = nil } } footer: { Text("Клава недавно вылетала. В отчёте только место сбоя в коде, набранного текста там нет.") }
                }
            }.navigationTitle("Настройки").onAppear { crash = Store.crash }
        }
    }
    private func dot(_ c: Color, _ on: Bool, _ name: String, _ f: @escaping () -> Void) -> some View { Button(action: f) { Circle().fill(c).frame(width: 26, height: 26).overlay(Circle().stroke(Color.accentColor, lineWidth: on ? 3 : 0).padding(-4)) }.buttonStyle(.plain).frame(maxWidth: .infinity).accessibilityLabel(name) }
    private func slider(_ t: String, _ v: Binding<Double>, _ r: ClosedRange<Double>) -> some View { VStack(alignment: .leading) { Text(t); Slider(value: v, in: r) } }
}
