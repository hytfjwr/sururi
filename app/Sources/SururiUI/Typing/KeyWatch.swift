import AppKit

/// Tells the keys that somebody types from those that an app makes up. An app can hand such keys to its own field, even
/// while it is behind all others, and would see in it what the person has written elsewhere.
///
/// macOS counts the keys that go down, but may tell the number up to a second late. So an app gets something only once
/// a few of its keys have been counted, and until one is not.
@MainActor
final class KeyWatch {
    /// So many may be on their way. Nobody types more within a second.
    static let most = 20
    /// Seconds after which a key that has not been counted was made up.
    static let patience = 3.0

    private struct Key {
        let app: String
        let time: TimeInterval
        /// Whether something came of it.
        var counts = true
    }

    private let count: (() -> UInt32)?
    private let now: () -> TimeInterval
    private var total: UInt32
    private var last: (key: NSEvent, app: String)?
    private var isNew = false
    /// The keys that have not been counted yet, oldest first.
    private var waiting: [Key] = []
    /// How many have been counted that have not come yet, and when that was known. A slow app hands them on later.
    private var ahead = (count: 0, time: 0.0)
    /// How many keys of an app have been counted since one was made up.
    private var proven: [String: Int] = [:]
    /// So many it takes. They are more once an app that had them has made one up.
    private(set) var proof = 8

    /// Trusts everybody if there is no `count`.
    init(count: (() -> UInt32)?, now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.count = count
        self.now = now
        // The first question takes some milliseconds, and no key is to wait for that.
        total = count?() ?? 0
    }

    static var none: KeyWatch { KeyWatch(count: nil) }

    /// Whether what is typed in `app` comes from the person, as far as one can tell when this key comes.
    func trusts(_ key: NSEvent, in app: String) -> Bool {
        guard let new = count?() else { return true }
        let time = now(), gained = Int(new &- total)
        total = new
        // One that is held down is counted once, and so is one that the app tries a second time.
        let isSame = if let last {
            app == last.app && key.keyCode == last.key.keyCode && key.characters == last.key.characters
                && (key.isARepeat || key.timestamp == last.key.timestamp)
        } else { false }
        last = (key, app)
        isNew = !isSame && !key.isARepeat
        if isNew {
            // Only one that makes them up sends as many as this.
            if waiting.count == Self.most * 4 { drop(waiting.firstIndex { !isProven($0.app) } ?? 0) }
            waiting.append(Key(app: app, time: time))
        }
        settle(gained, time)
        // Nobody can say where a key went down that has not come from there.
        return (isNew || isSame) && isProven(app) && waiting.count { $0.app == app } < Self.most
    }

    private func isProven(_ app: String) -> Bool { proven[app, default: 0] >= proof }

    /// Nothing came of the last key, so its app has seen nothing. Some apps then try it again as another one.
    func excuse() {
        if isNew && !waiting.isEmpty { waiting[waiting.count - 1].counts = false }
    }

    private func settle(_ gained: Int, _ time: TimeInterval) {
        if gained > 0 {
            ahead = (min(ahead.count + gained, Self.most), time)
        } else if time - ahead.time > Self.patience {
            ahead.count = 0
        }
        // If keys have come from two apps, nobody can say whose were counted.
        let isClear = waiting.allSatisfy { $0.app == waiting[0].app }
        while ahead.count > 0 && !waiting.isEmpty {
            // An app that gets nothing anyway must not take this away from the others.
            let i = waiting.firstIndex { $0.counts && isProven($0.app) } ?? waiting.firstIndex(where: \.counts) ?? 0
            let key = waiting.remove(at: i)
            if isClear { proven[key.app, default: 0] += 1 }
            ahead.count -= 1
        }
        while let key = waiting.first, time - key.time > Self.patience { drop(0) }
    }

    /// A key was made up, or came to nothing.
    private func drop(_ i: Int) {
        let key = waiting.remove(at: i)
        guard key.counts else { return }
        // One that has got so far may do it again.
        if isProven(key.app) { proof = 64 }
        proven[key.app] = nil
    }
}
