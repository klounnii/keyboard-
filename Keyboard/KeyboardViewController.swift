import UIKit
import KlavaCore

final class RootInput: UIInputView, UIInputViewAudioFeedback { var enableInputClicksWhenVisible: Bool { true } }

final class KeyboardViewController: UIInputViewController, TextTarget {
    private var brain: Brain!
    private var height: NSLayoutConstraint!, own = 0

    override func loadView() { view = RootInput(frame: .zero, inputViewStyle: .keyboard); inputView = view as? UIInputView; inputView?.allowsSelfSizing = true }
    override func viewDidLoad() {
        super.viewDidLoad()
        brain = Brain(); brain.target = self; brain.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(brain)
        height = view.heightAnchor.constraint(equalToConstant: 261); height.priority = .init(999)
        NSLayoutConstraint.activate([brain.leadingAnchor.constraint(equalTo: view.leadingAnchor), brain.trailingAnchor.constraint(equalTo: view.trailingAnchor), brain.topAnchor.constraint(equalTo: view.topAnchor), brain.bottomAnchor.constraint(equalTo: view.bottomAnchor), height])
        brain.onSystemKeyboards = { [weak self] in self?.advanceToNextInputMode() }
    }
    override func viewWillAppear(_ a: Bool) { super.viewWillAppear(a); brain.hasNetwork = hasFullAccess; brain.needsGlobe = needsInputModeSwitchKey; brain.reload(); traits(); brain.contextChanged(external: true); resize() }
    override func viewDidAppear(_ a: Bool) { super.viewDidAppear(a); resize(); traits(); brain.contextChanged(external: true) }
    override func viewWillDisappear(_ a: Bool) { super.viewWillDisappear(a); brain.keys.cancel(); brain.persist(); brain.sound.stop() }
    override func viewWillLayoutSubviews() { super.viewWillLayoutSubviews(); resize() }
    private func resize() {
        let w = view.bounds.width; guard w > 0 else { return }
        let h = Brain.stripHeight + KeyboardView.height(width: w, compact: traitCollection.verticalSizeClass == .compact)
        if height.constant != h { height.constant = h }
    }
    override func traitCollectionDidChange(_ p: UITraitCollection?) { super.traitCollectionDidChange(p); traits() }

    private func traits() {
        let p = textDocumentProxy
        brain.systemDark = p.keyboardAppearance == .dark || traitCollection.userInterfaceStyle == .dark
        let address = [.URL, .emailAddress, .webSearch, .asciiCapable, .numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad].contains(p.keyboardType ?? .default)
        brain.raw = p.autocorrectionType == .no || (address && p.keyboardType != .webSearch) || p.isSecureTextEntry == true
        brain.capitalization = address ? .none : p.autocapitalizationType ?? .sentences
        if [.URL, .emailAddress].contains(p.keyboardType ?? .default) { brain.keys.lang = .en }
        if [.numberPad, .decimalPad, .phonePad, .asciiCapableNumberPad, .numbersAndPunctuation].contains(p.keyboardType ?? .default) { brain.keys.page = .numbers }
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
    func insert(_ s: String) { stamp = CACurrentMediaTime(); textDocumentProxy.insertText(s); seen = before }
    func deleteBackward() { stamp = CACurrentMediaTime(); textDocumentProxy.deleteBackward(); seen = before }
    func move(_ n: Int) { stamp = CACurrentMediaTime(); textDocumentProxy.adjustTextPosition(byCharacterOffset: n); seen = before }
}
