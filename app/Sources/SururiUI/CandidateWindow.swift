import AppKit
import SururiCore

extension StringProtocol {
    /// Shows where a line ends.
    var inOneLine: String { map { $0.isNewline ? " ⏎ " : String($0) }.joined() }
}

/// The window beside the text with suggestions, candidates or other ways to say it. It never takes the focus.
@MainActor
public final class CandidateWindow {
    /// While nothing is selected, only the first suggestions are shown.
    static let glance = 5
    static let page = 9
    private static let gap: CGFloat = 4

    /// Called with the number of the choice that was clicked.
    public var onPick: (Int) -> Void = { _ in }

    private let panel: NSPanel
    let view = CandidateView()
    private(set) lazy var ways: WaysView = {
        let ways = WaysView()
        ways.onPick = { [weak self] in self?.onPick($0) }
        return ways
    }()
    /// The one of them that is in the window.
    private var shown: RowsView
    private let ground: WindowGround
    private let speaker: Speaker
    /// What VoiceOver was told last.
    private var said: String?
    /// The number of the choice in the first row.
    private var first = 0
    /// Where the window is, seen from the text. It stays there until it closes.
    private var side: Side?
    /// How much larger it is drawn, as asked when it opens.
    private var scale: CGFloat = 1
    var askScale: () -> CGFloat = { TextSize.scale() }

    enum Side {
        case below, above
        /// Beside a vertical line.
        case left, right

        var isVertical: Bool { self == .left || self == .right }
    }

    public convenience init() { self.init(speaker: .voiceOver) }

