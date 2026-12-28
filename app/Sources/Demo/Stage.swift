import AppKit
import SururiCore
@testable import SururiUI

/// What is drawn around the views of the input method, in the colours of the mark. The views keep those of
/// the system.
@MainActor
enum Look {
    static let radius: CGFloat = 14
    /// The sheet is as large as the largest window on it needs: the history, or a full page of choices
    /// under the second line.
    static let sheet = NSRect(
        x: 16, y: 52, width: max(648, HistoryView.size.width + 48),
        height: max(HistoryView.size.height + 8, 18 + line * 2 + 4 + CandidateView.Metrics.page + 12).rounded(.up))
    static let size = NSSize(width: sheet.maxX + 16, height: sheet.maxY + 68)
    static let margin: CGFloat = 40
    /// Where the history window is.
    static let history = NSPoint(x: ((size.width - HistoryView.size.width) / 2).rounded(), y: sheet.minY + 4)

    static let line: CGFloat = 42
    static let text = NSFont.systemFont(ofSize: 24)
    static let caption = NSFont.systemFont(ofSize: 17, weight: .semibold)
    static let meaning = NSFont.systemFont(ofSize: 13)
    static let keys = NSFont.monospacedSystemFont(ofSize: 19, weight: .regular)
    static let keyName = NSFont.systemFont(ofSize: 13, weight: .medium)

    static let ground = color(0xE3EEE9, 0x12271F)
    static let paper = color(0xFFFFFF, 0x0B1511)
    static let edge = color(0xC9DBD3, 0x27453A)
    static let ink = color(0x14261F, 0xE9F2EE)
    static let faint = color(0x4A6158, 0x9DB5AB)
    /// The key that is pressed, and what is on it.
    static let key = color(0x17795A, 0xA6EBCB)
    static let onKey = color(0xFFFFFF, 0x0C2B21)
    /// The windows of the system have a blur behind them, which cannot be drawn into a file.
    static let window = color(0xF5F5F5, 0x303030)

    private static func color(_ light: Int, _ dark: Int) -> NSColor {
        func one(_ hex: Int) -> NSColor {
            NSColor(srgbRed: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, alpha: 1)
        }
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? one(dark) : one(light) }
    }
}

/// A view of the input method with the shape and the shadow of its window.
@MainActor
final class Floating: NSView {
    static let shadow: CGFloat = 20
    private let radius: CGFloat
    let content: NSView

    init(_ content: NSView, radius: CGFloat) {
        self.content = content
        self.radius = radius
        super.init(frame: .zero)
        addSubview(content)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// The place of the window, without the shadow.
    func place(_ rect: NSRect) {
        frame = rect.insetBy(dx: -Self.shadow, dy: -Self.shadow)
        content.frame = NSRect(x: Self.shadow, y: Self.shadow, width: rect.width, height: rect.height)
        needsDisplay = true
    }

    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let shape = NSBezierPath(roundedRect: content.frame, xRadius: radius, yRadius: radius)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowBlurRadius = 12
        shadow.shadowOffset = NSSize(width: 0, height: -4)
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
        shadow.set()
        Look.window.setFill()
        shape.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSColor.separatorColor.setStroke()
        shape.lineWidth = 0.5
        shape.stroke()
    }
}

/// The whole picture: a caption, a sheet with the text, and the keys that have been pressed.
@MainActor
final class Stage: NSView {
    let field = Field()
    let choices = Choices()
    private var history: Floating?

    var language = Language.ja
    var scene = story[0]
    var keys: [Key] = []

    init() {
        super.init(frame: NSRect(origin: .zero, size: Look.size))
        field.view.setFrameOrigin(NSPoint(x: Look.sheet.minX + Look.margin, y: Look.sheet.minY + 18))
        addSubview(field.view)
        addSubview(Caret(field, frame: bounds))
        addSubview(choices.window)
        field.stage = self
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }

    func show(_ view: HistoryView?) {
        history?.removeFromSuperview()
        history = view.map { Floating($0, radius: HistoryView.radius) }
        guard let history else { return }
        history.place(NSRect(origin: Look.history, size: HistoryView.size))
        addSubview(history)
    }

