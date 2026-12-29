import AppKit
import InputMethodKit
import SururiCore
import SururiEngine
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

    func place(at index: Int) -> TextPlace? {
        var rect = NSRect.zero
        let attributes = client.attributes(forCharacterIndex: index, lineHeightRectangle: &rect)
        var place = TextPlace(rect, orientation: attributes?[IMKTextOrientationName])
        if !Self.isOnScreen(place) {
            let marked = client.markedRange()
            guard marked.location != NSNotFound else { return nil }
            place.rect = client.firstRect(forCharacterRange: NSRange(location: marked.location + index, length: 1), actualRange: nil)
        }
        return Self.isOnScreen(place) ? place : nil
    }

    private static func isOnScreen(_ place: TextPlace) -> Bool {
        place.isKnown && NSScreen.screens.contains { $0.frame.insetBy(dx: -2, dy: -2).contains(place.rect.origin) }
    }

    var selection: String? {
        let range = client.selectedRange()
        // More than this cannot be registered, and an app may have a whole book selected.
        guard range.location != NSNotFound, (1...UserWord.maxText).contains(range.length) else { return nil }
        return client.attributedSubstring(from: range)?.string
    }

    var level: Int { Int(client.windowLevel()) }
    var app: String? { client.bundleIdentifier() }
    func select(_ mode: InputMode) { client.selectMode(mode.id) }
}
