import AppKit
import SururiEngine
import SururiStore

/// Registers a word or a text, or changes one. It is a sheet of the settings, and a window of its own when it
/// is opened from the menu.
final class WordEditor: NSViewController {
    private static let width: CGFloat = 452
    /// As in the settings: the names end at the first, and everything else starts at the second.
    private static let nameEnd: CGFloat = 78
    private static let axis: CGFloat = 92
    private static let margin: CGFloat = 22

    private let words: WordStore
    /// What is changed, or nil for something new.
    private let old: UserWord?
    let reading: OwnField
    let text: OwnField
    let kind = Tiles((.none, "単語"), (.none, "定型文"))
    let note = Form.note("", width: width - axis - margin)
    let confirm = Button("登録")
    let cancel = Button("キャンセル")
    /// Called with what has been registered.
    var onDone: (UserWord) -> Void = { _ in }
    /// The person has said what it is, so nothing is guessed any more.
    private var isKindChosen: Bool

    init(_ method: InputMethod, changing old: UserWord? = nil, text start: String = "") {
        words = method.words
        self.old = old
        reading = OwnField(method, .reading, hasLines: false)
        text = OwnField(method)
        isKindChosen = old != nil
        super.init(nibName: nil, bundle: nil)
        title = "単語を登録"
        reading.text = old?.reading ?? ""
        text.text = old?.text ?? start
        if old != nil { confirm.title = "変更" }
        kind.show(old?.kind == .text ? 1 : 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The window that registers `text`.
    static func window(_ method: InputMethod, _ text: String) -> PreferenceWindow {
        let window = PreferenceWindow(contentViewController: WordEditor(method, text: text))
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        return window
    }

    override func loadView() {
        for field in [reading, text] {
            field.onEdit = { [weak self] in self?.update() }
            field.onEnter = { [weak self] in self?.finish() }
        }
        kind.onChoose = { [weak self] _ in
            self?.isKindChosen = true
            self?.update()
        }
        confirm.keyEquivalent = "\r"
        confirm.onClick = { [weak self] in self?.finish() }
        cancel.keyEquivalent = "\u{1b}"
        cancel.onClick = { [weak self] in self?.close() }

        let root = Root()
        root.onCommandReturn = { [weak self] in self?.finish() }
        view = root
        let first = FieldBox("よみ", reading), second = FieldBox("ことば", text, lines: 4)
        let buttons = NSStackView(views: [cancel, confirm])
        buttons.spacing = 10
        kind.setAccessibilityLabel("種類")
        let rows: [(String, NSView, above: CGFloat)] = [("よみ", first, 22), ("ことば", second, 12), ("種類", kind, 12)]
        var last: NSView?
        for (name, control, above) in rows {
            let label = NSTextField(labelWithString: name)
            label.font = Form.font
            place(label)
            place(control)
            NSLayoutConstraint.activate([
                control.topAnchor.constraint(equalTo: last?.bottomAnchor ?? view.topAnchor, constant: above),
                control.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.axis),
                label.trailingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.nameEnd),
                // On the line of the first row of text.
                label.centerYAnchor.constraint(equalTo: control.topAnchor, constant: control === kind ? 17 : first.intrinsicContentSize.height / 2),
            ])
            if control !== kind { control.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Self.margin).isActive = true }
            last = control
        }
        place(note)
        place(buttons)
        NSLayoutConstraint.activate([
            view.widthAnchor.constraint(equalToConstant: Self.width),
            note.topAnchor.constraint(equalTo: kind.bottomAnchor, constant: 9),
            note.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: Self.axis),
            note.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -Self.margin),
            buttons.topAnchor.constraint(equalTo: note.bottomAnchor, constant: 18),
            buttons.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -Self.margin),
            buttons.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -20),
        ])
        let order: [NSView] = [reading, text] + kind.tiles + [cancel, confirm]
        for (view, next) in zip(order, order.dropFirst() + [reading]) { view.nextKeyView = next }
        update()
    }

    private func place(_ part: NSView) {
        part.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(part)
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        view.window?.initialFirstResponder = reading
        view.window?.makeFirstResponder(reading)
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        // An update must be able to end the process.
        view.window?.preventsApplicationTerminationWhenModal = false
    }

    // MARK: What is in it

    /// Why something cannot be registered.
    enum Problem: Equatable {
        /// Something is still missing, which needs no words.
        case empty
        case reading, lines, long, full
        /// The file with the words cannot be read, which the settings tell more about.
        case closed

        var note: String? {
            switch self {
            case .empty: nil
            case .reading: "よみは、ひらがなか英数字で入れてください。"
            case .lines: "改行のあるものは、定型文にしてください。"
            case .long: "長すぎて登録できません。"
            case .full: "登録できる数を超えています。使わないものを消してください。"
            case .closed: "辞書を読み書きできません。設定を確かめてください。"
            }
        }
    }

    private var chosen: UserWord.Kind { kind.selected == 0 ? .word : .text }

    /// What the fields say, with what is still being typed.
    var word: UserWord {
        UserWord(
            reading: UserWord.normalized(reading.string) ?? "", text: trimmed(UserWord.cleaned(text.string)), kind: chosen,
            time: InputMethod.now)
    }

    /// Blanks around a word come from selecting it. In a text they may be meant.
    private func trimmed(_ text: String) -> String {
        chosen == .word || text.allSatisfy(\.isWhitespace) ? text.trimmingCharacters(in: .whitespacesAndNewlines) : text
    }

    var problem: Problem? {
        let word = word
        if !words.isLoaded { return .closed }
        if word.reading.isEmpty { return reading.string.allSatisfy(\.isWhitespace) ? .empty : isTooLong(reading.string) ? .long : .reading }
        if word.text.isEmpty { return .empty }
        if word.kind == .word && word.text.contains(where: \.isNewline) { return .lines }
        if !word.isValid { return .long }
        if old == nil && words.words.count >= WordStore.maxCount { return .full }
        return nil
    }

    /// Whether the beginning alone would do.
    private func isTooLong(_ reading: String) -> Bool {
        reading.count > UserWord.maxReading && UserWord.normalized(String(reading.prefix(UserWord.maxReading / 2))) != nil
    }

    func update() {
        if !isKindChosen {
            let text = text.string.trimmingCharacters(in: .whitespacesAndNewlines)
            kind.show(text.isEmpty || WordRules.kind(reading: word.reading, text: text) == .word ? 0 : 1)
        }
        // For a word return is the end of it. For a text it begins a line.
        text.endsWithReturn = chosen == .word
        let problem = problem
        confirm.isEnabled = problem == nil
        let trouble = problem?.note
        note.stringValue = trouble ?? (chosen == .word ? "文の途中でも、このことばに変換します。" : "よみだけを打ったときに、候補に出します。改行も入れられます。")
        note.textColor = Palette.dynamic { trouble == nil ? $0.secondOnBack : $0.correction }
    }

    /// Registers what is there and closes, or goes to what is missing.
    func finish() {
        reading.commit()
        text.commit()
        update()
        let word = word
        guard problem == nil, words.put(word, replacing: old) else {
            view.window?.makeFirstResponder(word.reading.isEmpty ? reading : text)
            return
        }
        close()
        onDone(word)
    }

    private func close() {
        if let presenting = presentingViewController { presenting.dismiss(self) } else { view.window?.close() }
    }

    /// Takes ⌘ with return, which is the end of a text too.
    private final class Root: NSView {
        var onCommandReturn: () -> Void = {}

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            let isReturn = event.keyCode == 36 || event.keyCode == 76
            guard isReturn, event.modifierFlags.contains(.command) else { return super.performKeyEquivalent(with: event) }
            onCommandReturn()
            return true
        }
    }
}
