import AppKit

/// What is said in the corner of the screen while something else is in front: how to add Sururi in the system
/// settings, or how to go on later.
final class WelcomeAside: NSView {
    enum Side { case adding, later }
    /// What waits for the person needs less room than the way.
    nonisolated static func size(_ side: Side) -> NSSize { NSSize(width: 340, height: side == .adding ? 292 : 160) }

    /// The thread shows the button to press first, so what waits has none.
    let loom: Loom?
    private let look: WelcomeLook
    private let moves: Bool
    private(set) var side: Side
    private let words: SettingsWords
    /// What the person has added instead of Sururi.
    private var other: String?
    private var sheets: [WelcomeSheet] = []
    private var time = 0.0
    private let onBack: () -> Void
    private let onOpen: () -> Void
    private let onClose: () -> Void

    init(
        _ side: Side, _ words: SettingsWords, _ look: WelcomeLook, moves: Bool, painter: Painter?, onBack: @escaping () -> Void,
        onOpen: @escaping () -> Void, onClose: @escaping () -> Void
    ) {
        (self.side, self.words, self.look, self.moves) = (side, words, look, moves)
        (self.onBack, self.onOpen, self.onClose) = (onBack, onOpen, onClose)
        loom = side == .adding ? painter.map { Loom($0, look, moves: moves, figure: .under) } : nil
        super.init(frame: NSRect(origin: .zero, size: Self.size(side)))
        turn(to: side)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }

    /// The way comes again, now with what went wrong.
    func tell(of other: String?) {
        guard side == .adding, other != self.other else { return }
        self.other = other
        turn(to: .adding)
        NSAccessibility.post(element: self, notification: .layoutChanged)
    }

    private func turn(to side: Side) {
        self.side = side
        sheets.forEach { $0.leave() }
        let sheet = WelcomeSheet(look, moves: moves, size: bounds.size)
        switch side {
        case .adding: build(adding: sheet)
        case .later: build(later: sheet)
        }
        sheets.append(sheet)
        addSubview(sheet)
        loom?.go(to: .plus)
    }

    private func build(adding sheet: WelcomeSheet) {
        sheet.add(WelcomeType.label("するりを追加する", 17, 6, look.label, isHeading: true), 24, 26, after: 0.3)
        // The thread runs around the button to press first.
        let plus = KeyName("＋", symbol: "plus", look), middle = CGFloat(Figure.plusButton.y)
        let left = CGFloat(Figure.plusButton.x) - plus.frame.width / 2
        sheet.add(plus, left, middle - plus.frame.height / 2, after: 0.4)
        let steps: [(CGFloat, [(String, CGFloat)])] = [
            (middle, [("左下の", 42), ("を押す", left + plus.frame.width + 17)]),
            (middle + 36, [("「\(words.language)」を選び、この行をクリックする", 42)]),
            (middle + 98, [("右下の「\(words.add)」を押す", 42)]),
        ]
        // The list begins with another one chosen, so its name has to be found.
        sheet.add(KeyName(words.source, look), 42, middle + 50, after: 0.55)
        for (i, (y, parts)) in steps.enumerated() {
            for (text, x) in parts {
                let label = WelcomeType.label(text, 13, 4, look.label)
                sheet.add(label, x, (y - label.frame.height / 2).rounded(), after: 0.4 + Double(i) * 0.1)
            }
            let number = WelcomeType.label("\(i + 1)", 13, 6, look.second)
            sheet.add(number, 24, (y - number.frame.height / 2).rounded(), after: 0.4 + Double(i) * 0.1)
        }
        if let other {
            let first = WelcomeType.label("「\(other)」が追加されました。", 12, 6, look.label, line: 20, isCut: true)
            first.setFrameSize(NSSize(width: min(first.frame.width, bounds.width - 54), height: first.frame.height))
            sheet.add(first, 42, 198, after: 0.7)
            sheet.add(WelcomeType.label("「−」で外せます。するりは、もう一度 1 から。", 12, 4, look.second, line: 20), 42, 218, after: 0.7)
        } else {
            let notes = "「＋」がなければ、「\(words.edit)」を押す。\n一覧になければ、一度ログアウトする。"
            sheet.add(WelcomeType.label(notes, 12, 4, look.second, line: 20), 42, 198, after: 0.7)
        }
        let back = WelcomeButton("もどる", .small, look) { [weak self] in self?.onBack() }
        let open = WelcomeButton("システム設定を開く", .small, look) { [weak self] in self?.onOpen() }
        sheet.add(back, 14, 250, after: 0.8)
        sheet.add(open, back.frame.maxX, 250, after: 0.8)
        sheet.add(WelcomeButton("とじる", .small, look) { [weak self] in self?.onClose() }, open.frame.maxX, 250, after: 0.8)
    }

    private func build(later sheet: WelcomeSheet) {
        sheet.add(WelcomeType.label("つづきは、ここから", 17, 6, look.label, isHeading: true), 24, 26, after: 0.3)
        let button = WelcomeButton("つづける", .plate, look) { [weak self] in self?.onBack() }
        sheet.add(button, 24, 62, after: 0.45)
        sheet.add(WelcomeButton("とじる", .small, look) { [weak self] in self?.onClose() }, 14, 118, after: 0.6)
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
