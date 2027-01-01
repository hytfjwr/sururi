import AppKit
import SururiCore

/// The other ways to say a text: of which kind each is, what the English among them says, and the keys.
final class WaysView: RowsView {
    private enum Metrics {
        static let margin: CGFloat = 8
        static let text = CandidateView.Metrics.numberedText
        static let trailing: CGFloat = 17
        /// The word for the kind, with what is free in front of it.
        static let tag: CGFloat = 34
        /// Above and below what is in a row.
        static let inset: CGFloat = 5
        static let line: CGFloat = 20
        static let meaningGap: CGFloat = 2
        static let keys: CGFloat = 26
        static let cap: CGFloat = 17
        static let width: ClosedRange<CGFloat> = 280...520
        static let room = width.upperBound - text - trailing - tag
    }

    private static let font = NSFont.systemFont(ofSize: 16.5)
    private static let selectedFont = NSFont.systemFont(ofSize: 16.5, weight: .medium)
    private static let meaningFont = NSFont.systemFont(ofSize: 12)
    private static let numberFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)
    private static let smallFont = NSFont.systemFont(ofSize: 10.5, weight: .medium)
    private static let keyFont = NSFont.systemFont(ofSize: 11)
    static let inVain = "ほかの言い方を作れませんでした。"

    private struct Row {
        var frame: NSRect
        /// Where the meaning starts, from the top of the row.
        var meaning: CGFloat
    }

    private(set) var ways = Ways("")
    private var rows: [Row] = []

    /// How far the light has come that goes over the window while there is nothing else to see, from 0 to 1.
    var phase: CGFloat = 0 { didSet { needsDisplay = true } }
    private var light: Timer? { didSet { oldValue?.invalidate() } }
    var moves: () -> Bool = { !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    var isWaiting: Bool { ways.all.isEmpty && !ways.isComplete }

    override var rowCount: Int { ways.all.count }
    override var selectedRow: Int? { ways.all.isEmpty ? nil : ways.selected }
    override var textStart: CGFloat { Metrics.text }
    /// Of sentences that take two or three lines each. Longer ones are rare.
    override var tallest: CGFloat { 400 }
    override func frame(ofRow i: Int) -> NSRect { rows[i].frame }

    static func title(_ kind: Way.Kind) -> String {
        switch kind {
        case .polite: "丁寧"
        case .english: "英語"
        case .name: "名前"
        }
    }

    override func name(ofRow i: Int) -> String {
        let way = ways.all[i]
        return [way.text, Self.title(way.kind), way.meaning].compactMap { $0 }.joined(separator: "、")
    }

    override func accessibilityLabel() -> String? { "ほかの言い方" }
    override func accessibilityValue() -> Any? { isWaiting ? "作っています" : ways.isInVain ? Self.inVain : nil }

    // MARK: Layout

    /// Takes new content and returns the size that it needs.
    func show(_ ways: Ways) -> NSSize {
        self.ways = ways
        needsDisplay = true
        shine(isWaiting)
        var width = max(Metrics.width.lowerBound, Metrics.text + keys.reduce(-Self.keyGap) { $0 + Self.width($1) + Self.keyGap } + Metrics.trailing)
        var y = Metrics.margin
        func height(_ text: String, _ font: NSFont) -> CGFloat {
            let size = Self.size(text, font)
            width = max(width, Metrics.text + size.width + Metrics.tag + Metrics.trailing)
            return size.height
        }
        rows = ways.all.map { way in
            let top = Metrics.inset + height(way.text, Self.selectedFont)
            var row = Row(frame: NSRect(x: 0, y: y, width: 0, height: top + Metrics.inset), meaning: top + Metrics.meaningGap)
            // There is room for it before it comes, so that the rows below do not move.
            if way.meaning != nil || (way.kind == .english && !ways.isComplete) {
                row.frame.size.height += Metrics.meaningGap + height(way.meaning ?? "あ", Self.meaningFont)
            }
            y = row.frame.maxY
            return row
        }
        if rows.isEmpty { y += Metrics.line + Metrics.inset * 2 }
        width = min(width, Metrics.width.upperBound).rounded(.up)
        for i in rows.indices { rows[i].frame.size.width = width }
        return NSSize(width: width, height: (y + Metrics.keys + Metrics.margin).rounded(.up))
    }

    private static func attributed(_ text: String, _ font: NSFont, _ color: NSColor = .labelColor) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
    }

    private static func size(_ text: String, _ font: NSFont) -> NSSize {
        let box = attributed(text, font).boundingRect(with: NSSize(width: Metrics.room, height: 10_000), options: .usesLineFragmentOrigin)
        return NSSize(width: box.width.rounded(.up), height: box.height.rounded(.up))
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        let palette = self.palette
        let radius = palette.material == .glass ? CandidateView.Metrics.glassRadius : CandidateView.Metrics.radius
        let selected = pressed ?? selectedRow
        palette.drawWindow(bounds, radius: radius) {
            if let selected, rows.indices.contains(selected) {
                var band = rows[selected].frame
                band.size.width -= CandidateView.Metrics.band
                palette.drawBand(band)
            }
            if isWaiting { drawLight(palette) }
        }
        func draw(_ text: String, _ font: NSFont, _ color: NSColor, _ y: CGFloat) {
            let rect = NSRect(x: Metrics.text, y: y, width: Metrics.room, height: bounds.height)
            Self.attributed(text, font, color).draw(with: rect, options: .usesLineFragmentOrigin)
        }
        for (i, (way, row)) in zip(ways.all, rows).enumerated() {
            let small = i == selected ? palette.accent : palette.second
            let y = row.frame.minY + Metrics.inset
            let number = Self.attributed(String(i + 1), Self.numberFont, small)
            number.draw(at: NSPoint(x: CandidateView.Metrics.numberEnd - number.size().width, y: y + 3.5))
            if i == 0 || ways.all[i - 1].kind != way.kind {
                let tag = Self.attributed(Self.title(way.kind), Self.smallFont, small)
                tag.draw(at: NSPoint(x: bounds.width - Metrics.trailing - tag.size().width, y: y + 3.5))
            }
            draw(way.text, i == selected ? Self.selectedFont : Self.font, palette.label, y)
            if let meaning = way.meaning { draw(meaning, Self.meaningFont, palette.second, row.frame.minY + row.meaning) }
        }
        if ways.isInVain { draw(Self.inVain, Self.keyFont, palette.second, Metrics.margin + Metrics.inset + 3) }
        drawKeys(palette)
        palette.drawRim(bounds, radius: radius)
    }

    // MARK: The keys

    private typealias Hint = (key: String, does: String)
    private static let keyGap: CGFloat = 14

    /// What a key would do now. Before there is something to see, Enter does nothing.
    private var keys: [Hint] {
        let back = ("esc", "元に戻す")
        return ways.all.isEmpty ? [back] : [("⏎", "確定"), back] + (ways.all.count > 1 ? [("space", "次の候補")] : [])
    }

    private static func capWidth(_ key: String) -> CGFloat { max(20, attributed(key, smallFont).size().width + 10) }
    private static func width(_ hint: Hint) -> CGFloat { capWidth(hint.key) + 6 + attributed(hint.does, keyFont).size().width }

    private func drawKeys(_ palette: Palette) {
        let middle = bounds.height - Metrics.margin - Metrics.keys / 2 + 2
        var x = Metrics.text
        for hint in keys {
            let width = Self.capWidth(hint.key)
            let cap = NSRect(x: x, y: middle - Metrics.cap / 2, width: width, height: Metrics.cap)
            palette.cap.setFill()
            NSBezierPath(roundedRect: cap, xRadius: 4.5, yRadius: 4.5).fill()
            let key = Self.attributed(hint.key, Self.smallFont, palette.second)
            key.draw(at: NSPoint(x: cap.midX - key.size().width / 2, y: middle - key.size().height / 2))
            let does = Self.attributed(hint.does, Self.keyFont, palette.second)
            does.draw(at: NSPoint(x: cap.maxX + 6, y: middle - does.size().height / 2))
            x += Self.width(hint) + Self.keyGap
        }
    }

    // MARK: The light

    /// It ends by itself when the window closes.
    private func shine(_ isOn: Bool) {
        guard isOn, moves() else {
            light = nil
            return phase = isOn ? 0.5 : 0
        }
        if light != nil { return }
        phase = 0
        light = .scheduledTimer(withTimeInterval: 1 / 60, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.step() }
        }
    }

    private func step() {
        guard window?.isVisible == true else { return light = nil }
        phase = phase >= 1 ? 0 : phase + 1 / 48
    }

    private func drawLight(_ palette: Palette) {
        let width = bounds.width * 0.55
        let x = -width + (bounds.width + width) * phase
        // As strong as the band of a selected row, on which the small texts can be read.
        let clear = palette.tint.withAlphaComponent(0)
        NSGradient(colors: [clear, palette.tint, clear])?.draw(in: NSRect(x: x, y: 0, width: width, height: bounds.height), angle: 0)
    }
}
