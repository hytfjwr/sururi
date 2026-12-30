import AppKit

/// The letters of the welcome. The large ones are heavy and close together.
enum WelcomeType {
    static func font(_ size: CGFloat, _ weight: Int) -> NSFont {
        NSFont(name: "HiraginoSans-W\(weight)", size: size) ?? .systemFont(ofSize: size, weight: weight > 5 ? .bold : .medium)
    }

    /// Without a `kern` the letters stand as in a field in which they are typed.
    static func text(_ string: String, _ font: NSFont, _ color: NSColor, line: CGFloat? = nil, kern: CGFloat? = 0, isCut: Bool = false) -> NSAttributedString {
        let style = NSMutableParagraphStyle()
        // What is too long loses its middle.
        if isCut { style.lineBreakMode = .byTruncatingMiddle }
        if let line {
            style.minimumLineHeight = line
            style.maximumLineHeight = line
        }
        var attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .paragraphStyle: style]
        attributes[.kern] = kern
        return NSAttributedString(string: string, attributes: attributes)
    }

    @MainActor static func label(
        _ string: String, _ size: CGFloat, _ weight: Int, _ color: NSColor, line: CGFloat? = nil, kern: CGFloat? = 0,
        isHeading: Bool = false, isCut: Bool = false
    ) -> NSTextField {
        let label = NSTextField(labelWithAttributedString: text(string, font(size, weight), color, line: line, kern: kern, isCut: isCut))
        label.maximumNumberOfLines = 0
        label.sizeToFit()
        // AppKit has no name for it, but VoiceOver goes from one to the next.
        if isHeading { label.setAccessibilityRole(NSAccessibility.Role(rawValue: "AXHeading")) }
        return label
    }
}

/// A part of a page that comes in by itself, a little after the one before it.
private struct Block {
    let view: NSView
    let place: NSPoint
    /// When it begins to come, and how far under its place.
    let start: Double, below: CGFloat
    /// When it began to go, if the page stays without it.
    var end: Double?
}

/// What stands on the ground: texts and buttons. What is between them lets clicks through.
class WelcomeSheet: NSView {
    let look: WelcomeLook
    let moves: Bool
    private var blocks: [Block] = []
    private var time = 0.0
    private var leaving: Double?

    init(_ look: WelcomeLook, moves: Bool, size: NSSize = WelcomeStage.size) {
        self.look = look
        self.moves = moves
        super.init(frame: NSRect(origin: .zero, size: size))
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }

    func add(_ view: NSView, _ x: CGFloat, _ y: CGFloat, after delay: Double, from below: CGFloat = 20) {
        view.setFrameOrigin(NSPoint(x: x, y: y))
        view.alphaValue = 0
        addSubview(view)
        blocks.append(Block(view: view, place: view.frame.origin, start: time + (moves ? delay : 0), below: below))
    }

    /// Lets one part go, while the others stay.
    func take(_ view: NSView) { if let i = blocks.firstIndex(where: { $0.view === view }) { blocks[i].end = blocks[i].end ?? time } }

    func leave() { leaving = leaving ?? 0 }
    var isGone: Bool { (leaving ?? 0) >= Self.out }
    var isSettled: Bool { leaving == nil && time > (blocks.map { $0.end ?? $0.start }.max() ?? 0) + Self.come }

    private static let come = 1.1
    private static let out = 0.45

    func advance(by seconds: Double) {
        guard !isSettled else { return }
        time += seconds
        leaving = leaving.map { $0 + seconds }
        let left = leaving.map { 1 - Ease.both($0 / Self.out) } ?? 1
        for block in blocks {
            let x = (time - block.start) / (moves ? Self.come : 0.5)
            let stays = block.end.map { 1 - Ease.both((time - $0) / Self.out) } ?? 1
            block.view.alphaValue = Ease.both(x * 1.15) * left * stays
            // From just below, so slowly at the end that nobody sees it stop.
            let below = moves ? pow(1 - min(max(x, 0), 1), 4) * block.below : 0
            block.view.setFrameOrigin(NSPoint(x: block.place.x, y: block.place.y + below - (moves ? (1 - left) * 6 : 0)))
            if stays == 0 { block.view.removeFromSuperview() }
        }
        blocks.removeAll { $0.view.superview == nil }
    }

    /// Everything where it ends up.
    func finish() { advance(by: 100) }

    /// A click or a return that comes just when the page turns was meant for the page before.
    private var isReady: Bool { leaving == nil && time > 0.6 }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isReady else { return nil }
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { isReady && super.performKeyEquivalent(with: event) }
}

/// The button of a page, round at its ends, or only its words.
final class WelcomeButton: NSButton {
    enum Kind { case plate, words, small }

    private let look: WelcomeLook
    private let kind: Kind
    private let onPress: () -> Void
    /// Only words, on the ground of the page.
    var isQuiet: Bool { kind != .plate }
    private var isOver = false { didSet { needsDisplay = true } }

