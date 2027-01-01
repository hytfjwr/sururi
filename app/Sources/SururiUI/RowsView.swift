import AppKit

/// What the window beside the text has in it: rows that are drawn by hand. This is what the mouse and VoiceOver do with
/// them.
class RowsView: NSView {
    /// Called with the row that was clicked.
    var onPick: (Int) -> Void = { _ in }
    /// The row under the mouse while its button is down.
    private(set) var pressed: Int?

    var rowCount: Int { 0 }
    var selectedRow: Int? { nil }
    /// Where the texts start now.
    var textStart: CGFloat { 0 }
    /// How high the window can become.
    var tallest: CGFloat { 0 }
    func frame(ofRow i: Int) -> NSRect { .zero }
    /// What VoiceOver says for a row.
    func name(ofRow i: Int) -> String { "" }

    override var isFlipped: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    // MARK: Accessibility

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .list }

    /// Made only when something asks for them.
    override func accessibilityChildren() -> [Any]? {
        (0..<rowCount).map { i in
            let name = name(ofRow: i)
            let element = RowElement()
            element.setAccessibilityRole(.staticText)
            element.setAccessibilityParent(self)
            element.setAccessibilityLabel(name)
            element.setAccessibilitySelected(i == selectedRow)
            element.setAccessibilityFrame(NSAccessibility.screenRect(fromView: self, rect: frame(ofRow: i)))
            element.onPress = { [weak self] in
                // The rows may have changed since.
                if let self, i < rowCount, self.name(ofRow: i) == name { onPick(i) }
            }
            return element
        }
    }

    override func accessibilitySelectedChildren() -> [Any]? {
        accessibilityChildren()?.filter { ($0 as? RowElement)?.isAccessibilitySelected() == true }
    }

    private final class RowElement: NSAccessibilityElement {
        var onPress: @MainActor @Sendable () -> Void = {}
        override func accessibilityPerformPress() -> Bool {
            let press = onPress
            MainActor.assumeIsolated { press() }
            return true
        }
    }

    // MARK: Mouse

    private func row(at event: NSEvent) -> Int? {
        let point = convert(event.locationInWindow, from: nil)
        return (0..<rowCount).first { frame(ofRow: $0).contains(point) }
    }

    override func mouseDown(with event: NSEvent) { press(row(at: event)) }
    override func mouseDragged(with event: NSEvent) { press(row(at: event)) }

    override func mouseUp(with event: NSEvent) {
        press(nil)
        if let row = row(at: event) { onPick(row) }
    }

    private func press(_ row: Int?) {
        if row == pressed { return }
        pressed = row
        needsDisplay = true
    }
}
