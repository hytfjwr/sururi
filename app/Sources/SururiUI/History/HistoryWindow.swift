import AppKit
import SururiCore
import SururiStore

/// The window that finds a sentence in the history and hands it over to be pasted. It floats in the
/// middle of the screen.
@MainActor
public final class HistoryWindow {
    /// How far below the top of the screen it is, as a part of the height.
    private static let drop: CGFloat = 0.22
    private static let page = 9

    /// Called with the sentence to paste, after the window has closed.
    public var onPaste: (String) -> Void = { _ in }
    /// Called after the window has closed, in every case, before `onPaste`.
    public var onClose: () -> Void = {}

    let model: HistoryModel
    let view = HistoryView()
    let panel: HistoryPanel
    private let ground: WindowGround
    private let pasteboard: NSPasteboard
    private let speaker: Speaker
    /// What VoiceOver was told last: the note at the bottom, and the row or why there is none.
    private var said: (note: String?, row: String?)
    /// Between opening and closing.
    private(set) var isOpen = false

    public convenience init(_ store: HistoryStore, _ dictionary: DictionaryFile) {
        self.init(store, dictionary, pasteboard: .general)
    }

    init(_ store: HistoryStore, _ dictionary: DictionaryFile, pasteboard: NSPasteboard, speaker: Speaker = .voiceOver) {
        model = HistoryModel(store, dictionary)
        self.pasteboard = pasteboard
        self.speaker = speaker
        ground = WindowGround(view, radius: HistoryView.radius)
        panel = HistoryPanel(
            contentRect: NSRect(origin: .zero, size: HistoryView.size), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]

        panel.contentView = ground

        panel.onKey = { [weak self] in self?.key($0) }
        panel.onShortcut = { [weak self] in self?.shortcut($0) ?? false }
        panel.onResignKey = { [weak self] in self?.hide() }
        view.list.onClick = { [weak self] row, count in self?.click(row, count: count) }
        view.list.onScroll = { [weak self] in self?.model.reached($0) }
        model.onChange = { [weak self] in self?.update(scrolls: $0) }
    }

    public var isVisible: Bool { panel.isVisible }

    /// Opens with an empty query.
    public func show() {
        open()
        if let visible = NSScreen.main?.visibleFrame {
            panel.setFrame(Self.frame(visible, scale: TextSize.scale()), display: false)
            ground.fit(HistoryView.size)
        }
        view.queryLine.startBlinking()
        panel.displayIfNeeded()
        panel.orderFrontRegardless()
        panel.makeKey()
        panel.invalidateShadow()
    }

    /// Everything of showing except the window on the screen.
    func open() {
        isOpen = true
        model.open()
    }

    public func hide() {
        guard isOpen else { return }
        // First, because taking the window off the screen makes it resign the keys and come here.
        isOpen = false
        view.queryLine.stopBlinking()
        model.close()
        said = (nil, nil)
        panel.orderOut(nil)
        onClose()
    }

    /// `scale` is how much larger it is drawn, as far as the screen has room.
    static func frame(_ visible: NSRect, scale: CGFloat = 1) -> NSRect {
        let plain = HistoryView.size
        let scale = max(1, min(scale, visible.width * 0.95 / plain.width, visible.height * 0.95 / plain.height))
        let size = NSSize(width: (plain.width * scale).rounded(), height: (plain.height * scale).rounded())
        let top = visible.maxY - visible.height * drop
        return NSRect(x: (visible.midX - size.width / 2).rounded(), y: max(visible.minY, (top - size.height).rounded()),
                      width: size.width, height: size.height)
    }

    private func update(scrolls: Bool) {
        let line = model.query.line
        view.queryLine.content = .init(shown: line.text, cursor: line.cursor, query: model.query.query)
        view.message = model.message
        view.detail.content = model.selected.map { .init(text: $0.text, date: view.list.date($0)) }
        view.footer.content = switch model.footer {
        case _ where model.message != nil: .empty
        case .hints: .results(model.count)
        case .incomplete: .incomplete
        case .asking: .asking
        case .failed: .failed
        }
        view.list.show(model.sentences, revision: model.revision, selection: model.selection, scrolls: scrolls)
        if isOpen, speaker.isOn() { announce() }
    }

    /// Says what is new: the question or the trouble at the bottom, and the selected sentence.
    private func announce() {
        let footer = view.footer.content
        let note = footer.note.map { footer == .asking ? $0 + " " + footer.keys : $0 }
        let row = model.message.map { [$0.title, $0 == .unreadable ? $0.detail : nil].compactMap { $0 }.joined(separator: "。") }
            ?? model.selected.map {
            Speaker.text(
                $0.text, view.list.date($0).spoken, row: model.selection ?? 0, of: model.sentences.count, isAll: model.isComplete)
        }
        let news = [note == said.note ? nil : note, row == said.row ? nil : row].compactMap { $0 }
        if !news.isEmpty { speaker.say(news.joined(separator: "、")) }
        said = (note, row)
    }

    // MARK: Keys and mouse

    func key(_ event: NSEvent) {
        var press = KeyPress(event)
        if press?.control == true { press = press?.alias }
        // A held return must not answer, or paste, by itself.
        let isEnter = press?.key == .enter && !event.isARepeat
        if model.isAsking {
            if isEnter { model.confirmDelete() } else { model.dismiss() }
            return
        }
        model.dismiss()
        guard let press else { return }
        switch press.key {
        case .up: model.move(by: -1)
        case .down: model.move(by: 1)
        case .pageUp: model.move(by: -Self.page)
        case .pageDown: model.move(by: Self.page)
        case .character(let c): model.edit { $0.type(c) }
        case .space: model.edit { $0.space() }
        case .backspace: model.edit { $0.backspace() }
        case .delete: model.edit { $0.delete() }
        case .left: model.edit { $0.left() }
        case .right: model.edit { $0.right() }
        case .home: model.edit { $0.home() }
        case .end: model.edit { $0.end() }
        case .enter: if isEnter { model.whenAnswered { [weak self] in self?.paste() } }
        case .escape: hide()
        default: break
        }
    }

    /// Every key with command is taken, so that none beeps.
    func shortcut(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.modifierFlags.contains(.command) else { return false }
        if model.isAsking {
            model.dismiss()
            return true
        }
        model.dismiss()
        guard event.modifierFlags.intersection([.option, .control, .shift]).isEmpty else { return true }
        switch event.keyCode {
        case 126: model.select(0)
        case 125: model.select(model.sentences.count - 1)
        case 51: model.whenAnswered { [weak self] in self?.model.askToDelete() }
        default:
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "c": model.whenAnswered { [weak self] in self?.copy() }
            case "v": if let text = pasteboard.string(forType: .string) { model.edit { $0.paste(text) } }
            case "w": hide()
            default: break
            }
        }
        return true
    }

    func click(_ row: Int, count: Int) {
        model.select(row)
        if count == 2 { paste() }
    }

    private func copy() {
        guard let text = model.selected?.text else { return }
        // Not for the other devices of the person, to which macOS would pass it on.
        pasteboard.prepareForNewContents(with: .currentHostOnly)
        pasteboard.setString(text, forType: .string)
    }

    private func paste() {
        guard let text = model.selected?.text else { return }
        hide()
        onPaste(text)
    }
}