    init(_ title: String, _ kind: Kind, _ look: WelcomeLook, _ onPress: @escaping () -> Void) {
        self.look = look
        self.kind = kind
        self.onPress = onPress
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        setButtonType(.momentaryChange)
        target = self
        action = #selector(press)
        focusRingType = .default
        let width = text(.black).size().width.rounded(.up)
        setFrameSize(kind == .plate ? NSSize(width: max(140, width + 52), height: 44) : NSSize(width: width + 20, height: kind == .small ? 28 : 44))
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    @objc private func press() { onPress() }

    /// Before it can be seen nobody means it.
    private var isThere: Bool { alphaValue > 0.5 }
    override func hitTest(_ point: NSPoint) -> NSView? { isThere ? super.hitTest(point) : nil }
    override func performKeyEquivalent(with event: NSEvent) -> Bool { isThere && super.performKeyEquivalent(with: event) }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { shape.fill() }

    private var shape: NSBezierPath {
        let rect = kind == .plate ? bounds : bounds.insetBy(dx: 0, dy: (bounds.height - 28) / 2)
        return NSBezierPath(roundedRect: rect, xRadius: rect.height / 2, yRadius: rect.height / 2)
    }

    private func text(_ color: NSColor) -> NSAttributedString {
        WelcomeType.text(title, WelcomeType.font(kind == .plate ? 15 : kind == .small ? 12 : 13.5, kind == .plate ? 6 : 5), color, kern: 0.2)
    }

    override func draw(_ dirtyRect: NSRect) {
        let color: NSColor
        if kind == .plate {
            look.plate.withAlphaComponent(isHighlighted ? 0.78 : isOver ? 0.90 : 1).setFill()
            shape.fill()
            color = look.onPlate
        } else {
            look.touch.setFill()
            bounds.fill()
            if isOver || isHighlighted {
                look.label.withAlphaComponent(isHighlighted ? 0.16 : 0.09).setFill()
                shape.fill()
            }
            color = isOver ? look.label : look.second
        }
        let text = text(color), size = text.size()
        text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
    }

    override func updateTrackingAreas() {
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways], owner: self))
        super.updateTrackingAreas()
    }
    override func mouseEntered(with event: NSEvent) { isOver = true }
    override func mouseExited(with event: NSEvent) { isOver = false }
}

/// Takes the clicks between the letters of what stands on it.
final class TouchView: NSView {
    private let look: WelcomeLook

    init(_ look: WelcomeLook, size: NSSize) {
        self.look = look
        super.init(frame: NSRect(origin: .zero, size: size))
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override func draw(_ dirtyRect: NSRect) {
        look.touch.setFill()
        bounds.fill()
    }
}

/// The name of a key, in the shape of one. It has an edge while it is the next to press, and lights up once it has
/// been pressed.
final class KeyName: NSView {
    private let look: WelcomeLook
    private let name: String
    private let symbol: String?
    var isWanted = false, isLit = false
    /// How far it has come to look so, from 0 to 1.
    private var edge = 0.0, light = 0.0

    init(_ name: String, symbol: String? = nil, _ look: WelcomeLook) {
        self.look = look
        self.name = name
        self.symbol = symbol
        super.init(frame: .zero)
        let width = symbol == nil ? text(.black).size().width.rounded(.up) + 20 : 30
        setFrameSize(NSSize(width: max(30, width), height: 28))
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityLabel(name)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }

    var isSettled: Bool { edge == (isWanted ? 1 : 0) && light == (isLit ? 1 : 0) }

    func advance(by seconds: Double) {
        guard !isSettled else { return }
        func step(_ value: Double, _ isOn: Bool) -> Double { min(max(value + (isOn ? 1 : -1) * seconds / 0.45, 0), 1) }
        (edge, light) = (step(edge, isWanted), step(light, isLit))
        needsDisplay = true
    }

    private func text(_ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: name, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: color])
    }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 8, yRadius: 8)
        WelcomeLook.color(look.isDark ? 0x2A191D : 0xFFFFFF).setFill()
        shape.fill()
        look.label.withAlphaComponent(look.isDark ? 0.26 : 0.18).setStroke()
        shape.stroke()
        let inner = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 7.5, yRadius: 7.5)
        inner.lineWidth = 2
        look.accent.withAlphaComponent(edge).setStroke()
        inner.stroke()
        look.accent.withAlphaComponent(light).setFill()
        shape.fill()
        let color = look.label.blended(withFraction: light, of: WelcomeLook.color(look.isDark ? 0x2A1217 : 0xFFF5EE)) ?? look.label
        if let symbol {
            let form = NSImage.SymbolConfiguration(pointSize: 14, weight: .medium).applying(.init(paletteColors: [color]))
            guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(form) else { return }
            image.draw(
                in: NSRect(x: (bounds.width - image.size.width) / 2, y: (bounds.height - image.size.height) / 2, width: image.size.width, height: image.size.height),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        } else {
            let text = text(color), size = text.size()
            text.draw(at: NSPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2))
        }
    }
}
