import Foundation

/// Where Sururi is among the input sources of the system.
public enum InputSourceState: Sendable { case absent, added, selected }

/// What the person looks for in the system settings, as it is written there. They speak the first language of the
/// Mac, which need not be Japanese.
public struct SettingsWords: Equatable, Sendable {
    public let language, source, add, edit: String

    /// `first` is that language, such as "ja-JP".
    public init(_ first: String, source: String) {
        language = Locale(identifier: first).localizedString(forLanguageCode: "ja") ?? "日本語"
        self.source = source
        (add, edit) = first.hasPrefix("ja") ? ("追加", "編集…") : ("Add", "Edit…")
    }
}

/// What the welcome window needs to know of the system, and may ask of it. Tests and films give a made-up one.
@MainActor
public protocol WelcomeHost: AnyObject {
    var source: InputSourceState { get }
    /// What has been added instead of Sururi since the system settings were opened.
    var other: String? { get }
    /// Called when one of the two has changed.
    var onSourceChange: (() -> Void)? { get set }
    var words: SettingsWords { get }
    /// Opens the part of the system settings where the person can add Sururi.
    func openSystemSettings()
    func selectSource()
    func openSettings(_ part: WelcomeSettingsPart)
}

public enum WelcomeSettingsPart: Sendable { case first, words }
