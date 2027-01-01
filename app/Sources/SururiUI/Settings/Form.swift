import AppKit

/// The quiet part at the top of a pane. It shows what comes of the settings and is not to be clicked.
class StageView: NSView {
    override var isFlipped: Bool { true }

    convenience init(height: CGFloat) {
        self.init(frame: .zero)
        heightAnchor.constraint(equalToConstant: height).isActive = true
    }

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .staticText }

    override func draw(_ dirtyRect: NSRect) {
        let palette = Palette.current
        palette.quiet.setFill()
        bounds.fill()
        palette.drawLine(0, bounds.width, y: bounds.maxY - 1)
        draw(palette)
    }

    func draw(_ palette: Palette) {}

    /// The name of what stands at the axis.
    func drawName(_ name: String, _ middle: CGFloat, _ palette: Palette) {
        let line = TextLine(name, Form.font, palette.label)
        line.draw(x: SettingsPane.nameEnd - line.width, baseline: TextLine.baseline(middle, Form.font))
    }
}

/// The rows below it.
@MainActor
enum Form {
    static let font = NSFont.systemFont(ofSize: 13)
    static let smallFont = NSFont.systemFont(ofSize: 12)
    private static let row: CGFloat = 44

    /// The name on the left of the axis, the controls on the right of it. The first is named after it.
    static func row(_ title: String, _ controls: NSView...) -> NSView {
        let row = NSView()
        let label = NSTextField(labelWithString: title)
        label.font = font
        let right = NSStackView(views: controls)
        right.spacing = 10
        controls.first?.setAccessibilityLabel(title)
        for view in [label, right] {
            view.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(view)
            view.centerYAnchor.constraint(equalTo: row.centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: Self.row),
            label.trailingAnchor.constraint(equalTo: row.leadingAnchor, constant: SettingsPane.nameEnd),
            right.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: SettingsPane.axis),
        ])
        return row
    }

    static func space(_ height: CGFloat) -> NSView {
        let view = NSView()
        view.heightAnchor.constraint(equalToConstant: height).isActive = true
        return view
    }

    /// A small text in the second colour.
    static func note(_ text: String, width: CGFloat) -> NSTextField {
        let label = NSTextField(wrappingLabelWithString: text)
        label.isSelectable = false
        label.font = smallFont
        label.textColor = Palette.dynamic { $0.secondOnBack }
        label.preferredMaxLayoutWidth = width
        return label
    }
}

/// Two ways to have it, side by side. Each shows what comes of it, with the word for it.
final class Tiles: NSStackView {
    enum Sample: Equatable {
        case text(String)
        /// A space, which has no picture: a flat bracket as wide as it.
        case space(isFull: Bool)
        case none
    }

    /// Called with the number of the one that was clicked, if it was not chosen before.
    var onChoose: (Int) -> Void = { _ in }
    private(set) var tiles: [Tile] = []

    var selected: Int { tiles.firstIndex { $0.isOn } ?? 0 }
    var isEnabled = true {
        didSet {
            for tile in tiles { tile.isEnabled = isEnabled }
            alphaValue = isEnabled ? 1 : 0.4
        }
    }

    convenience init(_ first: (Sample, String), _ second: (Sample, String)) {
        self.init(frame: .zero)
        spacing = 10
        for (i, (sample, word)) in [first, second].enumerated() {
            let tile = Tile(sample, word)
            tile.onClick = { [weak self] in self?.choose(i) }
            tile.onArrow = { [weak self] in self?.choose(1 - i, focuses: true) }
            tiles.append(tile)
            addArrangedSubview(tile)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.radioGroup)
    }

    func show(_ selected: Int) {
        for (i, tile) in tiles.enumerated() { tile.isOn = i == selected }
    }

    private func choose(_ i: Int, focuses: Bool = false) {
        if focuses { window?.makeFirstResponder(tiles[i]) }
        guard i != selected else { return }
        show(i)
        onChoose(i)
    }
}

final class Tile: NSButton {
    private static let size = NSSize(width: 164, height: 34)
    private static let radius: CGFloat = 8
    private static let sampleFont = NSFont.systemFont(ofSize: 16)
    private static let chosenSampleFont = NSFont.systemFont(ofSize: 16, weight: .semibold)
    private static let chosenFont = NSFont.systemFont(ofSize: 13, weight: .semibold)

    var onClick: () -> Void = {}
    var onArrow: () -> Void = {}
    private var sample = Tiles.Sample.none
    var isOn = false { didSet { if isOn != oldValue { needsDisplay = true } } }

    convenience init(_ sample: Tiles.Sample, _ word: String) {
        self.init(frame: NSRect(origin: .zero, size: Self.size))
        self.sample = sample
        title = word
        setButtonType(.momentaryChange)
        isBordered = false
        target = self
        action = #selector(clicked)
    }

    @objc private func clicked() { onClick() }

    override var intrinsicContentSize: NSSize { Self.size }
    override var isFlipped: Bool { true }

    override func keyDown(with event: NSEvent) {
        switch event.specialKey {
        case .leftArrow, .rightArrow, .upArrow, .downArrow: onArrow()
        default: super.keyDown(with: event)
        }
    }

    override func accessibilityRole() -> NSAccessibility.Role? { .radioButton }
    override func accessibilityValue() -> Any? { isOn ? 1 : 0 }

    private var shape: NSBezierPath { NSBezierPath(roundedRect: bounds, xRadius: Self.radius, yRadius: Self.radius) }
    override var focusRingMaskBounds: NSRect { bounds }
    override func drawFocusRingMask() { shape.fill() }

    override func draw(_ dirtyRect: NSRect) {
        let palette = Palette.current
        (isOn ? palette.tint : palette.quiet).setFill()
        shape.fill()
        if isHighlighted {
            palette.line.setFill()
            shape.fill()
        }
        let width: CGFloat = isOn ? 2 : 1
        let edge = NSBezierPath(
            roundedRect: bounds.insetBy(dx: width / 2, dy: width / 2), xRadius: Self.radius - width / 2, yRadius: Self.radius - width / 2)
        edge.lineWidth = width
        (isOn ? palette.head : palette.line).setStroke()
        edge.stroke()

        let middle = bounds.midY
        if isOn { palette.drawSymbol("checkmark", 11, palette.accent, right: 22, middle: middle, weight: .bold) }
        let color = isOn ? palette.label : palette.second
        var x: CGFloat = 30
        switch sample {
        case .text(let text):
            let font = isOn ? Self.chosenSampleFont : Self.sampleFont
            let line = TextLine(text, font, color)
            line.draw(x: x, baseline: TextLine.baseline(middle, font))
            x = max(x + 26, x + line.width + 8)
        case .space(let isFull):
            palette.drawSpace(x: x + 1, width: isFull ? 16 : 8, bottom: middle + 6, color)
            x += 26
        case .none:
            let font = isOn ? Self.chosenFont : Form.font
            return TextLine(title, font, color).draw(x: x, baseline: TextLine.baseline(middle, font))
        }
        TextLine(title, Form.smallFont, color).draw(x: x, baseline: TextLine.baseline(middle, Form.smallFont))
    }
}
