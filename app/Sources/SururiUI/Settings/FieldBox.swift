import AppKit

/// A field for typing with an edge around it, which is thick while the keys go there.
final class FieldBox: NSView {
    private static let radius: CGFloat = 7
    private static let inset = NSSize(width: 6, height: 6)

    let field: OwnField
    private let height: CGFloat

    /// `lines` is how many of them can be seen.
    init(_ title: String, _ field: OwnField, lines: Int = 1) {
        self.field = field
        let font = field.font ?? Form.font
        let line = (field.layoutManager ?? NSLayoutManager()).defaultLineHeight(for: font)
        height = (line * CGFloat(lines) + Self.inset.height * 2).rounded(.up)
        super.init(frame: .zero)
        field.setAccessibilityLabel(title)
        field.textContainerInset = Self.inset
        field.drawsBackground = false
        field.textColor = Palette.dynamic { $0.label }
        field.insertionPointColor = Palette.dynamic { $0.head }
        field.onFocus = { [weak self] in self?.needsDisplay = true }

        let scroll = NSScrollView()
        scroll.documentView = field
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = lines > 1
        scroll.autohidesScrollers = true
        scroll.verticalScrollElasticity = lines > 1 ? .automatic : .none
        scroll.horizontalScrollElasticity = .none
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: height) }
    override var isFlipped: Bool { true }

    override func mouseDown(with event: NSEvent) { window?.makeFirstResponder(field) }

    override func draw(_ dirtyRect: NSRect) {
        let palette = Palette.current
        let width: CGFloat = field.hasFocus ? 2 : 1
        let edge = NSBezierPath(
            roundedRect: bounds.insetBy(dx: width / 2, dy: width / 2), xRadius: Self.radius - width / 2, yRadius: Self.radius - width / 2)
        palette.back.setFill()
        edge.fill()
        edge.lineWidth = width
        (field.hasFocus ? palette.head : palette.line).setStroke()
        edge.stroke()
    }
}
