import AppKit

/// The panel of the history search. It takes the keys without its app becoming active, and reads
/// them itself.
final class HistoryPanel: NSPanel {
    var onKey: (NSEvent) -> Void = { _ in }
    /// Says whether the event was a shortcut with command.
    var onShortcut: (NSEvent) -> Bool = { _ in false }
    var onResignKey: () -> Void = {}

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// No call to super, so that no key beeps.
    override func keyDown(with event: NSEvent) { onKey(event) }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        onShortcut(event) || super.performKeyEquivalent(with: event)
    }

    override func resignKey() {
        super.resignKey()
        onResignKey()
    }
}
