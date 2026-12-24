import SwiftUI
import Charts
import KlavaCore

struct TrainView: View {
    @EnvironmentObject var m: Model
    @State private var result: Run?
    @State private var running = false
    @State private var game = false
    var body: some View {
        NavigationStack {
            Form {
                Section { HStack { Stat(value: "\(m.rating)", title: m.runs.isEmpty ? "Рейтинг появится после первой тренировки" : Run.level(m.rating)); Stat(value: "\(m.runs.map(\.wpm).max() ?? 0)", title: "Рекорд, слов в минуту") } }
                Section { Button { running = true } label: { Label("Начать тренировку", systemImage: "play.fill") }; Button { game = true } label: { Label("Играть: слова падают", systemImage: "gamecontroller.fill") } }
                if let r = result ?? m.runs.last { ResultSection(run: r) }
                if !m.misses.isEmpty { Section { Heat(misses: m.misses) } header: { Text("Где ты ошибаешься") } footer: { Text("Чем краснее клавиша, тем чаще мимо") } }
                if m.runs.count > 1 { Section("Прогресс") { Chart(Array(m.runs.suffix(30).enumerated()), id: \.offset) { LineMark(x: .value("Попытка", $0.offset + 1), y: .value("Слов в минуту", $0.element.wpm)) }.frame(height: 140).padding(.vertical, 6) } }
            }.navigationTitle("Тренировка")
            .fullScreenCover(isPresented: $running) { TypingTest(words: (0..<25).map { _ in m.words.randomElement()! }) { r, x in result = r; m.add(r, misses: x) } }
            .fullScreenCover(isPresented: $game) { FallingGame(words: m.words) }
        }
    }
}

struct ResultSection: View {
    let run: Run
    var body: some View {
        Section("Последний результат") {
            HStack { Stat(value: "\(run.wpm)", title: "слов в минуту"); Stat(value: "\(run.accuracy)%", title: "точность") }
            HStack { Stat(value: "\(run.cpm)", title: "знаков в минуту"); Stat(value: "\(run.evenness)%", title: "ровность") }
            Chart(Array(run.speeds.enumerated()), id: \.offset) { BarMark(x: .value("Слово", $0.offset + 1), y: .value("Слов в минуту", $0.element)).cornerRadius(2) }.frame(height: 120).padding(.vertical, 6)
            ShareLink("Поделиться", item: "Моя скорость печати: \(run.wpm) слов в минуту, точность \(run.accuracy)%. Рейтинг \(run.score), \(Run.level(run.score)).")
        }
    }
}

struct Heat: View {
    let misses: [String: Int]
    var body: some View {
        let top = Double(misses.values.max() ?? 1)
        VStack(spacing: 5) { ForEach(Keys.rows(.ru), id: \.self) { row in HStack(spacing: 4) { ForEach(row, id: \.self) { c in
            Text(String(c)).font(.callout).frame(maxWidth: 30, minHeight: 34).frame(maxWidth: .infinity).background(Color.red.opacity(0.75 * Double(misses[String(c)] ?? 0) / top), in: RoundedRectangle(cornerRadius: 5)).background(Color.secondary.opacity(0.15), in: RoundedRectangle(cornerRadius: 5)) } } } }.padding(.vertical, 4)
    }
}

