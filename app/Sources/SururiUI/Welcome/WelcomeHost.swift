/// Where Sururi is among the input sources of the system.
public enum InputSourceState: Sendable { case absent, added, selected }

/// What the welcome window needs to know of the system, and may ask of it. Tests and films give a made-up one.
@MainActor
public protocol WelcomeHost: AnyObject {
    var source: InputSourceState { get }
    var onSourceChange: (() -> Void)? { get set }
    /// macOS opens its settings and asks the person whether Sururi may be added. False if macOS does not know
    /// Sururi, and the person has to look for it.
    func addSource() -> Bool
    /// Opens the part of the system settings that has the input sources.
    func openSystemSettings()
    func selectSource()
    func openSettings(_ part: WelcomeSettingsPart)
}

public enum WelcomeSettingsPart: Sendable { case first, words }
