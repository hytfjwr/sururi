import AppKit
import SururiCore

/// The words of the welcome, page by page, and the thread that belongs to them. What they stand on is not
/// theirs: it is the light over the screen.
final class WelcomeStage: NSView {
    nonisolated static let size = NSSize(width: 820, height: 520)

    let loom: Loom?
    let flow: WelcomeFlow
    private let look: WelcomeLook
    private let method: InputMethod
    private let version: String
    private let moves: Bool
    private(set) var sheets: [PageSheet] = []
    private var way: WayRow?
    /// The words of the title wait for the mark.
    private var isWaitingForWords = true
    var onWish: (WelcomeWish) -> Void = { _ in }

    init(_ flow: WelcomeFlow, _ look: WelcomeLook, _ method: InputMethod, version: String, moves: Bool, painter: Painter?) {
        self.flow = flow
        self.look = look
        self.method = method
        self.version = version
        self.moves = moves
        loom = painter.map { Loom($0, look, moves: moves) }
        super.init(frame: NSRect(origin: .zero, size: Self.size))
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }

    var sheet: PageSheet? { sheets.last }

    /// Shows the page of the flow, and lets the thread run to its figure.
    func turn() {
        isWaitingForWords = false
        sheets.forEach { $0.leave() }
        loom?.go(to: flow.page.figure)
        put(PageSheet.make(flow.page, look, moves: moves, version: version, hasAdded: flow.hasAdded, method) { [weak self] in self?.onWish($0) })
        showWay()
    }

    private func showWay() {
        if way == nil {
            let way = WayRow(look, moves: moves, flow)
            self.way = way
            way.setFrameOrigin(NSPoint(x: 0, y: 466))
            addSubview(way)
        }
        way?.show(flow.page)
    }

    private func put(_ sheet: PageSheet) {
        sheets.append(sheet)
        addSubview(sheet)
        window?.recalculateKeyViewLoop()
        window?.makeFirstResponder((sheet as? TypeSheet)?.field)
        NSAccessibility.post(element: sheet, notification: .layoutChanged)
    }

    /// A key goes to the text field. It moves the line under the text, and all the others around it.
    func typed(_ event: NSEvent) {
        guard let sheet = sheet as? TypeSheet, window?.firstResponder === sheet.field, let key = KeyPress(event)?.key else { return }
        sheet.pressed(key)
        loom?.pluck(at: Point(Float(sheet.cursor), 314), force: 0.35)
    }

    func skipOpening() { loom?.skipOpening() }

    /// Everything that has to move moves. Returns false if only the threads drift.
    @discardableResult func advance(by seconds: Double) -> Bool {
        loom?.advance(by: seconds)
        if isWaitingForWords, loom.map({ !$0.isOpening || $0.time >= Loom.Opening.words }) ?? true {
            isWaitingForWords = false
            put(PageSheet.make(.title, look, moves: moves, version: version, hasAdded: false, method) { [weak self] in self?.onWish($0) })
            showWay()
        }
        sheets.filter(\.isGone).forEach { $0.removeFromSuperview() }
        sheets.removeAll(where: \.isGone)
        let isBusy = !(loom?.isCalm ?? true) || sheets.contains { !$0.isSettled } || way?.isSettled == false
        sheets.forEach { $0.advance(by: seconds) }
        way?.advance(by: seconds)
        return isBusy
    }
}

/// Under the button of every page: where one is, and the ways out, back and on. All of it is quiet.
private final class WayRow: WelcomeSheet {
    private let flow: WelcomeFlow
    private let marks: PageMarks
    private let back, skip: WelcomeButton

    init(_ look: WelcomeLook, moves: Bool, _ flow: WelcomeFlow) {
        self.flow = flow
        marks = PageMarks(look, flow.pages.count)
        back = WelcomeButton("もどる", .small, look) { [weak flow] in flow?.goBack() }
        skip = WelcomeButton("とばす", .small, look) { [weak flow] in flow?.goOn() }
        super.init(look, moves: moves, size: NSSize(width: 420, height: 44))
        let close = WelcomeButton("とじる", .small, look) { [weak flow] in flow?.close() }
        // The one that is always there comes first, so that nothing moves when the others go.
        add(marks, 48, 18, after: 1.5)
        add(close, 48 + marks.frame.width + 12, 8, after: 1.5)
        add(back, close.frame.maxX, 8, after: 1.5)
        add(skip, back.frame.maxX, 8, after: 1.5)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ page: WelcomePage) {
        // One that was not needed at first may still be shown.
        let index = flow.pages.lastIndex { $0.rawValue <= page.rawValue } ?? 0
        marks.setAccessibilityLabel("\(flow.pages.count) ページのうち \(index + 1) ページ目")
        marks.goal = Double(index)
        skip.isHidden = flow.next == nil || page == .title
        back.isHidden = flow.previous == nil
    }

    override func advance(by seconds: Double) {
        super.advance(by: seconds)
        marks.advance(by: moves ? seconds : 100)
    }
    override var isSettled: Bool { super.isSettled && marks.isSettled }
}

/// A row of dots. The one of this page is a short piece of the thread, which slides to the next.
private final class PageMarks: NSView {
    private let look: WelcomeLook
    private let count: Int
    private var place = 0.0
    var goal = 0.0
    private static let gap: CGFloat = 14, long: CGFloat = 18, dot: CGFloat = 5

    init(_ look: WelcomeLook, _ count: Int) {
        self.look = look
        self.count = count
        super.init(frame: NSRect(x: 0, y: 0, width: CGFloat(count - 1) * Self.gap + Self.long, height: 8))
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    var isSettled: Bool { place == goal }

    func advance(by seconds: Double) {
        guard !isSettled else { return }
        place += (goal - place) * (1 - exp(-seconds * 4))
        if abs(goal - place) < 0.004 { place = goal }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        func pill(_ x: CGFloat, _ width: CGFloat) {
            NSBezierPath(roundedRect: NSRect(x: x, y: 1.5, width: width, height: Self.dot), xRadius: Self.dot / 2, yRadius: Self.dot / 2).fill()
        }
        look.label.withAlphaComponent(0.26).setFill()
        for i in 0..<count {
            // The dots behind the long one make room for it.
            let past = min(max(CGFloat(i) - CGFloat(place), 0), 1)
            if abs(Double(i) - place) > 0.5 { pill(CGFloat(i) * Self.gap + past * (Self.long - Self.dot), Self.dot) }
        }
        look.accent.setFill()
        pill(CGFloat(place) * Self.gap, Self.long)
    }
}
