import AppKit

/// What is said in the corner of the screen while something else is in front: how to add Sururi in the system
/// settings, or how to go on later.
final class WelcomeAside: NSView {
    nonisolated static let size = NSSize(width: 340, height: 256)
    enum Side { case adding, later }

    let loom: Loom?
    private let look: WelcomeLook
    private let moves: Bool
    private(set) var side: Side
    private var sheets: [WelcomeSheet] = []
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
        case .adding: build(adding: sheet)
        case .later: build(later: sheet)
        }
        sheets.append(sheet)
        addSubview(sheet)
        loom?.go(to: side == .adding ? .plus : .under)
    }

    private func build(adding sheet: WelcomeSheet) {
        sheet.add(WelcomeType.label("するりを追加する", 17, 6, look.label, isHeading: true), 24, 26, after: 0.3)
        // The thread runs around the button to press first.
        let plus = KeyName("＋", symbol: "plus", look), middle = CGFloat(Figure.plusButton.y)
        let left = CGFloat(Figure.plusButton.x) - plus.frame.width / 2
        sheet.add(plus, left, middle - plus.frame.height / 2, after: 0.4)
        let steps: [(CGFloat, [(String, CGFloat)])] = [
            (middle, [("左下の", 42), ("を押す", left + plus.frame.width + 17)]),
            (middle + 34, [("「日本語」の「ひらがな (するり)」を選ぶ", 42)]),
            (middle + 60, [("「追加」を押す", 42)]),
        ]
        for (i, (y, parts)) in steps.enumerated() {
            for (text, x) in parts {
                let label = WelcomeType.label(text, 13, 4, look.label)
                sheet.add(label, x, (y - label.frame.height / 2).rounded(), after: 0.4 + Double(i) * 0.1)
            }
            let number = WelcomeType.label("\(i + 1)", 13, 6, look.second)
            sheet.add(number, 24, (y - number.frame.height / 2).rounded(), after: 0.4 + Double(i) * 0.1)
        }
        let notes = "「＋」がなければ、「編集…」を押す。\n一覧になければ、一度ログアウトする。"
        sheet.add(WelcomeType.label(notes, 12, 4, look.second, line: 20), 42, 160, after: 0.7)
        let back = WelcomeButton("もどる", .small, look) { [weak self] in self?.onBack() }
        let open = WelcomeButton("システム設定を開く", .small, look) { [weak self] in self?.onOpen() }
        sheet.add(back, 14, 214, after: 0.8)
        sheet.add(open, back.frame.maxX, 214, after: 0.8)
        sheet.add(WelcomeButton("とじる", .small, look) { [weak self] in self?.onClose() }, open.frame.maxX, 214, after: 0.8)
    }

    private func build(later sheet: WelcomeSheet) {
        sheet.add(WelcomeType.label("つづきは、ここから", 17, 6, look.label, isHeading: true), 24, 122, after: 0.3)
        let button = WelcomeButton("つづける", .plate, look) { [weak self] in self?.onBack() }
        sheet.add(button, 24, 158, after: 0.45)
        sheet.add(WelcomeButton("とじる", .small, look) { [weak self] in self?.onClose() }, 14, 214, after: 0.6)
    }

    @discardableResult func advance(by seconds: Double) -> Bool {
        time += seconds
        loom?.advance(by: seconds)
        sheets.filter(\.isGone).forEach { $0.removeFromSuperview() }
        sheets.removeAll(where: \.isGone)
        let isBusy = !(loom?.isCalm ?? true) || time < 2.2 || sheets.contains { !$0.isSettled }
        sheets.forEach { $0.advance(by: seconds) }
        return isBusy
    }
}