    override func draw(_ dirtyRect: NSRect) {
        Look.ground.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: Look.radius, yRadius: Look.radius).fill()
        let sheet = NSBezierPath(roundedRect: Look.sheet.insetBy(dx: 0.5, dy: 0.5), xRadius: 9, yRadius: 9)
        Look.paper.setFill()
        sheet.fill()
        Look.edge.setStroke()
        sheet.stroke()

        let caption = text(scene.caption[language] ?? "", Look.caption, Look.ink)
        caption.draw(at: NSPoint(x: 26, y: 26 - caption.size().height / 2))
        if language == .en {
            let meaning = text(scene.meaning, Look.meaning, Look.faint)
            meaning.draw(at: NSPoint(x: bounds.width - 26 - meaning.size().width, y: 26.5 - meaning.size().height / 2))
        }
        drawKeys()
    }

    private func text(_ string: String, _ font: NSFont, _ color: NSColor) -> NSAttributedString {
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
    }

    /// Characters stand in a row as they were typed, other keys in a frame. The last one is filled.
    private func drawKeys() {
        let middle = (Look.sheet.maxY + bounds.height) / 2
        var x: CGFloat = 28
        for (i, key) in keys.enumerated() {
            let isLast = i == keys.count - 1
            if case .character(let c) = key {
                let advance = Look.keys.maximumAdvancement.width
                if isLast { fill(NSRect(x: x - 1.5, y: middle - 15, width: advance + 3, height: 30)) }
                let line = text(String(c), Look.keys, isLast ? Look.onKey : Look.ink)
                line.draw(at: NSPoint(x: x, y: middle - line.size().height / 2))
                x += advance
            } else {
                let line = text(name(key), Look.keyName, isLast ? Look.onKey : Look.faint)
                let size = line.size()
                let frame = NSRect(x: x + 7, y: middle - 13, width: (size.width + 18).rounded(), height: 26)
                if isLast {
                    fill(frame)
                } else {
                    Look.faint.setStroke()
                    NSBezierPath(roundedRect: frame.insetBy(dx: 0.5, dy: 0.5), xRadius: 5, yRadius: 5).stroke()
                }
                line.draw(at: NSPoint(x: frame.midX - size.width / 2, y: middle - size.height / 2))
                x = frame.maxX
                if key == .menu { x += 12 }
            }
        }
    }

    private func fill(_ rect: NSRect) {
        Look.key.setFill()
        NSBezierPath(roundedRect: rect, xRadius: 5, yRadius: 5).fill()
    }

    private func name(_ key: Key) -> String {
        switch key {
        case .down: "↓"
        case .menu: language == .ja ? "入力メニュー：履歴を探す…" : "input menu: search history"
        default: key.name
        }
    }
}

/// A text field of AppKit, as an app would have it. What is shown inline is drawn by it, too.
@MainActor
final class Field: TextClient {
    let view: NSTextView
    weak var stage: Stage?
    /// What went in for good since the last look.
    var committed = ""
    private(set) var marked = Marked()

