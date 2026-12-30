import AppKit

/// A window of the welcome without anything of a window: no edge, no title, no shadow. Its app stays in the
/// background, and it takes no key before it is clicked.
final class WelcomePanel: NSPanel {
    /// From the back to the front. Each has a level of its own, because the system brings a window that is clicked
    /// before all the others of its level.
    enum Depth: Int { case soft = 1, light, page }

    private let depth: Depth
    var onEscape: () -> Void = {}
    /// Says whether a click or a key was only to hurry.
    var onTouch: () -> Bool = { false }
    /// Called with every key before it goes where it belongs.
    var onKey: (NSEvent) -> Void = { _ in }
    var onGoBack: () -> Void = {}
    var onGoOn: () -> Void = {}

    init(_ view: NSView, _ look: WelcomeLook, _ depth: Depth) {
        self.depth = depth
        super.init(contentRect: view.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        title = "するりへようこそ"
        appearance = NSAppearance(named: look.isDark ? .darkAqua : .aqua)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        // Over the Dock and under the menu bar.
        level = NSWindow.Level(Int(CGWindowLevelForKey(.dockWindow)) + depth.rawValue)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
        contentView = view
    }

    override var canBecomeKey: Bool { depth == .page }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    override func sendEvent(_ event: NSEvent) {
        let isKey = event.type == .keyDown && event.keyCode != 53 && !event.modifierFlags.contains(.command)
        if event.type == .leftMouseDown || isKey, onTouch() { return }
        if event.type == .keyDown { onKey(event) }
        super.sendEvent(event)
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 123: onGoBack()
        case 124: onGoOn()
        // Without a beep if there is no button for it yet.
        case 36, 76: _ = performKeyEquivalent(with: event)
        default: super.keyDown(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, event.charactersIgnoringModifiers == "w" {
            onEscape()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { onEscape() }
    override func performClose(_ sender: Any?) { onEscape() }
}

/// Shows a page as large as its window, whatever size the page was made in.
final class Enlarged: NSView {
    let page: NSView

    init(_ page: NSView) {
        self.page = page
        super.init(frame: page.frame)
        addSubview(page)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        setBoundsSize(page.frame.size)
    }
}
