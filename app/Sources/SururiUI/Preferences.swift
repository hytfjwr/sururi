import Foundation
import SururiCore
import SururiStore

/// What the person has set. It is kept in the defaults of the app, and nothing in it is secret.
@MainActor
public final class Preferences {
    /// Called after any change.
    var onChange: () -> Void = {}

    private let defaults: UserDefaults
    /// What has been set here. Another process keeps the defaults, and if it ends too early they are what they were.
    private var own: [String: Any] = [:]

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
        static let ways = "offersWays"
        static let records = "recordsHistory"
        static let count = "historyCount"
        static let days = "historyDays"
        static let excluded = "excludedApps"
    }

    private func set(_ value: Any, _ key: String) {
        own[key] = value
        defaults.set(value, forKey: key)
        onChange()
    }

    private func bool(_ key: String) -> Bool { own[key] as? Bool ?? defaults.bool(forKey: key) }
    private func number(_ key: String) -> Int { own[key] as? Int ?? defaults.integer(forKey: key) }

    /// Tell English words among the romaji by themselves.
    var findsEnglish: Bool {
        get { bool(Key.english) }
        set { set(newValue, Key.english) }
    }

    var fullWidthDigits: Bool {
        get { bool(Key.digits) }
        set { set(newValue, Key.digits) }
    }

    var fullWidthSymbols: Bool {
        get { bool(Key.symbols) }
        set { set(newValue, Key.symbols) }
    }

    var fullWidthSpace: Bool {
        get { bool(Key.space) }
        set { set(newValue, Key.space) }
    }

    /// Suggest while typing.
    var suggests: Bool {
        get { bool(Key.suggests) }
        set { set(newValue, Key.suggests) }
    }

    /// Offer other ways to say what has been typed, for shift and Enter.
    var offersWays: Bool {
        get { bool(Key.ways) }
        set { set(newValue, Key.ways) }
    }

    /// Keep what is committed. The person can pause it from the menu.
    var recordsHistory: Bool {
        get { bool(Key.records) }
        set { set(newValue, Key.records) }
    }

    /// The most records to keep, or 0 for all.
    var historyCount: Int {
        get { number(Key.count) }
        set { set(newValue, Key.count) }
    }

    /// How long to keep records, or 0 for ever.
    var historyDays: Int {
        get { number(Key.days) }
        set { set(newValue, Key.days) }
    }

    /// The two above, as the store takes them.
    public var limits: HistoryStore.Limits {
        HistoryStore.Limits(
            count: historyCount > 0 ? historyCount : nil, seconds: historyDays > 0 ? historyDays * 86400 : nil)
    }

    /// The bundle identifiers of the apps in which nothing is recorded.
    var excludedApps: [String] {
        get { own[Key.excluded] as? [String] ?? defaults.stringArray(forKey: Key.excluded) ?? [] }
        set { set(newValue, Key.excluded) }
    }

    /// The part that the input core needs.
    var session: Settings {
        var settings = Settings()
        settings.findsEnglish = findsEnglish
        settings.width.digits = fullWidthDigits ? .full : .half
        settings.width.symbols = fullWidthSymbols ? .full : .half
        settings.fullWidthSpace = fullWidthSpace
        settings.suggests = suggests
        settings.offersWays = offersWays
        return settings
    }
}