    init() {
        let size = NSSize(width: Look.sheet.width - Look.margin * 2, height: 180)
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: size)
        storage.addLayoutManager(layout)
        layout.addTextContainer(container)
        container.lineFragmentPadding = 2
        view = NSTextView(frame: NSRect(origin: .zero, size: size), textContainer: container)
        view.drawsBackground = false
        view.isRichText = true
        view.font = Look.text
        view.textColor = Look.ink
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = Look.line
        style.maximumLineHeight = Look.line
        view.defaultParagraphStyle = style
        view.typingAttributes = [.font: Look.text, .foregroundColor: Look.ink, .paragraphStyle: style]
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
    }

    /// The text without what is shown inline.
    var text: String {
        let all = view.string as NSString
        let range = view.markedRange()
        return range.location == NSNotFound ? view.string : all.replacingCharacters(in: range, with: "")
    }

    private static let here = NSRange(location: NSNotFound, length: 0)

    func insert(_ text: String) {
        committed += text
        marked = Marked()
        view.insertText(text, replacementRange: Self.here)
        // AppKit keeps the attributes of a text that goes in as it was shown.
        if let storage = view.textStorage {
            storage.removeAttribute(.underlineStyle, range: NSRange(location: 0, length: storage.length))
        }
    }

    func mark(_ marked: Marked) {
        self.marked = marked
        let text = NSMutableAttributedString(attributedString: marked.attributed)
        text.addAttributes(view.typingAttributes, range: NSRange(location: 0, length: text.length))
        view.setMarkedText(text, selectedRange: NSRange(location: marked.cursor, length: 0), replacementRange: Self.here)
        // AppKit draws the lines under it on a screen only, so they go into the text here.
        let start = view.markedRange().location
        guard start != NSNotFound, let storage = view.textStorage else { return }
        let lines = marked.attributed
        lines.enumerateAttribute(.underlineStyle, in: NSRange(location: 0, length: lines.length)) { line, range, _ in
            guard let line else { return }
            storage.addAttribute(.underlineStyle, value: line, range: NSRange(location: start + range.location, length: range.length))
        }
    }

    /// The place of a character on the stage, which is flipped.
    func frame(at index: Int) -> NSRect {
        guard let layout = view.layoutManager, let container = view.textContainer else { return .zero }
        layout.ensureLayout(for: container)
        let length = (view.string as NSString).length
        var x: CGFloat = container.lineFragmentPadding
        var line = layout.extraLineFragmentRect
        if index < length {
            let glyph = layout.glyphIndexForCharacter(at: index)
            line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            x = layout.location(forGlyphAt: glyph).x
        } else if length > 0, !view.string.hasSuffix("\n") {
            let glyph = layout.glyphIndexForCharacter(at: length - 1)
            line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            x = layout.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).maxX
        } else if length == 0 {
            line = NSRect(x: 0, y: 0, width: 0, height: Look.line)
        }
        // The characters stand at the bottom of the tall line.
        let height: CGFloat = 30
        let origin = view.frame.origin
        return NSRect(x: origin.x + x, y: origin.y + line.maxY - height, width: 1, height: height)
    }

    // The screen of the input method has its origin at the bottom.
    func place(at index: Int) -> TextPlace? {
        let start = view.markedRange().location
        guard start != NSNotFound else { return nil }
        let place = frame(at: start + index)
        return TextPlace(NSRect(x: place.minX, y: Look.size.height - place.maxY, width: place.width, height: place.height))
    }

    var level: Int { 0 }
    var app: String? { "com.example.editor" }
    func select(_ mode: InputMode) {}
}

/// The cursor, which a field draws only in a window with the focus.
@MainActor
private final class Caret: NSView {
    private let field: Field

    init(_ field: Field, frame: NSRect) {
        self.field = field
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        // In a conversion the thick line shows what the keys are about.
        if field.marked.segments.contains(where: { $0.style != .typing }) { return }
        let place = field.frame(at: field.view.selectedRange().location)
        NSColor.controlAccentColor.setFill()
        NSBezierPath(roundedRect: NSRect(x: place.minX, y: place.minY, width: 2, height: place.height), xRadius: 1, yRadius: 1).fill()
    }
}

/// The window of choices without a window: its own view, at the place that the real one computes.
@MainActor
final class Choices: ChoiceWindow {
    var onPick: (Int) -> Void = { _ in }
    let view = CandidateView()
    let window: Floating
    private(set) var panel: Panel?

    init() {
        window = Floating(view, radius: CandidateView.Metrics.radius)
        window.isHidden = true
    }

    func show(_ choices: Panel, at place: TextPlace, level: Int) {
        guard let (content, _) = CandidateWindow.content(choices) else { return hide() }
        panel = choices
        let size = view.show(content)
        // The sheet stands for a screen that goes on below it.
        let screen = NSRect(x: 0, y: -400, width: Look.size.width, height: Look.size.height + 400)
        let frame = CandidateWindow.frame(size, text: view.textStart, place.rect, screen, CandidateWindow.side(place, screen))
        window.place(NSRect(x: frame.minX, y: Look.size.height - frame.maxY, width: frame.width, height: frame.height))
        window.isHidden = false
    }

    func hide() {
        panel = nil
        window.isHidden = true
    }
}
