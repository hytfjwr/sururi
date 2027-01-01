import Foundation
import SururiEngine

/// The user dictionary: sealed in a file, in memory for the sessions, changed from the settings.
///
/// A change is in memory at once. All file work happens on one serial queue, in the order it was
/// asked for, and each save writes the whole list. For a moment after an update two processes have
/// the file, so a save makes the change to the list that is there by then.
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

    /// What the person has asked for.
    private enum Change: Sendable {
        case put(UserWord, replacing: UserWord?)
        case add([UserWord])
        case remove(Set<Identity>)

        func made(to words: [UserWord]) -> [UserWord] {
            var changed = words
            switch self {
            case .put(let word, let old):
                let identity = Identity(word)
                if let place = old.flatMap({ old in changed.firstIndex { Identity($0) == Identity(old) } }) {
                    changed[place] = word
                    // What it has become may be there a second time.
                    let others = changed.enumerated().filter { $0.offset == place || Identity($0.element) != identity }
                    changed = others.map(\.element)
                } else if let place = changed.firstIndex(where: { Identity($0) == identity }) {
                    changed[place] = word
                } else {
                    changed.append(word)
                }
            case .add(let new):
                var known = Set(words.map(Identity.init))
                changed += new.filter { known.insert(Identity($0)).inserted }
            case .remove(let gone):
                changed.removeAll { gone.contains(Identity($0)) }
            }
            return changed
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
    /// Seconds to wait for another process that is saving.
    private let patience: Double
    let queue = DispatchQueue(label: "sururi.words", qos: .utility)
    private var isLoading = false
    /// How many changes have been made here.
    private var made = 0
    /// What the file holds as far as it is known here, and which file that is. Read and written on
    /// `queue` only, like the two below.
    private nonisolated(unsafe) var known: (words: [UserWord], mark: Files.Mark?) = ([], nil)
    /// How many of the changes that have been made here are in it.
    private nonisolated(unsafe) var saved = 0
    /// Those that are not. Nil if there is nothing to save.
    private nonisolated(unsafe) var unsaved: [Change]?

    public init(file: URL, sealer: any Sealer, patience: Double = 2) {
        self.file = file
        self.sealer = sealer
        self.patience = patience
    }

    /// Loads in the background. While the file is unreadable, calling it again tries once more.
    public func start() {
        guard !isLoading, state == .loading || state == .unreadable else { return }
        isLoading = true
        queue.async(qos: .userInitiated, flags: .enforceQoS) {
            let words = try? self.read()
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
        let change = Change.put(word, replacing: old)
        let changed = change.made(to: words)
        guard changed.count <= max(Self.maxCount, words.count) else { return false }
        if changed != words { make(change, changed) }
        return true
    }

    /// For pasted lists: skips what is invalid or there already, and saves once. Returns how many
    /// were new.
    @discardableResult public func add(_ new: [UserWord]) -> Int {
        guard isLoaded else { return 0 }
        let room = max(0, Self.maxCount - words.count)
        let added = Array(Change.add(new.filter(\.isValid)).made(to: words).dropFirst(words.count).prefix(room))
        if !added.isEmpty { make(.add(added), words + added) }
        return added.count
    }

    public func remove(_ gone: Set<UserWord>) {
        guard isLoaded else { return }
        let change = Change.remove(Set(gone.map(Identity.init)))
        let changed = change.made(to: words)
        if changed.count != words.count { make(change, changed) }
    }

    /// Takes in what another process has changed.
    public func refresh() {
        guard isLoaded else { return }
        queue.async {
            // The next save looks for itself.
            guard self.unsaved == nil, (try? self.readAgain()) == true else { return }
            self.tell(isSaved: true)
        }
    }

    /// Gives up a file that cannot be opened: takes it away and begins with nothing.
    public func startAnew() {
        guard state == .unreadable else { return }
        state = .ready
        queue.async {
            // Should it stay, the next save may write over it.
            self.known.mark = try? Files.mark(self.file)
            do {
                try Files.remove(self.file)
            } catch {
                // An empty list takes its place with the next try.
                self.unsaved = []
                self.tell(isSaved: false)
            }
        }
        onChange()
    }

    /// Returns once everything is on disk, as far as that is possible. What could not be saved
    /// before is tried once more.
    public func close() async {
        await withCheckedContinuation { continuation in
            queue.async(qos: .userInitiated, flags: .enforceQoS) {
                if self.unsaved != nil { self.save() }
                DispatchQueue.main.async { continuation.resume() }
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

    private func make(_ change: Change, _ changed: [UserWord]) {
        words = changed
        table = Self.table(changed)
        made += 1
        queue.async {
            self.unsaved = (self.unsaved ?? []) + [change]
            self.save()
        }
        onChange()
    }

    /// `words` are what the file holds now, with the first `count` changes that have been made here.
    private func hear(_ isSaved: Bool, _ words: [UserWord], _ count: Int) {
        let next: State = isSaved ? .ready : .failed
        var isNew = state != next
        state = next
        // While others are on their way, the last of them will tell.
        if isSaved && count == made && words != self.words {
            self.words = words
            table = Self.table(words)
            isNew = true
        }
        if isNew { onChange() }
    }

    // MARK: On `queue`

    private nonisolated func tell(isSaved: Bool) {
        let (words, count) = (known.words, saved)
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.hear(isSaved, words, count) }
        }
    }

    /// The words of the file, or those that are known if there is none. Throws if it cannot be opened.
    @discardableResult private nonisolated func read() throws -> [UserWord] {
        // If another takes its place meanwhile, it is read again before the next save.
        let mark = try Files.mark(file)
        guard let sealed = try Files.map(file) else { return known.words }
        let contents = try PropertyListDecoder().decode(Contents.self, from: sealer.open(sealed))
        guard contents.version == Self.version else { throw StoreError.unreadable }
        // Those that are not valid here are kept: a later version may have other limits.
        let words = contents.words.map {
            UserWord(reading: $0.reading, text: $0.text, kind: $0.kind == .text ? .text : .word, time: $0.time)
        }
        known = (words, mark)
        return words
    }

    /// Whether there was another file than the known one. If there is none, what is known stays.
    private nonisolated func readAgain() throws -> Bool {
        guard let mark = try Files.mark(file), mark != known.mark else { return false }
        try read()
        return true
    }

    private nonisolated func save() {
        do {
            let folder = file.deletingLastPathComponent()
            try Files.makeDirectory(folder)
            // Between reading and writing no other process may write. If one takes long, the change waits for
            // the next try, because it would write over what that one has.
            let lock: Lock?
            do {
                lock = try Lock(folder, patience: patience)
            } catch StoreError.failed {
                // Not every file system can do it.
                lock = nil
            }
            defer { withExtendedLifetime(lock) {} }
            _ = try readAgain()
            let changes = unsaved ?? []
            let words = changes.reduce(known.words) { $1.made(to: $0) }
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .binary
            let stored = words.map {
                Stored(reading: $0.reading, text: $0.text, kind: $0.kind == .text ? .text : .word, time: $0.time)
            }
            let sealed = try sealer.seal(encoder.encode(Contents(version: Self.version, words: stored)))
            known = (words, try Files.replace(file, with: [UInt8](sealed)).mark)
            saved += changes.count
            unsaved = nil
            tell(isSaved: true)
        } catch {
            tell(isSaved: false)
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
