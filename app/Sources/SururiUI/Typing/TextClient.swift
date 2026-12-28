import AppKit
import SururiCore

/// The text field of an app that gets what is typed.
@MainActor
public protocol TextClient: AnyObject {
    /// Puts text at the cursor, in place of what is shown inline.
    func insert(_ text: String)
    /// Shows text inline. An empty one takes it away.
    func mark(_ marked: Marked)
    /// The place on the screen of a character of the inline text, or nil if the app does not say.
    func rect(at index: Int) -> NSRect?
    /// The level of the window with the field.
    var level: Int { get }
    /// The bundle identifier of the app.
    var app: String? { get }
    /// Tells the system which mode is on.
    func select(_ mode: InputMode)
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