struct TypingTest: View {
    let words: [String]; let done: (Run, [String: Int]) -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Bool
    @State private var i = 0
    @State private var input = ""
    @State private var start: Date?
    @State private var wordStart = Date()
    @State private var speeds: [Int] = []
    @State private var right = 0
    @State private var wrong = 0
    @State private var misses: [String: Int] = [:]
    @State private var ok: [Bool] = []
    private func same(_ a: Character, _ b: Character) -> Bool { String(a).lowercased().replacingOccurrences(of: "ё", with: "е") == String(b).lowercased().replacingOccurrences(of: "ё", with: "е") }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack { Text("\(i)/\(words.count)").font(.headline).monospacedDigit(); Spacer(); Button("Стоп") { dismiss() } }
            ScrollView { line.font(.title2).lineSpacing(8).frame(maxWidth: .infinity, alignment: .leading) }
            TextField("Печатай здесь", text: $input).font(.title3).textFieldStyle(.roundedBorder).autocorrectionDisabled().textInputAutocapitalization(.never).focused($focus).onChange(of: input) { change($0) }
        }.padding().onAppear { focus = true }
    }
    private var line: Text {
        words.enumerated().reduce(Text("")) { t, w in
            let part: Text
            if w.offset < i { part = Text(w.element).foregroundColor(ok[w.offset] ? .primary : .red) } else if w.offset > i { part = Text(w.element).foregroundColor(.secondary) }
            else { let inp = Array(input); part = Array(w.element).enumerated().reduce(Text("")) { $0 + Text(String($1.element)).foregroundColor($1.offset < inp.count ? (same(inp[$1.offset], $1.element) ? .accentColor : .red) : .primary).underline($1.offset == inp.count) } }
            return t + part + Text(" ")
        }
    }
    private func change(_ s: String) {
        guard i < words.count, !s.isEmpty else { return }
        if start == nil { start = Date(); wordStart = Date() }
        let target = Array(words[i])
        guard s.hasSuffix(" ") else {
            let a = Array(s); if a.count <= target.count, let l = a.last { if same(l, target[a.count - 1]) { right += 1 } else { wrong += 1; misses[String(target[a.count - 1]), default: 0] += 1 } }
            return
        }
        let typed = Array(s.trimmingCharacters(in: .whitespaces)); guard !typed.isEmpty else { input = ""; return }
        ok.append(typed.count == target.count && zip(typed, target).allSatisfy(same))
        speeds.append(Int(min(250, Double(target.count + 1) / 5 / max(0.05, Date().timeIntervalSince(wordStart) / 60)))); wordStart = Date(); i += 1; input = ""
        guard i == words.count, let start else { return }
        let minutes = Date().timeIntervalSince(start) / 60, chars = zip(words, ok).filter(\.1).reduce(0) { $0 + $1.0.count + 1 }
        let mean = Double(speeds.reduce(0, +)) / Double(speeds.count), dev = sqrt(speeds.reduce(0.0) { $0 + pow(Double($1) - mean, 2) } / Double(speeds.count))
        done(Run(wpm: Int(Double(chars) / 5 / minutes), accuracy: 100 * right / max(1, right + wrong), cpm: Int(Double(chars) / minutes), evenness: max(0, Int(100 - 100 * dev / max(1, mean))), right: right, wrong: wrong, speeds: speeds), misses)
        dismiss()
    }
}

struct FallingGame: View {
    let words: [String]
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focus: Bool
    struct Drop: Identifiable { let id = UUID(); let word: String; let x: Double; var y = 0.0 }
    @State private var drops: [Drop] = []
    @State private var input = ""
    @State private var lives = 3
    @State private var score = 0
    @State private var over = false
    @State private var last = Date()
    @State private var spawn = 0.0
    @AppStorage("bestGame") private var best = 0
    private var level: Int { score / 10 + 1 }
    private let timer = Timer.publish(every: 1 / 30, on: .main, in: .common).autoconnect()
    var body: some View {
        VStack {
            HStack { Text("\(score)").font(.title2.weight(.semibold)).monospacedDigit(); Spacer(); Text("Уровень \(level)").foregroundStyle(.secondary); Spacer(); ForEach(0..<3, id: \.self) { Image(systemName: $0 < lives ? "heart.fill" : "heart").foregroundStyle(.red) }; Button("Стоп") { dismiss() }.padding(.leading) }
            GeometryReader { g in ForEach(drops) { d in Text(d.word).font(.title3.weight(d.word.hasPrefix(input) && !input.isEmpty ? .bold : .regular)).foregroundStyle(d.y > 0.75 ? .red : .primary).position(x: 60 + d.x * max(1, g.size.width - 120), y: d.y * g.size.height) }
                if over { VStack(spacing: 12) { Text("Игра окончена").font(.title2.bold()); Text("Слов: \(score). Рекорд: \(best)"); Button("Ещё раз") { drops = []; lives = 3; score = 0; over = false; input = ""; last = Date(); focus = true }.buttonStyle(.borderedProminent) }.frame(maxWidth: .infinity, maxHeight: .infinity) } }.clipped()
            TextField("Печатай слово", text: $input).font(.title3).textFieldStyle(.roundedBorder).autocorrectionDisabled().textInputAutocapitalization(.never).focused($focus).onChange(of: input) { s in
                let w = s.trimmingCharacters(in: .whitespaces).lowercased().replacingOccurrences(of: "ё", with: "е")
                if let i = drops.firstIndex(where: { $0.word.replacingOccurrences(of: "ё", with: "е") == w }) { drops.remove(at: i); score += 1; input = "" } else if s.hasSuffix(" ") { input = "" } }
        }.padding().onAppear { focus = true; last = Date() }.onReceive(timer) { now in
            let dt = min(0.1, now.timeIntervalSince(last)); last = now; guard !over else { return }
            for i in drops.indices { drops[i].y += dt * (0.07 + 0.012 * Double(level)) }
            let missed = drops.filter { $0.y >= 1 }.count; if missed > 0 { drops.removeAll { $0.y >= 1 }; lives -= missed; if lives <= 0 { lives = 0; over = true; best = max(best, score); drops = [] ; return } }
            spawn -= dt; if spawn <= 0 { spawn = max(0.8, 2.6 - 0.15 * Double(level)); if let w = words.randomElement(), !drops.contains(where: { $0.word == w }) { drops.append(Drop(word: w, x: .random(in: 0...1))) } }
        }
    }
}