    init(speaker: Speaker) {
        self.speaker = speaker
        shown = view
        ground = WindowGround(view, radius: CandidateView.Metrics.glassRadius)
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 150, height: 100), styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: true)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]

        // AppKit takes the bounds of the content view for its own.
        panel.contentView = ground
        view.onPick = { [weak self] row in
            guard let self else { return }
            onPick(first + row)
        }
    }

    /// Has macOS set up the glass before anybody waits for it: the first time takes much longer than all others.
    /// For that the window must be in order, so it is for a moment, empty and far from every screen.
    func prepare() {
        guard ground.material == .glass, !panel.isVisible else { return }
        let alpha = panel.alphaValue
        panel.alphaValue = 0
        panel.setFrameOrigin(NSPoint(x: -20_000, y: 0))
        panel.orderFrontRegardless()
        CATransaction.flush()
        panel.orderOut(nil)
        panel.alphaValue = alpha
    }

    /// Shows the choices next to `anchor`, the place of the text on the screen, or closes the window
    /// if there are none. `level` is the level of the window with the text.
    public func show(_ choices: Panel, at place: TextPlace, level: Int) {
        guard let (view, plain) = draw(choices) else { return hide() }
        let anchor = place.rect
        if view !== shown {
            // It is as good as another window.
            shown = view
            side = nil
            ground.show(view)
        }
        if side == nil {
            scale = askScale()
            ground.follow()
        }
        let size = NSSize(width: (plain.width * scale).rounded(.up), height: (plain.height * scale).rounded(.up))
        let screen = Self.index(of: anchor, among: NSScreen.screens.map(\.frame)).map { NSScreen.screens[$0] }
        let visible = (screen ?? .main)?.visibleFrame ?? anchor
        // An app that says only later where its text is may say then that it is vertical.
        let kept = side.flatMap { $0.isVertical == place.isVertical ? $0 : nil }
        let side = kept ?? Self.side(place, visible, height: view.tallest, scale: scale)
        self.side = side
        let frame = Self.frame(size, text: view.textStart * scale, anchor, visible, side)
        if panel.frame != frame {
            panel.setFrame(frame, display: false)
            panel.invalidateShadow()
        }
        ground.fit(plain)
        panel.level = Self.level(above: level)
        panel.orderFrontRegardless()
        if speaker.isOn() { announce(choices) }
    }

    /// Gives the choices to the view that draws them, which says what size it needs.
    private func draw(_ choices: Panel) -> (RowsView, NSSize)? {
        if case .ways(let all) = choices { return (ways, ways.show(all)) }
        guard let (content, first) = Self.content(choices) else { return nil }
        self.first = first
        return (view, view.show(content))
    }

    /// Says which choice is selected, if it is another one or stands elsewhere now.
    private func announce(_ choices: Panel) {
        let text = Self.spoken(choices)
        // While one of the ways is being heard, more of them come.
        let what = if case .ways(let ways) = choices, text != nil, !ways.isInVain { "\(ways.selected) \(ways.all[ways.selected].text)" } else { text }
        if let text, what != said { speaker.say(text) }
        said = what
    }

    /// The selected choice with its mark and its place among all, or nil if none is selected.
    static func spoken(_ choices: Panel) -> String? {
        let list: ChoiceList
        let selected: Int
        switch choices {
        case .suggestions(let all, let at?, _), .candidates(let all, let at):
            list = all
            selected = at
        case .ways(let ways):
            if ways.all.isEmpty { return ways.isInVain ? WaysView.inVain : nil }
            let way = ways.all[ways.selected]
            return Speaker.text(
                way.text, WaysView.title(way.kind), way.meaning, row: ways.selected, of: ways.all.count, isAll: ways.isComplete)
        case .suggestions(_, nil, _), .hidden:
            return nil
        }
        let choice = list[selected]
        return Speaker.text(choice.text, tag(choice)?.title, row: selected, of: list.count)
    }

    private static func tag(_ choice: Choice) -> CandidateView.Tag? {
        choice.isCorrection ? .correction : choice.isRegistered ? .registered : choice.isUsed ? .used : nil
    }

    /// Draws at once. Only for measuring.
    func display() { panel.displayIfNeeded() }

    public func hide() {
        side = nil
        said = nil
        if panel.isVisible { panel.orderOut(nil) }
    }

    /// What the window shows, and the number of the choice in its first row.
    static func content(_ choices: Panel) -> (CandidateView.Content, Int)? {
        let list: ChoiceList
        let selected: Int?
        var content = CandidateView.Content()
        switch choices {
        case .hidden, .ways:
            return nil
        case .suggestions(let all, let at, let next):
            list = all
            selected = at
            content.next = next
        case .candidates(let all, let at):
            list = all
            selected = at
            if all.count > page { content.footer = "\(at + 1) / \(all.count)" }
        }
        if list.isEmpty { return nil }
        let first = (selected ?? 0) / page * page
        for i in first..<min(first + (selected == nil ? glance : page), list.count) {
            let choice = list[i]
            // A line break in a text from the history or the user dictionary would leave the row.
            let text = choice.text.inOneLine
            // Until one is selected, a digit belongs to the text.
            content.rows.append(.init(number: selected == nil ? nil : i - first + 1, text: text, tag: tag(choice)))
        }
        content.selected = selected.map { $0 - first }
        return (content, first)
    }

    /// In front of menus too. An app may say that its window is at any level.
    static func level(above level: Int) -> NSWindow.Level {
        let highest = Int(CGWindowLevelForKey(.maximumWindow))
        return NSWindow.Level(max(min(level, highest - 1) + 1, NSWindow.Level.popUpMenu.rawValue))
    }

    /// Where the next lines come, below or on the left, and on the other side only if the largest window
    /// does not fit there, so that it does not jump when it grows.
    static func side(
        _ place: TextPlace, _ visible: NSRect, height: CGFloat = CandidateView.Metrics.page, scale: CGFloat = 1
    ) -> Side {
        let anchor = place.rect
        if place.isVertical {
            let left = anchor.minX - gap - visible.minX
            return left < CandidateView.Metrics.maxWidth * scale && visible.maxX - anchor.maxX > left ? .right : .left
        }
        let below = anchor.minY - gap - visible.minY
        return below < height * scale && visible.maxY - anchor.maxY > below ? .above : .below
    }

    /// The screen that the text is on. A place at the edge of one touches the next one too.
    static func index(of anchor: NSRect, among screens: [NSRect]) -> Int? {
        screens.firstIndex { $0.contains(NSPoint(x: anchor.midX, y: anchor.midY)) }
            ?? screens.firstIndex { $0.intersects(anchor.insetBy(dx: -1, dy: -1)) }
    }

    /// The texts, which start at `text` in the window, are right under the text that they are for, or beside
    /// its first character.
    static func frame(_ size: NSSize, text: CGFloat, _ anchor: NSRect, _ visible: NSRect, _ side: Side) -> NSRect {
        let x: CGFloat
        let y: CGFloat
        // The text may have come close to the edge since the side was chosen.
        switch side {
        case .below, .above:
            x = min(max(anchor.minX - text, visible.minX), visible.maxX - size.width)
            y = side == .above
                ? min(anchor.maxY + gap, visible.maxY - size.height) : max(anchor.minY - gap - size.height, visible.minY)
        case .left, .right:
            x = side == .right
                ? min(anchor.maxX + gap, visible.maxX - size.width) : max(anchor.minX - gap - size.width, visible.minX)
            y = max(min(anchor.maxY, visible.maxY) - size.height, visible.minY)
        }
        return NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }
}
