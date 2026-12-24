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
        super.viewWillAppear(a); brain.hasNetwork = hasFullAccess; brain.needsGlobe = needsInputModeSwitchKey; brain.closePanel(); brain.reload(); traits(); field(); brain.contextChanged(external: true); resize()
    }
    override func viewDidAppear(_ a: Bool) {
        super.viewDidAppear(a); resize(); traits(); brain.contextChanged(external: true); brain.watchClipboard(true)
        // Система придерживает касания у краёв экрана, из-за этого «й», «ф» и «х» срабатывали с задержкой.
        view.window?.gestureRecognizers?.forEach { $0.delaysTouchesBegan = false }
    }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { [.left, .right, .bottom] }
    override func viewWillDisappear(_ a: Bool) { super.viewWillDisappear(a); brain.watchClipboard(false); brain.keys.cancel(); brain.leave(); brain.persist(wait: true); brain.sound.stop() }
    override func viewWillLayoutSubviews() { super.viewWillLayoutSubviews(); resize() }
    override func viewSafeAreaInsetsDidChange() { super.viewSafeAreaInsetsDidChange(); resize() }
    private func content(_ w: CGFloat) -> CGFloat {
        let low = traitCollection.verticalSizeClass == .compact; if brain?.compact != low { brain?.compact = low; brain?.setNeedsLayout() }
        return Brain.height(width: w, compact: low) + (brain?.extra ?? 0)
    }
    #if DEBUG
    private var geometry = ""   // для сквозного теста: где система разместила клавиатуру
    #endif
    private func resize() {
        guard view.bounds.width > 0 else { return }
        let h = content(view.bounds.width), full = h + view.safeAreaInsets.bottom
        if body.constant != h { body.constant = h }
        if tall.constant != full { tall.constant = full }
        #if DEBUG
        let g = "KLAVA-GEOM вид \(view.bounds.size) отступы \(view.safeAreaInsets) окно \(view.window?.bounds.size ?? .zero) в окне \(view.convert(view.bounds, to: nil)) клавиши \(brain.frame)"
        if g != geometry { geometry = g; NSLog("%@", g) }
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
