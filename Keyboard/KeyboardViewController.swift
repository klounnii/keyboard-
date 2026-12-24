import UIKit
import KlavaCore

final class RootInput: UIInputView, UIInputViewAudioFeedback { var enableInputClicksWhenVisible: Bool { true } }

final class KeyboardViewController: UIInputViewController, TextTarget {
    private var brain: Brain!
    private var tall: NSLayoutConstraint!, body: NSLayoutConstraint!   // высота окна клавиатуры и самих клавиш с полоской

    override func loadView() { view = RootInput(frame: .zero, inputViewStyle: .keyboard); inputView = view as? UIInputView; inputView?.allowsSelfSizing = true }
    override func viewDidLoad() {
        super.viewDidLoad(); Store.watchExceptions()
        brain = Brain(); brain.target = self; brain.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(brain)
        // Высота верна с первого кадра. Клавиши прижаты к нижнему безопасному краю и не растягиваются, пока окно открывается,
        // поэтому не уезжают под системные кнопки глобуса и микрофона.
        let h = content(UIScreen.main.bounds.width), safe = view.safeAreaLayoutGuide
        tall = view.heightAnchor.constraint(equalToConstant: h); tall.priority = .init(999); body = brain.heightAnchor.constraint(equalToConstant: h)
        NSLayoutConstraint.activate([brain.leadingAnchor.constraint(equalTo: safe.leadingAnchor), brain.trailingAnchor.constraint(equalTo: safe.trailingAnchor), brain.bottomAnchor.constraint(equalTo: safe.bottomAnchor), body, tall])
        brain.onResize = { [weak self] in self?.resize() }
        brain.onSystemKeyboards = { [weak self] in self?.advanceToNextInputMode() }
    }
    override func viewWillAppear(_ a: Bool) {
        super.viewWillAppear(a); opening = true; brain.hasNetwork = hasFullAccess; brain.needsGlobe = needsInputModeSwitchKey; brain.closePanel(); brain.reload(); traits(); field(); brain.contextChanged(external: true); resize()
    }
    override func viewDidAppear(_ a: Bool) {
        super.viewDidAppear(a); defer { appeared() }; resize(); traits(); brain.contextChanged(external: true); brain.watchClipboard(true)
        // Система придерживает касания у краёв экрана, из-за этого «й», «ф» и «х» срабатывали с задержкой.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
    }
    private func appeared() {
        #if DEBUG && canImport(os)
        watchFrames(); probe("открыта"); for t in [0.3, 1.5] { DispatchQueue.main.asyncAfter(deadline: .now() + t) { [weak self] in self?.probe("через \(t)") } }
        #endif
    }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { [.left, .right, .bottom] }
    override func viewWillDisappear(_ a: Bool) { super.viewWillDisappear(a); UserDefaults.standard.set(Double(tall.constant), forKey: "past"); brain.watchClipboard(false); brain.keys.cancel(); brain.leave(); brain.persist(wait: true); brain.sound.stop() }
    override func viewWillLayoutSubviews() { super.viewWillLayoutSubviews(); guess(); resize() }
    /// Пока клавиатура открывается, окно сначала во весь экран, потом один раз принимает начальную высоту. По ней и узнаём, есть ли над нами стекло.
    private var opening = false
    private func guess() {
        guard opening, view.window != nil, view.bounds.width > 0, view.bounds.height > 0, view.bounds.height < UIScreen.main.bounds.height - 1 else { return }; opening = false
        brain.bare = Brain.isBare(first: view.bounds.height, width: view.bounds.width, compact: traitCollection.verticalSizeClass == .compact, past: UserDefaults.standard.double(forKey: "past"))
        #if DEBUG && canImport(os)
        Store.probe("вид начальная высота \(view.bounds.height), прошлая \(UserDefaults.standard.double(forKey: "past")), без стекла \(brain.bare)")
        #endif
    }
    override func viewSafeAreaInsetsDidChange() { super.viewSafeAreaInsetsDidChange(); resize() }
    private func content(_ w: CGFloat) -> CGFloat {
        let low = traitCollection.verticalSizeClass == .compact; if brain?.compact != low { brain?.compact = low; brain?.setNeedsLayout() }
        return Brain.height(width: w, compact: low) + (brain?.bare == true ? Brain.glass(width: w, compact: low) : 0) + (brain?.extra ?? 0)
    }
    #if DEBUG && canImport(os)
    /// Для сквозного теста: где система разместила клавиатуру и чем отличаются случаи с пустой полосой над ней и без.
    private var geometry = "", watching = false
    private func probe(_ why: String) {
        guard let w = view.window else { return }; var g = "вид \(view.bounds.size) отступы \(view.safeAreaInsets.top) \(view.safeAreaInsets.bottom) окно \(w.frame) экран \(w.screen.bounds) на экране \(view.convert(view.bounds, to: w.screen.coordinateSpace)) клавиши \(brain.frame.minY) \(brain.frame.height) поля \(view.directionalLayoutMargins.top) \(w.safeAreaInsets.top) \(w.safeAreaInsets.bottom) направляющая \(view.keyboardLayoutGuide.layoutFrame) сцена \(w.windowScene?.coordinateSpace.bounds ?? .zero) \(w.windowScene?.interfaceOrientation.rawValue ?? 0)"
        var v: UIView? = view.superview; while let x = v { g += " < \(type(of: x)) \(x.frame)"; v = x.superview }
        var c: UIViewController? = parent; while let x = c { g += " ^ \(type(of: x)) \(x.view.frame) \(x.additionalSafeAreaInsets.top)"; c = x.parent }
        if g != geometry || why != "место" { geometry = g; Store.probe("[\(why)] " + g) }
    }
    private func watchFrames() {
        guard !watching else { return }; watching = true
        for n in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidShowNotification, UIResponder.keyboardWillChangeFrameNotification, UIResponder.keyboardDidChangeFrameNotification, UIResponder.keyboardWillHideNotification] {
            NotificationCenter.default.addObserver(forName: n, object: nil, queue: .main) { x in Store.probe("[\(n.rawValue)] \(x.userInfo?[UIResponder.keyboardFrameBeginUserInfoKey] ?? "-") \(x.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] ?? "-") \(x.userInfo?.keys.map { "\($0)" }.sorted().joined(separator: ",") ?? "")") }
        }
    }
    #endif
    private func resize() {
        guard view.bounds.width > 0 else { return }
        let h = content(view.bounds.width), full = h + view.safeAreaInsets.bottom
        if body.constant != h { body.constant = h }
        if tall.constant != full { tall.constant = full }
        #if DEBUG && canImport(os)
        probe("место")
        #endif
    }
    override func traitCollectionDidChange(_ p: UITraitCollection?) { super.traitCollectionDidChange(p); if brain != nil { traits(); resize() } }

    /// Один раз при открытии: язык и страница под тип поля. Дальше их меняет сам человек.
    private func field() {
        let t = textDocumentProxy.keyboardType ?? .default
        if [.URL, .emailAddress].contains(t) { brain.keys.lang = .en }
        brain.keys.page = [.numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad, .numbersAndPunctuation].contains(t) ? .numbers : .letters
    }
    private func traits() {
        let p = textDocumentProxy
        brain.systemDark = p.keyboardAppearance == .dark || traitCollection.userInterfaceStyle == .dark
        let address = [.URL, .emailAddress, .webSearch, .asciiCapable, .numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad].contains(p.keyboardType ?? .default)
        brain.raw = p.autocorrectionType == .no || (address && p.keyboardType != .webSearch) || p.isSecureTextEntry == true
        brain.capitalization = address ? .none : p.autocapitalizationType ?? .sentences
        let t: (String, Bool)
        switch p.returnKeyType ?? .default {
        case .go: t = ("Перейти", true); case .search, .google, .yahoo: t = ("Найти", true); case .send: t = ("Отправить", true); case .done: t = ("Готово", true)
        case .next: t = ("Далее", false); case .join: t = ("Войти", true); case .route: t = ("Маршрут", true); case .continue: t = ("Дальше", false); default: t = ("ввод", false)
        }
        brain.keys.enterTitle = t.0; brain.keys.enterBlue = t.1
    }

    // MARK: поле
    override func textDidChange(_ t: UITextInput?) { super.textDidChange(t); traits()
        if CACurrentMediaTime() - stamp > 0.25 { brain.contextChanged(external: true); return }
        // Приложение могло очистить поле сразу после «Отправить»: перепроверяем чуть позже.
        check?.cancel(); let w = DispatchWorkItem { [weak self] in guard let self, self.before != self.seen else { return }; self.seen = self.before; self.brain.contextChanged(external: true) }
        check = w; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: w)
    }
    private var check: DispatchWorkItem?, seen = ""
    private var stamp: TimeInterval = 0
    var before: String { textDocumentProxy.documentContextBeforeInput ?? "" }
    var after: String { textDocumentProxy.documentContextAfterInput ?? "" }
    var selected: String? { textDocumentProxy.selectedText }
    func insert(_ s: String) { textDocumentProxy.insertText(s); mine() }
    func deleteBackward() { textDocumentProxy.deleteBackward(); mine() }
    func move(_ n: Int) { textDocumentProxy.adjustTextPosition(byCharacterOffset: n); mine() }
    private var marking = false
    /// Это изменение наше. Текст запоминаем один раз после всех правок, а не на каждый стёртый символ.
    private func mine() {
        stamp = CACurrentMediaTime(); guard !marking else { return }; marking = true
        DispatchQueue.main.async { [weak self] in guard let self else { return }; self.marking = false; self.seen = self.before }
    }
}
