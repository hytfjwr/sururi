import AppKit
import SururiCore

/// The window beside the text with suggestions or candidates. It never takes the focus.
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
    private let speaker: Speaker
    /// What VoiceOver was told last.
    private var said: String?
    /// The number of the choice in the first row.
    private var first = 0
    /// Where the window is, seen from the text. It stays there until it closes.
    private var side: Side?

    enum Side {
        case below, above
        /// Beside a vertical line.
        case left, right

        var isVertical: Bool { self == .left || self == .right }
    }

    public convenience init() { self.init(speaker: .voiceOver) }

    init(speaker: Speaker) {
        self.speaker = speaker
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

        let background = NSVisualEffectView()
        background.material = .menu
        background.state = .active
        background.maskImage = Self.mask(CandidateView.Metrics.radius)
        view.autoresizingMask = [.width, .height]
        view.frame = background.bounds
        background.addSubview(view)
        panel.contentView = background
        view.onPick = { [weak self] row in
            guard let self else { return }
            onPick(first + row)
        }
    }

    /// Shows the choices next to `anchor`, the place of the text on the screen, or closes the window
    /// if there are none. `level` is the level of the window with the text.
    public func show(_ choices: Panel, at place: TextPlace, level: Int) {
        guard let (content, first) = Self.content(choices) else { return hide() }
        let anchor = place.rect
        self.first = first
        let size = view.show(content)
        let screen = Self.index(of: anchor, among: NSScreen.screens.map(\.frame)).map { NSScreen.screens[$0] }
        let visible = (screen ?? .main)?.visibleFrame ?? anchor
        // An app that says only later where its text is may say then that it is vertical.
        let kept = side.flatMap { $0.isVertical == place.isVertical ? $0 : nil }
        let side = kept ?? Self.side(place, visible)
        self.side = side
        let frame = Self.frame(size, anchor, visible, side)
        if panel.frame != frame {
            panel.setFrame(frame, display: false)
            panel.invalidateShadow()
        }
        panel.level = NSWindow.Level(max(level + 1, NSWindow.Level.popUpMenu.rawValue))
        panel.orderFrontRegardless()
        if speaker.isOn() { announce(choices) }
    }

    /// Says which choice is selected, if it is another one or stands elsewhere now.
    private func announce(_ choices: Panel) {
        let text = Self.spoken(choices)
        if let text, text != said { speaker.say(text) }
        said = text
    }

    /// The selected choice with its mark and its place among all, or nil if none is selected.
    static func spoken(_ choices: Panel) -> String? {
        let list: ChoiceList
        let selected: Int
        switch choices {
        case .suggestions(let all, let at?, _), .candidates(let all, let at):
            list = all
            selected = at
        case .suggestions(_, nil, _), .hidden:
            return nil
        }
        let choice = list[selected]
        return Speaker.text(choice.text, tag(choice)?.title, row: selected, of: list.count)
    }

    private static func tag(_ choice: Choice) -> CandidateView.Tag? {
        choice.isCorrection ? .correction : choice.isUsed ? .used : nil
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
        case .hidden:
            return nil
        case .suggestions(let all, let at, _):
            list = all
            selected = at
        case .candidates(let all, let at):
            list = all
            selected = at
            if all.count > page { content.footer = "\(at + 1) / \(all.count)" }
        }
        if list.isEmpty { return nil }
        let first = (selected ?? 0) / page * page
        for i in first..<min(first + (selected == nil ? glance : page), list.count) {
            let choice = list[i]
            // A line break in a text from the history would leave the row.
            let text = choice.text.replacingOccurrences(of: "\n", with: " ")
            // Until one is selected, a digit belongs to the text.
            content.rows.append(.init(number: selected == nil ? nil : i - first + 1, text: text, tag: tag(choice)))
        }
        content.selected = selected.map { $0 - first }
        return (content, first)
    }

    /// Where the next lines come, below or on the left, and on the other side only if the largest window
    /// does not fit there, so that it does not jump when it grows.
    static func side(_ place: TextPlace, _ visible: NSRect) -> Side {
        let anchor = place.rect
        if place.isVertical {
            let left = anchor.minX - gap - visible.minX
            return left < CandidateView.Metrics.maxWidth && visible.maxX - anchor.maxX > left ? .right : .left
        }
        let below = anchor.minY - gap - visible.minY
        return below < CandidateView.Metrics.page && visible.maxY - anchor.maxY > below ? .above : .below
    }

    /// The screen that the text is on. A place at the edge of one touches the next one too.
    static func index(of anchor: NSRect, among screens: [NSRect]) -> Int? {
        screens.firstIndex { $0.contains(NSPoint(x: anchor.midX, y: anchor.midY)) }
            ?? screens.firstIndex { $0.intersects(anchor.insetBy(dx: -1, dy: -1)) }
    }

    /// The texts start right under the text that they are for, or beside its first character.
    static func frame(_ size: NSSize, _ anchor: NSRect, _ visible: NSRect, _ side: Side) -> NSRect {
        let x: CGFloat
        let y: CGFloat
        // The text may have come close to the edge since the side was chosen.
        switch side {
        case .below, .above:
            x = min(max(anchor.minX - CandidateView.Metrics.text, visible.minX), visible.maxX - size.width)
            y = side == .above
                ? min(anchor.maxY + gap, visible.maxY - size.height) : max(anchor.minY - gap - size.height, visible.minY)
        case .left, .right:
            x = side == .right
                ? min(anchor.maxX + gap, visible.maxX - size.width) : max(anchor.minX - gap - size.width, visible.minX)
            y = max(min(anchor.maxY, visible.maxY) - size.height, visible.minY)
        }
        return NSRect(x: x.rounded(), y: y.rounded(), width: size.width, height: size.height)
    }

    static func mask(_ radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}
