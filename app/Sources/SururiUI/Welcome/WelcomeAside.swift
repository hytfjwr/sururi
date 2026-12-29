import AppKit

/// What is said in the corner of the screen while something else is in front: which button of macOS to press,
/// how to do it by hand, or how to go on later.
final class WelcomeAside: NSView {
    nonisolated static let size = NSSize(width: 340, height: 256)
    enum Side { case question, byHand, later }

    let loom: Loom?
    private let look: WelcomeLook
    private let moves: Bool
    private(set) var side: Side
    private var sheets: [WelcomeSheet] = []
    private var question: DrawnQuestion?
    private var time = 0.0
    private let onBack: () -> Void
    private let onOpen: () -> Void
    private let onClose: () -> Void

    init(
        _ side: Side, _ look: WelcomeLook, moves: Bool, painter: Painter?, onBack: @escaping () -> Void,
        onOpen: @escaping () -> Void, onClose: @escaping () -> Void
    ) {
        (self.side, self.look, self.moves, self.onBack, self.onOpen, self.onClose) = (side, look, moves, onBack, onOpen, onClose)
        loom = painter.map { Loom($0, look, moves: moves, figure: .under) }
        super.init(frame: NSRect(origin: .zero, size: Self.size))
        turn(to: side)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }

    private func turn(to side: Side) {
        self.side = side
        sheets.forEach { $0.leave() }
        let sheet = WelcomeSheet(look, moves: moves, size: Self.size)
        switch side {
        case .question: build(question: sheet)
        case .byHand: build(byHand: sheet)
        case .later: build(later: sheet)
        }
        sheets.append(sheet)
        addSubview(sheet)
        loom?.go(to: side == .question ? .allow : .under)
    }

    private func build(question sheet: WelcomeSheet) {
        sheet.add(WelcomeType.label("「許可」を押してください", 17, 6, look.label, isHeading: true), 16, 26, after: 0.3)
        let question = DrawnQuestion(look)
        self.question = question
        time = 0
        sheet.add(question, 24, 66, after: 0.4)
        let back = WelcomeButton("もどる", .small, look) { [weak self] in self?.onBack() }
        let help = WelcomeButton("出てこないときは", .small, look) { [weak self] in self?.turn(to: .byHand) }
        sheet.add(back, 14, 214, after: 0.7)
        sheet.add(help, back.frame.maxX, 214, after: 0.7)
        addClose(sheet, help)
    }

    private func build(byHand sheet: WelcomeSheet) {
        sheet.add(WelcomeType.label("自分で追加する", 17, 6, look.label, isHeading: true), 24, 26, after: 0.3)
        let steps = ["「入力ソース」の「編集…」を押す", "左下の「＋」を押す", "「日本語」の「するり」を選び、追加する"]
        for (i, step) in steps.enumerated() {
            sheet.add(WelcomeType.label("\(i + 1)", 13, 6, look.second), 24, 64 + CGFloat(i) * 27, after: 0.4 + Double(i) * 0.1)
            sheet.add(WelcomeType.label(step, 13, 4, look.label), 42, 64 + CGFloat(i) * 27, after: 0.4 + Double(i) * 0.1)
        }
        sheet.add(WelcomeType.label("一覧に出ないときは、\n一度ログアウトしてください。", 12, 4, look.second, line: 20), 42, 152, after: 0.7)
        let back = WelcomeButton("もどる", .small, look) { [weak self] in self?.onBack() }
        let open = WelcomeButton("システム設定を開く", .small, look) { [weak self] in self?.onOpen() }
        sheet.add(back, 14, 214, after: 0.8)
        sheet.add(open, back.frame.maxX, 214, after: 0.8)
        addClose(sheet, open)
    }

    private func build(later sheet: WelcomeSheet) {
        sheet.add(WelcomeType.label("つづきは、ここから", 17, 6, look.label, isHeading: true), 24, 122, after: 0.3)
        let button = WelcomeButton("つづける", .plate, look) { [weak self] in self?.onBack() }
        sheet.add(button, 24, 158, after: 0.45)
        sheet.add(WelcomeButton("とじる", .small, look) { [weak self] in self?.onClose() }, 14, 214, after: 0.6)
    }

    private func addClose(_ sheet: WelcomeSheet, _ before: NSView) {
        sheet.add(WelcomeButton("とじる", .small, look) { [weak self] in self?.onClose() }, before.frame.maxX, 214, after: 0.8)
    }

    @discardableResult func advance(by seconds: Double) -> Bool {
        time += seconds
        // The gap for the thread opens when the thread comes.
        question?.gap = moves ? Ease.both((time - 1.3) / 0.8) : 1
        loom?.advance(by: seconds)
        sheets.filter(\.isGone).forEach { $0.removeFromSuperview() }
        sheets.removeAll(where: \.isGone)
        let isBusy = !(loom?.isCalm ?? true) || time < 2.2 || sheets.contains { !$0.isSettled }
        sheets.forEach { $0.advance(by: seconds) }
        return isBusy
    }
}

/// The question of macOS, drawn small. The thread runs around the button to press.
private final class DrawnQuestion: NSView {
    private let look: WelcomeLook
    /// How far the gap is open through which the thread is seen.
    var gap = 0.0 { didSet { if gap != oldValue { needsDisplay = true } } }

    init(_ look: WelcomeLook) {
        self.look = look
        super.init(frame: NSRect(x: 0, y: 0, width: 292, height: 112))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("macOS の確認。右の「許可」を押す")
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let ring = Figure.allow.stroke
        let toHere = CGAffineTransform(translationX: -24, y: -66)
        let hole = ring.path.copy(strokingWithWidth: CGFloat(ring.brush) * 2 + 4, lineCap: .round, lineJoin: .round, miterLimit: 1, transform: toHere)
        let shape = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14)
        WelcomeLook.color(look.isDark ? 0x2B1A1F : 0xFFFFFF).setFill()
        shape.fill()
        look.label.withAlphaComponent(look.isDark ? 0.20 : 0.12).setStroke()
        shape.stroke()
        func text(_ string: String, _ size: CGFloat, _ weight: NSFont.Weight, _ color: NSColor, y: CGFloat, x: CGFloat? = nil) {
            let text = NSAttributedString(string: string, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
            text.draw(at: NSPoint(x: (x ?? bounds.midX) - text.size().width / 2, y: y - text.size().height / 2))
        }
        text("“Sururi”が“するり”を有効にすることを", 12, .medium, look.label, y: 24)
        text("許可しますか？", 12, .medium, look.label, y: 42)
        func button(_ title: String, _ x: CGFloat, _ ground: NSColor, _ ink: NSColor) {
            ground.setFill()
            NSBezierPath(roundedRect: NSRect(x: x - 56, y: 71, width: 112, height: 26), xRadius: 13, yRadius: 13).fill()
            text(title, 12, .medium, ink, y: 84, x: x)
        }
        button("許可しない", 74, look.label.withAlphaComponent(0.10), look.second)
        button("許可", CGFloat(Figure.button.x) - 24, look.label.withAlphaComponent(0.10), look.label)
        if let context = NSGraphicsContext.current?.cgContext {
            context.setBlendMode(.destinationOut)
            context.setFillColor(CGColor(gray: 0, alpha: gap))
            context.addPath(hole)
            context.fillPath()
        }
    }
}
