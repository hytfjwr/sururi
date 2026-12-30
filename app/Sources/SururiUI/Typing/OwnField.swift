import AppKit
import SururiCore

/// A text field in a window of Sururi's own. The system lets no input method type into its own process, so
/// the keys go to a `Typing` first and only then to the field. It writes Japanese whichever input source is
/// selected.
final class OwnField: NSTextView {
    /// Whether return is for `onEnter` once there is nothing to commit. Otherwise it begins a line.
    var endsWithReturn = false
    var onEnter: () -> Void = {}
    /// Called when the text has changed, or what is shown inline.
    var onEdit: () -> Void = {}
    /// Called when keys begin or cease to come here.
    var onFocus: () -> Void = {}
    private var use = Typing.Use.own
    private var hasLines = true
    private var typing: Typing?
    private var watching: [any NSObjectProtocol] = []
    /// It owns the layout and the container. A view that is made with a container owns none of them.
    private var storage: NSTextStorage?

    convenience init(_ method: InputMethod, _ use: Typing.Use = .own, hasLines: Bool = true, font: NSFont = .systemFont(ofSize: 14)) {
        let endless = CGFloat.greatestFiniteMagnitude
        let container = NSTextContainer(size: NSSize(width: hasLines ? 0 : endless, height: endless))
        let layout = NSLayoutManager()
        let storage = NSTextStorage()
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        // A single line goes on to the right, and the view with it.
        container.widthTracksTextView = hasLines
        self.init(frame: .zero, textContainer: container)
        self.storage = storage
        self.use = use
        self.hasLines = hasLines
        endsWithReturn = !hasLines
        typing = Typing(method, Client(self), use)
        self.font = font
        maxSize = NSSize(width: endless, height: endless)
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        isVerticallyResizable = true
        isHorizontallyResizable = !hasLines
        autoresizingMask = [.width]
        // Nothing but what is typed or pasted.
        isAutomaticDataDetectionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticLinkDetectionEnabled = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticSpellingCorrectionEnabled = false
        isAutomaticTextCompletionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isContinuousSpellCheckingEnabled = false
        isGrammarCheckingEnabled = false
        usesFindPanel = false
        inlinePredictionType = .no
        writingToolsBehavior = .none
    }

    /// The text without what is shown inline.
    var text: String {
        get {
            let range = markedRange()
            return range.location == NSNotFound ? string : (string as NSString).replacingCharacters(in: range, with: "")
        }
        set {
            typing?.startOver()
            string = newValue
            setSelectedRange(NSRange(location: (newValue as NSString).length, length: 0))
        }
    }

    /// Finishes what is being typed.
    func commit() { typing?.commit() }

    /// Takes all of the text away, as if the person had done it.
    func clear() {
        typing?.startOver()
        insertText("", replacementRange: NSRange(location: 0, length: (string as NSString).length))
    }

    /// Lets a practice remember what these keys write, and nothing else if it is `alone`.
    func remember(_ keys: String, alone: Bool) { typing?.remember(keys, alone: alone) }

    /// Told of every key that is not a command of the field, and of what came of it.
    var onKey: ((KeyPress.Key, Reply) -> Void)? {
        get { typing?.onKey }
        set { typing?.onKey = newValue }
    }

    // MARK: Keys

    /// Without one the system hands the keys to no input method, and the field still knows its commands.
    override var inputContext: NSTextInputContext? { nil }

    override func keyDown(with event: NSEvent) {
        if use == .reading {
            switch KeyPress(event)?.key {
            // There is none in a reading, and nothing to convert.
            case .space: return
            // Nor is there a choice to go to.
            case .tab: commit()
            default: break
            }
        }
        if typing?.handle(event) == true { return }
        interpretKeyEvents([event])
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(insertNewline) where endsWithReturn: onEnter()
        case #selector(insertNewlineIgnoringFieldEditor), #selector(insertLineBreak), #selector(insertParagraphSeparator):
            if hasLines { super.doCommand(by: #selector(insertNewline)) }
        // Between fields, as in every other form.
        case #selector(insertTab): window?.selectNextKeyView(nil)
        case #selector(insertBacktab): window?.selectPreviousKeyView(nil)
        // Closes the window or the sheet.
        case #selector(cancelOperation): nextResponder?.tryToPerform(selector, with: nil)
        default: super.doCommand(by: selector)
        }
    }

    /// There is no menu to do these.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard window?.firstResponder === self, flags.contains(.command) else { return super.performKeyEquivalent(with: event) }
        let action: () -> Void
        switch (event.charactersIgnoringModifiers?.lowercased(), flags) {
        case ("x", .command): action = { self.cut(nil) }
        case ("c", .command): action = { self.copy(nil) }
        case ("v", .command): action = { self.pasteAsPlainText(nil) }
        case ("a", .command): action = { self.selectAll(nil) }
        case ("z", .command): action = { self.undoManager?.undo() }
        case ("z", [.command, .shift]): action = { self.undoManager?.redo() }
        default: return super.performKeyEquivalent(with: event)
        }
        commit()
        action()
        return true
    }

