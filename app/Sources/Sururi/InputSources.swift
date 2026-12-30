import AppKit
import Carbon.HIToolbox
import SururiUI

/// Sururi among the input sources of the system.
///
/// To the system an input method is a parent with its modes. The person adds one of the modes, which brings the
/// parent along. Only a mode can be selected, and it counts for nothing without its parent.
@MainActor
final class InputSources: WelcomeHost {
    private let bundle: Bundle
    private let id: String
    private var last: (InputSourceState, String?) = (.absent, nil)
    private var clock: Timer?
    /// What was there when the system settings were opened.
    private var known: Set<String>?

    init(_ bundle: Bundle, id: String) {
        self.bundle = bundle
        self.id = id
    }

    deinit {
        MainActor.assumeIsolated { clock?.invalidate() }
    }

    /// Looks twice a second as long as somebody wants to know. The system also has news of this, but they may wait
    /// until the app is in front, which System Settings are now.
    var onSourceChange: (() -> Void)? {
        didSet {
            clock?.invalidate()
            clock = nil
            guard onSourceChange != nil else { return }
            last = now
            let clock = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            }
            clock.tolerance = 0.1
            RunLoop.main.add(clock, forMode: .common)
            self.clock = clock
        }
    }

    private func look() {
        let now = now
        guard now != last else { return }
        last = now
        onSourceChange?()
    }

    var source: InputSourceState {
        let all = all
        guard isSet(parent(all), kTISPropertyInputSourceIsEnabled), isSet(mode(all), kTISPropertyInputSourceIsEnabled) else { return .absent }
        return all.contains { isSet($0, kTISPropertyInputSourceIsSelected) } ? .selected : .added
    }

    var other: String? { now.1 }

    private var now: (InputSourceState, String?) {
        let source = source
        guard let known, source == .absent, let other = added.first(where: { !known.contains(name($0) ?? "") }) else { return (source, nil) }
        return (source, text(other, kTISPropertyLocalizedName))
    }

    var words: SettingsWords {
        let name = bundle.localizedString(forKey: "com.apple.inputmethod.Japanese", value: nil, table: "InfoPlist")
        return SettingsWords(Locale.preferredLanguages.first ?? "ja", source: name)
    }

    /// An app can also ask macOS to add it, and macOS asks the person then. But its settings refuse what they have
    /// not read yet, and they read only what has been added, so the question never comes.
    func openSystemSettings() {
        // The app was opened before it was in the folder of the input methods, so it is missing in its own list and
        // would not see that it has been added.
        if parent(all) == nil { TISRegisterInputSource(bundle.bundleURL as CFURL) }
        known = Set(added.compactMap(name))
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?InputSources")!)
    }

    func selectSource() {
        if let mode = mode(all) { TISSelectInputSource(mode) }
        look()
    }

    func openSettings(_ part: WelcomeSettingsPart) {
        switch part {
        case .first: Sururi.method.openSettings(.input)
        case .words: Sururi.method.openSettings(.words)
        }
    }

    // MARK: What the system says

    /// The parent and its modes, or nothing if the system does not know the app yet.
    private var all: [TISInputSource] {
        let filter = [kTISPropertyBundleID as String: id] as CFDictionary
        return TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource] ?? []
    }

    /// All that the person can type with. A parent is there only for its modes.
    private var added: [TISInputSource] {
        let filter = [kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String] as CFDictionary
        let all = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
        return all.filter { text($0, kTISPropertyInputSourceType) != kTISTypeKeyboardInputMethodModeEnabled as String }
    }

    private func parent(_ all: [TISInputSource]) -> TISInputSource? { all.first { name($0) == id } }
    private func mode(_ all: [TISInputSource]) -> TISInputSource? { all.first { name($0) == id + ".Japanese" } }

    private func name(_ source: TISInputSource) -> String? { text(source, kTISPropertyInputSourceID) }

    private func text(_ source: TISInputSource, _ key: CFString) -> String? {
        TISGetInputSourceProperty(source, key).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String }
    }

    private func isSet(_ source: TISInputSource?, _ key: CFString) -> Bool {
        guard let source, let value = TISGetInputSourceProperty(source, key) else { return false }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(value).takeUnretainedValue())
    }
}
