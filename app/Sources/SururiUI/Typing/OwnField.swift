import AppKit
import SururiCore

/// A text field in a window of Sururi's own. The system lets no input method type into its own process, so
/// the keys go to a `Typing` first and only then to the field. It writes Japanese whichever input source is
/// selected.
final class OwnField: NSTextView {
    /// Whether return begins a new line. Otherwise it is for `onEnter`.
    var hasLines = true
    /// Called after a return that commits nothing, if the field has only one line.
    var onEnter: () -> Void = {}
    /// Called when the text has changed, or what is shown inline.
    var onEdit: () -> Void = {}
    private var typing: Typing?
    private var watching: [any NSObjectProtocol] = []
    /// It owns the layout and the container. A view that is made with a container owns none of them.
    private var storage: NSTextStorage?

    convenience init(_ method: InputMethod, font: NSFont = .systemFont(ofSize: 14)) {
        let endless = CGFloat.greatestFiniteMagnitude
        let container = NSTextContainer(size: NSSize(width: 0, height: endless))
        let layout = NSLayoutManager()
        let storage = NSTextStorage()
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.widthTracksTextView = true
        self.init(frame: .zero, textContainer: container)
        self.storage = storage
        typing = Typing(method, Client(self), isRecorded: false)
        self.font = font
        maxSize = NSSize(width: endless, height: endless)
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        isVerticallyResizable = true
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
            typing?.commit()
            string = newValue
            setSelectedRange(NSRange(location: (newValue as NSString).length, length: 0))
        }
    }

    /// Finishes what is being typed.
    func commit() { typing?.commit() }

    // MARK: Keys

    /// Without one the system hands the keys to no input method, and the field still knows its commands.
    override var inputContext: NSTextInputContext? { nil }

    override func keyDown(with event: NSEvent) {
        if typing?.handle(event) == true { return }
        interpretKeyEvents([event])
    }

    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(insertNewline) where !hasLines: onEnter()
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
        guard !hasLines, let text = NSPasteboard.general.string(forType: .string) else { return super.pasteAsPlainText(sender) }
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ")
        insertText(line, replacementRange: Client.here)
    }

    override func didChangeText() {
        super.didChangeText()
        onEdit()
    }

    // MARK: The focus

    override func becomeFirstResponder() -> Bool {
        guard super.becomeFirstResponder() else { return false }
        if window?.isKeyWindow == true { typing?.activate() }
        return true
    }

    override func resignFirstResponder() -> Bool {
        leave()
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
        watch(NSWindow.didBecomeKeyNotification) { if $0.window?.firstResponder === $0 { $0.typing?.activate() } }
        watch(NSWindow.didResignKeyNotification) { $0.leave() }
        // The window of choices would stay where the text was.
        watch(NSWindow.willMoveNotification) { $0.typing?.hide() }
    }
}

extension OwnField {
    /// What the `Typing` of a field holds on to, which the field owns.
    private final class Client: TextClient {
        static let here = NSRange(location: NSNotFound, length: 0)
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