    override func mouseDown(with event: NSEvent) {
        commit()
        super.mouseDown(with: event)
    }

    /// The usual menu can send the text to other programs and to the network.
    override func menu(for event: NSEvent) -> NSMenu? {
        commit()
        let menu = NSMenu()
        menu.addItem(withTitle: "カット", action: #selector(cut), keyEquivalent: "")
        menu.addItem(withTitle: "コピー", action: #selector(copy(_:)), keyEquivalent: "")
        menu.addItem(withTitle: "ペースト", action: #selector(pasteAsPlainText), keyEquivalent: "")
        return menu
    }

    override func pasteAsPlainText(_ sender: Any?) {
        guard let text = NSPasteboard.general.string(forType: .string) else { return }
        take(text)
    }

    /// Puts in what comes from elsewhere.
    func take(_ text: String) {
        let line = hasLines ? text : text.split(whereSeparator: \.isNewline).joined(separator: " ")
        insertText(line, replacementRange: selectedRange())
    }

    override func didChangeText() {
        super.didChangeText()
        onEdit()
    }

    // MARK: The focus

    /// Whether the keys come here.
    var hasFocus: Bool { window?.isKeyWindow == true && window?.firstResponder === self }

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if window?.isKeyWindow == true { typing?.activate() }
        // The window says so only after this.
        DispatchQueue.main.async { [weak self] in self?.onFocus() }
        return true
    }

    override func resignFirstResponder() -> Bool {
        leave()
        DispatchQueue.main.async { [weak self] in self?.onFocus() }
        return super.resignFirstResponder()
    }

    private func leave() {
        if typing?.isActive == true { typing?.deactivate() } else { typing?.commit() }
    }

    override func viewWillMove(toWindow new: NSWindow?) {
        super.viewWillMove(toWindow: new)
        leave()
        watching.forEach(NotificationCenter.default.removeObserver)
        watching = []
        guard let new else { return }
        func watch(_ name: Notification.Name, _ body: @escaping @MainActor (OwnField) -> Void) {
            watching.append(NotificationCenter.default.addObserver(forName: name, object: new, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { if let self { body(self) } }
            })
        }
        watch(NSWindow.didBecomeKeyNotification) {
            if $0.window?.firstResponder === $0 { $0.typing?.activate() }
            $0.onFocus()
        }
        watch(NSWindow.didResignKeyNotification) {
            $0.leave()
            $0.onFocus()
        }
        // The window of choices would stay where the text was.
        watch(NSWindow.willMoveNotification) { $0.typing?.hide() }
    }
}

extension OwnField {
    /// What the `Typing` of a field holds on to, which the field owns.
    private final class Client: TextClient {
        private static let here = NSRange(location: NSNotFound, length: 0)
        private weak var field: OwnField?

        init(_ field: OwnField) { self.field = field }

        func insert(_ text: String) { field?.insertText(text, replacementRange: Self.here) }

        func mark(_ marked: Marked) {
            let cursor = NSRange(location: marked.cursor, length: 0)
            field?.setMarkedText(marked.attributed, selectedRange: cursor, replacementRange: Self.here)
        }

        func place(at index: Int) -> TextPlace? {
            guard let field, case let marked = field.markedRange(), marked.location != NSNotFound, index < marked.length
            else { return nil }
            let character = NSRange(location: marked.location + index, length: 1)
            return TextPlace(field.firstRect(forCharacterRange: character, actualRange: nil))
        }

        var level: Int { field?.window?.level.rawValue ?? 0 }
        var app: String? { Bundle.main.bundleIdentifier }
        /// The mode is that of this field alone.
        func select(_ mode: InputMode) {}
    }
}
