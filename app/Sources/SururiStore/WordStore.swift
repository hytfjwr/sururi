import Foundation
import SururiEngine

/// The user dictionary: sealed in a file, in memory for the sessions, changed from the settings.
///
/// A change is in memory at once. All file work happens on one serial queue, in the order it was
/// asked for, and each save writes the whole list.
@MainActor public final class WordStore {
    public enum State: Sendable, Equatable {
        case loading, ready
        /// The file is there but cannot be opened. It stays untouched until `startAnew`.
        case unreadable
        /// The last change is not on disk. It is tried again with the next change and in `close`.
        case failed
    }

    public static let maxCount = 10_000

    /// What the file holds before it is sealed, as a property list.
    private struct Contents: Codable {
        var version: Int
        var words: [Stored]
    }

    private struct Stored: Codable {
        enum Kind: Int, Codable { case word, text }

        var reading: String
        var text: String
        var kind: Kind
        var time: UInt32
    }

    /// What makes two words the same one. When it was registered does not count.
    private struct Identity: Hashable {
        var reading: String
        var text: String
        var kind: UserWord.Kind

        init(_ word: UserWord) {
            reading = word.reading
            text = word.text
            kind = word.kind
        }
    }

    private nonisolated static let version = 1

    public private(set) var state = State.loading
    /// In the order they were registered, oldest first.
    public private(set) var words: [UserWord] = []
    /// The same words, as the engine reads them.
    public private(set) var table = UserTable.empty
    /// Runs after any of the above has changed.
    public var onChange: () -> Void = {}

    private let file: URL
    private let sealer: any Sealer
    private let queue = DispatchQueue(label: "sururi.words", qos: .utility)
    private var isLoading = false
    /// The words that could not be saved. Read and written on `queue` only.
    private nonisolated(unsafe) var unsaved: [UserWord]?

    public init(file: URL, sealer: any Sealer) {
        self.file = file
        self.sealer = sealer
    }

    /// Loads in the background. While the file is unreadable, calling it again tries once more.
    public func start() {
        guard !isLoading, state == .loading || state == .unreadable else { return }
        isLoading = true
        queue.async(qos: .userInitiated, flags: .enforceQoS) {
            let words = self.read()
            let table = Self.table(words ?? [])
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.loaded(words, table) }
            }
        }
        // Another try. Nothing can be taken away while it runs.
        if state == .unreadable {
            state = .loading
            onChange()
        }
    }

    /// Whether words can be changed now. Nothing may overwrite a file that has not been read.
    public var isLoaded: Bool { state == .ready || state == .failed }

    /// Registers a word, in the place of `old` if that is given. The same reading, text and kind is
    /// never there twice. False if it was refused.
    @discardableResult public func put(_ word: UserWord, replacing old: UserWord? = nil) -> Bool {
        guard isLoaded, word.isValid else { return false }
        let identity = Identity(word)
        var changed = words
        if let place = old.flatMap({ old in changed.firstIndex { Identity($0) == Identity(old) } }) {
            changed[place] = word
            // What it has become may be there a second time.
            let others = changed.enumerated().filter { $0.offset == place || Identity($0.element) != identity }
            changed = others.map(\.element)
        } else if let place = changed.firstIndex(where: { Identity($0) == identity }) {
            changed[place] = word
        } else {
            guard changed.count < Self.maxCount else { return false }
            changed.append(word)
        }
        if changed != words { change(to: changed) }
        return true
    }

    /// For pasted lists: skips what is invalid or there already, and saves once. Returns how many
    /// were new.
    @discardableResult public func add(_ new: [UserWord]) -> Int {
        guard isLoaded else { return 0 }
        var changed = words
        var known = Set(words.map(Identity.init))
        for word in new where changed.count < Self.maxCount && word.isValid && known.insert(Identity(word)).inserted {
            changed.append(word)
        }
        let added = changed.count - words.count
        if added > 0 { change(to: changed) }
        return added
    }

    public func remove(_ gone: Set<UserWord>) {
        guard isLoaded else { return }
        let changed = words.filter { !gone.contains($0) }
        if changed.count != words.count { change(to: changed) }
    }

    /// Gives up a file that cannot be opened: takes it away and begins with nothing.
    public func startAnew() {
        guard state == .unreadable else { return }
        state = .ready
        queue.async {
            do {
                try Files.remove(self.file)
            } catch {
                // An empty list takes its place with the next try.
                self.unsaved = []
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { self.saved(false) }
                }
            }
        }
        onChange()
    }

    /// Returns once everything is on disk, as far as that is possible. What could not be saved
    /// before is tried once more.
    public func close() async {
        await withCheckedContinuation { continuation in
            queue.async(qos: .userInitiated, flags: .enforceQoS) {
                let isSaved = self.unsaved.map { self.write($0) }
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        if let isSaved { self.saved(isSaved) }
                    }
                    continuation.resume()
                }
            }
        }
    }

    private func loaded(_ words: [UserWord]?, _ table: UserTable) {
        isLoading = false
        if let words {
            self.words = words
            self.table = table
            state = .ready
        } else {
            state = .unreadable
        }
        onChange()
    }

    private func change(to changed: [UserWord]) {
        words = changed
        table = Self.table(changed)
        queue.async {
            let isSaved = self.write(changed)
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self.saved(isSaved) }
            }
        }
        onChange()
    }

    private func saved(_ isSaved: Bool) {
        let next: State = isSaved ? .ready : .failed
        guard state != next else { return }
        state = next
        onChange()
    }

    /// The words of the file, none if there is no file, or nil if it cannot be opened.
    private nonisolated func read() -> [UserWord]? {
        do {
            guard let sealed = try Files.map(file) else { return [] }
            let contents = try PropertyListDecoder().decode(Contents.self, from: sealer.open(sealed))
            guard contents.version == Self.version else { return nil }
            // Those that are not valid here are kept: a later version may have other limits.
            return contents.words.map {
                UserWord(reading: $0.reading, text: $0.text, kind: $0.kind == .text ? .text : .word, time: $0.time)
            }
        } catch {
            return nil
        }
    }

    /// Runs on `queue`.
    private nonisolated func write(_ words: [UserWord]) -> Bool {
        do {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let stored = words.map {
                Stored(reading: $0.reading, text: $0.text, kind: $0.kind == .text ? .text : .word, time: $0.time)
            }
            let sealed = try sealer.seal(encoder.encode(Contents(version: Self.version, words: stored)))
            try Files.makeDirectory(file.deletingLastPathComponent())
            try Files.replace(file, with: [UInt8](sealed))
            unsaved = nil
            return true
        } catch {
            unsaved = words
            return false
        }
    }

    /// Every empty one is `UserTable.empty` itself: tables are compared by identity, and reading an
    /// empty file changes nothing.
    private nonisolated static func table(_ words: [UserWord]) -> UserTable {
        // The engine takes all that is valid, so it has no reason to refuse.
        guard let table = try? UserTable(words), !table.isEmpty else { return .empty }
        return table
    }
}
