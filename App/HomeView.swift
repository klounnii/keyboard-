import SwiftUI
import Charts
import KlavaCore

struct HomeView: View {
    @EnvironmentObject var m: Model
    @State private var text = ""
    @FocusState private var focus: Bool
    var body: some View {
        NavigationStack {
            Form {
                if !m.enabled {
                    Section { 
                        Label("Настройки → Клавиатуры → включи «Клава»", systemImage: "1.circle.fill")
                        Label("Там же включи «Полный доступ»: он нужен для звука, вибрации, статистики и переводчика", systemImage: "2.circle.fill")
                        Label("В любом поле зажми глобус и выбери «Клава»", systemImage: "3.circle.fill")
                        Text("Если открылась главная страница настроек: Основные → Клавиатура → Клавиатуры → Новая клавиатура → «Клава»").font(.footnote).foregroundStyle(.secondary)
                        Button("Открыть настройки") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                    } header: { Text("Как включить") }
                }
                Section { TextField("Напиши: привет какдела", text: $text, axis: .vertical).lineLimit(2...5).focused($focus) } header: { Text("Попробовать") } footer: { Text("Свайп по пробелу меняет язык, долгое нажатие двигает курсор. Быстрые настройки: зажми 123.") }
                Section {
                    LazyVGrid(columns: [GridItem(), GridItem()], spacing: 16) {
                        let t = m.stats.total
                        Stat(value: "\(t.fixes)", title: "Исправлено"); Stat(value: "\(t.saved)", title: "Сэкономлено нажатий")
                        Stat(value: "\(t.hints)", title: "Принято подсказок"); Stat(value: "\(m.stats.accuracy)%", title: "Исправлений не отменено")
                    }.padding(.vertical, 6)
                } header: { Text("Статистика") } footer: { if !Store.linked { Text("Приложение подписано без общей папки, поэтому статистика и настройки отсюда до клавиатуры не доходят. Меняй их в самой клавиатуре: зажми клавишу 123.") } }
                Section("Исправлений в день") {
                    Chart(week, id: \.0) { d in BarMark(x: .value("День", d.0, unit: .day), y: .value("Исправления", d.1)).cornerRadius(4) }
                        .chartXAxis { AxisMarks(values: .stride(by: .day)) { _ in AxisValueLabel(format: .dateTime.weekday(.abbreviated), centered: true) } }.frame(height: 150).padding(.vertical, 6)
                }
            }
            #if DEBUG
            .toolbar { NavigationLink("Проверка полей") { FieldCheck() } }
            #endif
            .navigationTitle("Клава").onAppear { if let i = CommandLine.arguments.firstIndex(of: "-try") { text = CommandLine.arguments.dropFirst(i + 1).first ?? ""; focus = true } }
        }
    }
    private var week: [(Date, Int)] {
        (0..<7).reversed().map { let d = Calendar.current.startOfDay(for: Date().addingTimeInterval(Double(-$0) * 86400)); return (d, m.stats.days[Stats.key(d)]?.fixes ?? 0) }
    }
}
struct Stat: View {
    let value: String, title: String
    var body: some View { VStack(alignment: .leading, spacing: 2) { Text(value).font(.title.weight(.semibold)).monospacedDigit(); Text(title).font(.footnote).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, alignment: .leading) }
}

#if DEBUG
/// Для сквозного теста: поле с полоской над клавиатурой, которое само берёт фокус. Только в таком iOS забывает под чужой клавиатурой клавиши родной.
private struct FieldCheck: UIViewControllerRepresentable {
    final class Screen: UIViewController {
        let field = UITextField()
        override func viewDidLoad() {
            super.viewDidLoad(); view.backgroundColor = UIColor(red: 0.2, green: 0.25, blue: 0.75, alpha: 1); field.backgroundColor = .black; field.textColor = .white; field.accessibilityIdentifier = "check"
            field.frame = CGRect(x: 20, y: 160, width: 300, height: 44); view.addSubview(field)
            let bar = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 1)); bar.backgroundColor = .clear; field.inputAccessoryView = bar
        }
        override func viewWillAppear(_ a: Bool) { super.viewWillAppear(a); field.becomeFirstResponder() }
    }
    func makeUIViewController(context: Context) -> Screen { Screen() }
    func updateUIViewController(_ c: Screen, context: Context) {}
}
#endif
