import AppKit
import SururiCore

/// Where a character is on the screen.
public struct TextPlace: Equatable {
    /// As high as its line, or as wide if the line is vertical. The other side may be 0.
    public var rect: NSRect
    public var isVertical: Bool

    public init(_ rect: NSRect, isVertical: Bool = false) {
        self.rect = rect
        self.isVertical = isVertical
    }

    /// Takes the orientation as the system tells it: 0 for a vertical line, and 1, or nothing, for a
    /// horizontal one.
    public init(_ rect: NSRect, orientation: Any?) {
        self.init(rect, isVertical: (orientation as? NSNumber)?.intValue == 0)
    }

    /// Whether the app has said anything about the line.
    public var isKnown: Bool { (isVertical ? rect.width : rect.height) > 0 }

    /// Whether it starts on one of these screens. An app may answer with any numbers.
    public func isOn(_ screens: [NSRect]) -> Bool {
        isKnown && rect.width.isFinite && rect.height.isFinite && screens.contains { $0.insetBy(dx: -2, dy: -2).contains(rect.origin) }
    }

    /// Takes in the lines down to that of `last`, if it is one of the next few. Vertical lines go on to
    /// the left.
    mutating func stretch(to last: TextPlace) {
        let end = last.rect
        if isVertical {
            guard end.maxX <= rect.minX + 1, end.maxX > rect.minX - end.width * 4 else { return }
            rect = NSRect(x: end.minX, y: rect.minY, width: rect.maxX - end.minX, height: rect.height)
        } else {
            guard end.maxY <= rect.minY + 1, end.maxY > rect.minY - end.height * 4 else { return }
            rect = NSRect(x: rect.minX, y: end.minY, width: 0, height: rect.maxY - end.minY)
        }
    }
}

extension NSRange {
    /// The character that is `index` behind the start. Nil if there is no such place, whatever an app has answered.
    public func character(_ index: Int) -> NSRange? {
        let (at, isTooFar) = location.addingReportingOverflow(index)
        return isTooFar || at < 0 || at == NSNotFound ? nil : NSRange(location: at, length: 1)
    }
}

/// The text field of an app that gets what is typed.
@MainActor
public protocol TextClient: AnyObject {
    /// Puts text at the cursor, in place of what is shown inline.
    func insert(_ text: String)
    /// Shows text inline. An empty one takes it away.
    func mark(_ marked: Marked)
    /// The place on the screen of a character of the inline text, or nil if the app does not say.
    func place(at index: Int) -> TextPlace?
    /// What is selected in the field, or nil if that is nothing, too much, or not known.
    var selection: String? { get }
    /// The level of the window with the field.
    var level: Int { get }
    /// The bundle identifier of the app.
    var app: String? { get }
    /// Tells the system which mode is on.
    func select(_ mode: InputMode)
}

extension TextClient {
    public var selection: String? { nil }
}

extension Marked {
    /// The text with the lines under it that apps draw, one for each phrase.
    public var attributed: NSAttributedString {
        let text = NSMutableAttributedString()
        for (i, segment) in segments.enumerated() {
            let line: NSUnderlineStyle = segment.style == .focused ? .thick : .single
            text.append(NSAttributedString(string: segment.text, attributes: [
                .underlineStyle: line.rawValue, .markedClauseSegment: i,
            ]))
        }
        return text
    }

    var length: Int { segments.reduce(0) { $0 + $1.text.utf16.count } }

    /// Where the phrase starts that the next keys are about.
    var focus: Int {
        guard let focused = segments.firstIndex(where: { $0.style == .focused }) else { return 0 }
        return segments[..<focused].reduce(0) { $0 + $1.text.utf16.count }
    }
}
