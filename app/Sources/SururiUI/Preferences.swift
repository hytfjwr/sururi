import Foundation
import SururiCore
import SururiStore

/// What the person has set. It is kept in the defaults of the app, and nothing in it is secret.
@MainActor
public final class Preferences {
    /// Called after any change.
    public var onChange: () -> Void = {}

    private let defaults: UserDefaults

    public init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Whoever starts the process could otherwise set something else for as long as it runs. They are still found
        // if they are only removed.
        defaults.removeVolatileDomain(forName: UserDefaults.argumentDomain)
        defaults.setVolatileDomain([:], forName: UserDefaults.argumentDomain)
        defaults.register(defaults: [
            Key.english: true, Key.symbols: true, Key.space: true, Key.suggests: true, Key.records: true,
            Key.excluded: [
                "com.1password.1password", "com.agilebits.onepassword7", "com.apple.keychainaccess", "com.apple.Passwords",
            ],
        ])
    }

    private enum Key {
        static let english = "findsEnglish"
        static let digits = "fullWidthDigits"
        static let symbols = "fullWidthSymbols"
        static let space = "fullWidthSpace"
        static let suggests = "suggests"
        static let records = "recordsHistory"
        static let count = "historyCount"
        static let days = "historyDays"
        static let excluded = "excludedApps"
    }

    private func set(_ value: Any, _ key: String) {
        defaults.set(value, forKey: key)
        onChange()
    }

    /// Tell English words among the romaji by themselves.
    public var findsEnglish: Bool {
        get { defaults.bool(forKey: Key.english) }
        set { set(newValue, Key.english) }
    }

    public var fullWidthDigits: Bool {
        get { defaults.bool(forKey: Key.digits) }
        set { set(newValue, Key.digits) }
    }

    public var fullWidthSymbols: Bool {
        get { defaults.bool(forKey: Key.symbols) }
        set { set(newValue, Key.symbols) }
    }

    public var fullWidthSpace: Bool {
        get { defaults.bool(forKey: Key.space) }
        set { set(newValue, Key.space) }
    }

    /// Suggest while typing.
    public var suggests: Bool {
        get { defaults.bool(forKey: Key.suggests) }
        set { set(newValue, Key.suggests) }
    }

    /// Keep what is committed. The person can pause it from the menu.
    public var recordsHistory: Bool {
        get { defaults.bool(forKey: Key.records) }
        set { set(newValue, Key.records) }
    }

    /// The most records to keep, or 0 for all.
    public var historyCount: Int {
        get { defaults.integer(forKey: Key.count) }
        set { set(newValue, Key.count) }
    }

    /// How long to keep records, or 0 for ever.
    public var historyDays: Int {
        get { defaults.integer(forKey: Key.days) }
        set { set(newValue, Key.days) }
    }

    /// The two above, as the store takes them.
    public var limits: HistoryStore.Limits {
        HistoryStore.Limits(
            count: historyCount > 0 ? historyCount : nil, seconds: historyDays > 0 ? historyDays * 86400 : nil)
    }

    /// The bundle identifiers of the apps in which nothing is recorded.
    public var excludedApps: [String] {
        get { defaults.stringArray(forKey: Key.excluded) ?? [] }
        set { set(newValue, Key.excluded) }
    }

    /// The part that the input core needs.
    public var session: Settings {
        var settings = Settings()
        settings.findsEnglish = findsEnglish
        settings.width.digits = fullWidthDigits ? .full : .half
        settings.width.symbols = fullWidthSymbols ? .full : .half
        settings.fullWidthSpace = fullWidthSpace
        settings.suggests = suggests
        return settings
    }
}
