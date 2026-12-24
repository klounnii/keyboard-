import SwiftUI
import MetricKit
import KlavaCore

@main struct KlavaApp: App {
    @StateObject private var model = Model()
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup { RootView().environmentObject(model).preferredColorScheme(model.settings.theme == .system ? nil : model.settings.theme == .dark ? .dark : .light).onChange(of: phase) { if $0 == .active { model.reload() } } }
    }
}

final class Model: ObservableObject {
    @Published var settings = Store.settings() { didSet { if settings != oldValue { Store.save(settings); sound.configure(settings) } } }
    @Published var stats = Store.load("stats", Stats())
    @Published var runs: [Run] = Store.load("runs", [])
    @Published var misses: [String: Int] = Store.load("misses", [:])
    let sound = SoundEngine()
    lazy var words: [String] = {
        guard let l = Store.dictionary(.ru) else { return ["привет", "как", "дела", "сегодня", "хорошо"] }
        return (0..<l.count).filter { l.zipf($0) > 4.9 && !l.flags($0).contains(.proper) && !l.flags($0).contains(.weak) }.map { l.word($0, yo: true) }.filter { $0.count > 1 && $0.count < 11 }
    }()
    init() { sound.configure(settings); Store.watchExceptions(); CrashReports.shared.start() }
    func reload() { let s = Store.settings(); if s.modified > settings.modified { settings = s }; stats = Store.load("stats", Stats()) }
    var enabled: Bool { (UserDefaults.standard.array(forKey: "AppleKeyboards") as? [String] ?? []).contains { $0.hasPrefix((Bundle.main.bundleIdentifier ?? "com.klava.keys") + ".") } }
    var rating: Int { runs.isEmpty ? 0 : runs.suffix(10).map(\.score).reduce(0, +) / min(10, runs.count) }
    func add(_ r: Run, misses m: [String: Int]) { runs.append(r); runs = Array(runs.suffix(200)); misses.merge(m, uniquingKeysWith: +); Store.save(runs, "runs"); Store.save(misses, "misses") }
}

/// iOS сама присылает приложению описание его прошлых сбоев. Храним последнее на телефоне, чтобы можно было отправить.
final class CrashReports: NSObject, MXMetricManagerSubscriber {
    static let shared = CrashReports()
    func start() { MXMetricManager.shared.add(self) }
    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        guard let c = payloads.flatMap({ $0.crashDiagnostics ?? [] }).last, let t = String(data: c.jsonRepresentation(), encoding: .utf8) else { return }
        DispatchQueue.main.async { Store.crash = t }
    }
}

struct Run: Codable, Identifiable {
    var date = Date(), wpm = 0, accuracy = 0, cpm = 0, evenness = 0, right = 0, wrong = 0, speeds: [Int] = []
    var id: Date { date }
    var score: Int { Int(Double(wpm) * 20 * pow(Double(accuracy) / 100, 2)) }
    static func level(_ s: Int) -> String { s < 400 ? "Новичок" : s < 800 ? "Ученик" : s < 1200 ? "Печатник" : s < 1700 ? "Мастер" : "Гроссмейстер" }
}

struct RootView: View {
    @State var tab = 0
    var body: some View {
        TabView(selection: $tab) {
            HomeView().tabItem { Label("Главная", systemImage: "house") }.tag(0)
            TrainView().tabItem { Label("Тренировка", systemImage: "keyboard") }.tag(1)
            TextSettings().tabItem { Label("Текст", systemImage: "textformat") }.tag(2)
            SoundSettings().tabItem { Label("Звуки", systemImage: "speaker.wave.2") }.tag(3)
            MoreSettings().tabItem { Label("Настройки", systemImage: "gearshape") }.tag(4)
        }
    }
}
