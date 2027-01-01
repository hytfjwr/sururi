import AppKit
import SururiCore
import SururiStore

/// What the settings need from around them. Tests put their own in.
@MainActor
struct SettingsEnvironment {
    var apps = AppList.system
    var prompts = Prompts.alerts
    var now: () -> Date = { Date() }
    var calendar = Calendar.current
    var pasteboard = NSPasteboard.general
    var supply: () async -> WaySupply = WaySupply.ask
}

/// The tabs of the settings, in their order.
public enum SettingsPart: Sendable { case input, words, history, excluded }

/// The window with the settings. Controls write straight into the preferences.
@MainActor
final class SettingsWindow {
    /// Called after the window has closed.
    var onClose: () -> Void = {}

    let window: PreferenceWindow
    let tabs: SettingsTabs
    private var isPlaced = false

    convenience init(_ method: InputMethod) {
        self.init(method, environment: SettingsEnvironment())
    }

    init(_ method: InputMethod, environment: SettingsEnvironment) {
        tabs = SettingsTabs(method, environment)
        window = PreferenceWindow(contentViewController: tabs)
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.toolbarStyle = .preference
        window.titlebarSeparatorStyle = .line
        window.backgroundColor = Palette.dynamic { $0.back }
        window.isReleasedWhenClosed = false
        tabs.fit()
        window.onClose = { [weak self] in self?.onClose() }
        window.onKey = { [tabs] in tabs.input.look() }
    }

    /// Opens the window or brings it to the front, and activates the app.
    func show() {
        if !isPlaced {
            isPlaced = true
            tabs.fit()
            window.center()
        }
        // Not `activate()`: nothing else yields to an input method, so asking politely does nothing.
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func select(_ part: SettingsPart) { tabs.select(part) }

    /// Shows the values anew. The app calls it after a store or the preferences have changed.
    func refresh() {
        tabs.refresh()
    }
}

/// A window that closes with Esc and Cmd-W, which there is no menu to do.
final class PreferenceWindow: NSWindow {
    var onClose: () -> Void = {}
    /// Called when it opens, and when the person comes back to it.
    var onKey: () -> Void = {}

    override func becomeKey() {
        super.becomeKey()
        onKey()
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           event.charactersIgnoringModifiers == "w" {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) {
        performClose(nil)
    }

    override func close() {
        super.close()
        onClose()
    }
}
