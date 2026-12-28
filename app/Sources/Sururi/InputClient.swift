import AppKit
import InputMethodKit
import SururiCore
import SururiUI

/// The text field of an app, as InputMethodKit hands it over. Every call goes to the other process.
@MainActor
final class InputClient: TextClient {
    private static let atCursor = NSRange(location: NSNotFound, length: NSNotFound)

    private let client: any IMKTextInput & NSObjectProtocol

    init(_ client: any IMKTextInput & NSObjectProtocol) { self.client = client }

    func insert(_ text: String) { client.insertText(text, replacementRange: Self.atCursor) }

    func mark(_ marked: Marked) {
        client.setMarkedText(
            marked.attributed, selectionRange: NSRange(location: marked.cursor, length: 0), replacementRange: Self.atCursor)
    }

    func rect(at index: Int) -> NSRect? {
        var rect = NSRect.zero
        _ = client.attributes(forCharacterIndex: index, lineHeightRectangle: &rect)
        if !Self.isOnScreen(rect) {
            let marked = client.markedRange()
            guard marked.location != NSNotFound else { return nil }
            rect = client.firstRect(forCharacterRange: NSRange(location: marked.location + index, length: 1), actualRange: nil)
        }
        return Self.isOnScreen(rect) ? rect : nil
    }

    private static func isOnScreen(_ rect: NSRect) -> Bool {
        rect.height > 0 && NSScreen.screens.contains { $0.frame.insetBy(dx: -2, dy: -2).contains(rect.origin) }
    }

    var level: Int { Int(client.windowLevel()) }
    var app: String? { client.bundleIdentifier() }
    func select(_ mode: InputMode) { client.selectMode(mode.id) }
}
