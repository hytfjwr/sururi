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
        let screens = NSScreen.screens.map(\.frame)
        if !place.isOn(screens) {
            guard let character = client.markedRange().character(index) else { return nil }
            place.rect = client.firstRect(forCharacterRange: character, actualRange: nil)
        }
        return place.isOn(screens) ? place : nil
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
