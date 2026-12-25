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
        let field = UITextField(), put = UIButton(type: .system); private weak var left: UIView?
        override func viewDidLoad() {
            super.viewDidLoad(); view.backgroundColor = UIColor(red: 0.2, green: 0.25, blue: 0.75, alpha: 1); field.backgroundColor = .black; field.textColor = .white; field.accessibilityIdentifier = "check"
            field.frame = CGRect(x: 20, y: 160, width: 300, height: 44); view.addSubview(field)
            let bar = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 1)); bar.backgroundColor = .clear; field.inputAccessoryView = bar
            put.setTitle("Подложить", for: .normal); put.tintColor = .white; put.frame = CGRect(x: 20, y: 220, width: 200, height: 44); put.addAction(UIAction { [weak self] _ in self?.leave() }, for: .touchUpInside); view.addSubview(put)
        }
        /// Сам сбой в симуляторе случается не всегда, поэтому кладём «забытые» клавиши туда же, где их оставляет iOS: в `_UIKBCompatInputView`, под чужую клавиатуру.
        private func leave() {
            var host: UIView?, spare: UIView?, tree = ""
            func go(_ v: UIView, _ n: Int) {
                let c = NSStringFromClass(type(of: v)); tree += "\(n):\(c) \(Int(v.frame.minY))+\(Int(v.frame.width))x\(Int(v.frame.height)); "
                if c.contains("CompatInputView") { host = v } else if c.contains("Remote"), !c.contains("Placeholder"), !(v is UIWindow), v.frame.height > 100 { spare = v.superview }
                v.subviews.forEach { go($0, n + 1) }
            }
            // Окно с панелью клавиатуры системное, в обычном списке окон его нет.
            let ask = NSSelectorFromString("allWindowsIncludingInternalWindows:onlyVisibleWindows:")
            if let m = class_getClassMethod(UIWindow.self, ask) {
                typealias Ask = @convention(c) (AnyClass, Selector, Bool, Bool) -> NSArray?
                for case let w as UIWindow in unsafeBitCast(method_getImplementation(m), to: Ask.self)(UIWindow.self, ask, true, false) ?? [] where w !== view.window { go(w, 0) }
            }
            host = host ?? spare; put.accessibilityValue = (host == nil ? "некуда: " : "есть: ") + tree
            guard let host else { return }
            let keys = UIView(frame: host.bounds), dark = traitCollection.userInterfaceStyle == .dark, w = host.bounds.width / 10, top = max(0, host.bounds.height - 340) + 30; keys.isUserInteractionEnabled = false
            for (r, row) in ["qwertyuiop", "asdfghjkl", "zxcvbnm"].enumerated() {
                for (i, c) in row.enumerated() {
                    let l = UILabel(frame: CGRect(x: (host.bounds.width - w * CGFloat(row.count)) / 2 + w * CGFloat(i) + 3, y: top + CGFloat(r) * 54, width: w - 6, height: 43))
                    l.text = String(c); l.textAlignment = .center; l.font = .systemFont(ofSize: 25); l.textColor = dark ? .white : .black; l.backgroundColor = UIColor.white.withAlphaComponent(dark ? 0.25 : 1); l.layer.cornerRadius = 8; l.clipsToBounds = true; keys.addSubview(l)
                }
            }
            host.insertSubview(keys, at: host.subviews.firstIndex { NSStringFromClass(type(of: $0)).contains("Remote") } ?? 0); left = keys
        }
        override func viewWillDisappear(_ a: Bool) { super.viewWillDisappear(a); left?.removeFromSuperview() }
        override func viewWillAppear(_ a: Bool) { super.viewWillAppear(a); field.becomeFirstResponder() }
    }
    func makeUIViewController(context: Context) -> Screen { Screen() }
    func updateUIViewController(_ c: Screen, context: Context) {}
}
#endif
