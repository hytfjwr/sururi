import AppKit
import Carbon.HIToolbox
import SururiUI

/// Sururi among the input sources of the system.
///
/// To the system an input method is a parent with its modes. Only the parent can be added at first, only a mode
/// can be selected, and a mode counts for nothing without its parent.
@MainActor
final class InputSources: WelcomeHost {
    private let bundle: Bundle
    private let id: String
    /// The person wants it, so the mode is to follow once the parent is there.
    private var isWanted = false
    private var last = InputSourceState.absent
    private var clock: Timer?

    init(_ bundle: Bundle, id: String) {
        self.bundle = bundle
        self.id = id
    }

    deinit {
        MainActor.assumeIsolated { clock?.invalidate() }
    }

    /// Looks twice a second as long as somebody wants to know. The news that the system sends about this wait
    /// until the app is in front, which System Settings are now.
    var onSourceChange: (() -> Void)? {
        didSet {
            clock?.invalidate()
            clock = nil
            guard onSourceChange != nil else { return }
            last = source
            let clock = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.look() }
            }
            clock.tolerance = 0.1
            RunLoop.main.add(clock, forMode: .common)
            self.clock = clock
        }
    }

    private func look() {
        // Once only, since the system may ask the person about it.
        if isWanted, let mode, isSet(parent, kTISPropertyInputSourceIsEnabled) {
            isWanted = false
            if !isSet(mode, kTISPropertyInputSourceIsEnabled) { TISEnableInputSource(mode) }
        }
        let now = source
        guard now != last else { return }
        last = now
        onSourceChange?()
    }

    var source: InputSourceState {
        guard isSet(parent, kTISPropertyInputSourceIsEnabled), isSet(mode, kTISPropertyInputSourceIsEnabled) else { return .absent }
        return all.contains { isSet($0, kTISPropertyInputSourceIsSelected) } ? .selected : .added
    }

    func addSource() -> Bool {
        // The system finds out by itself what is in the folder of the input methods, but takes its time.
        if parent == nil { TISRegisterInputSource(bundle.bundleURL as CFURL) }
        guard let parent else { return false }
        if !isSet(parent, kTISPropertyInputSourceIsEnabled), TISEnableInputSource(parent) != noErr { return false }
        isWanted = true
        look()
        return true
    }

    func openSystemSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension?InputSources")!)
    }

    func selectSource() {
        if let mode { TISSelectInputSource(mode) }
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

    private var parent: TISInputSource? { all.first { name($0) == id } }
    private var mode: TISInputSource? { all.first { name($0) == id + ".Japanese" } }

    private func name(_ source: TISInputSource) -> String? {
        TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
            .map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String }
    }

    private func isSet(_ source: TISInputSource?, _ key: CFString) -> Bool {
        guard let source, let value = TISGetInputSourceProperty(source, key) else { return false }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(value).takeUnretainedValue())
    }
}
