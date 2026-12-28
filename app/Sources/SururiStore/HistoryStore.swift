import Foundation
import SururiEngine
import Synchronization

/// The history: everything committed, kept compressed and encrypted on disk, with the indexes that
/// predictions read.
///
/// All file work happens on one serial queue, in the order it was asked for. What other threads
/// read is behind locks.
public final class HistoryStore: Sendable {
    public enum State: Sendable, Equatable {
        case loading, ready
        /// The files or their key are not as they should be. Nothing is deleted or written until
        /// the person decides on `deleteAll`.
        case unreadable
        /// The key is there, but the system does not give it out: the person may have said no. It is
        /// tried again when they want to see the history, and before the process ends.
        case locked
        /// Loading, saving or keeping to the limits failed. It is tried again.
        case failed
        /// Another process has the history. Nothing is read or written before that ends.
        case taken
    }

    /// What to keep. Nil means no limit.
    public struct Limits: Sendable, Equatable {
        public var count: Int?
        /// The greatest age of a record.
        public var seconds: Int?

        public init(count: Int? = nil, seconds: Int? = nil) {
            self.count = count
            self.seconds = seconds
        }
    }

    /// What the settings window shows.
    private struct Status: Equatable {
        var state = State.loading
        var count = 0
        var oldest: UInt32?
        var size = 0
        var damaged = 0
        var hasLeftovers = false
    }

    private struct Shared {
        var limits: Limits
        var status = Status()
        var onChange: (@Sendable () -> Void)?
    }

    /// What only the queue touches.
    struct Disk {
        /// Held from before anything is read.
        var lock: Lock?
        /// Loading has been tried.
        var loaded = false
        /// Why it did not work. Nothing is written then.
        var problem: StoreError?
        /// When loading, or making the first files, was tried. Nil lets the next try come at once.
        var lastTry: UInt32?
        /// Nil until there is something to write.
        var generation: Generation?
        /// Rows that are not written yet.
        var unsaved: [UInt8] = []
        var unsavedCount = 0
        var saveFailed = false
        var retryScheduled = false
        /// How often it has been tried again since all was well.
        var retries = 0
        /// What was the newest record has been deleted, so the next one has nothing to carry on.
        var isCut = false
        var damaged = 0
        var syncScheduled = false
        var limitsApplied: UInt32 = 0
        var limitsFailed = false
        /// The person has set them, and they have not been kept to since.
        var limitsAreNew = false
        /// Keys, and the files of each, that are of no use any more and could not be removed yet.
        var leftovers: Set<[UInt8]> = []
        /// One for each time that the records were numbered anew.
        var renumberings: [Renumbering] = []

        var count: Int { (generation?.count ?? 0) + unsavedCount }
    }

    /// New recent records that are taken into the large index together. That needs the memory of a
    /// second one for a moment, and the small index is built anew with every commit until then.
    static let mergeAt = 1024

    let directory: URL
    let keys: any KeyKeeper
    let seed: [UInt8]
    let now: @Sendable () -> UInt32
    let patience: Patience
    let queue = DispatchQueue(label: "sururi.history", qos: .utility)
    let live = LiveIndex()
    private let shared: Mutex<Shared>
    /// Read and written on `queue` only.
    nonisolated(unsafe) var disk = Disk()

    /// `seed` is the compression dictionary of a new history.
    public convenience init(
        directory: URL, keys: any KeyKeeper, seed: [UInt8], limits: Limits = Limits(),
        now: @escaping @Sendable () -> UInt32
    ) {
        self.init(directory: directory, keys: keys, seed: seed, limits: limits, patience: Patience(), now: now)
    }

    init(
        directory: URL, keys: any KeyKeeper, seed: [UInt8], limits: Limits, patience: Patience,
        now: @escaping @Sendable () -> UInt32
    ) {
        self.directory = directory
        self.keys = keys
        self.seed = seed
        self.now = now
        self.patience = patience
        shared = Mutex(Shared(limits: limits))
    }

    /// Loads in the background. `past` and `add` work before it is done.
    public func start() {
        queue.async(qos: .userInitiated, flags: .enforceQoS) { self.ensureLoaded() }
        watchLimits()
    }

    public var past: Past { live.past }

    /// Takes one or more records. Predictions have them at once; they are written soon after.
    public func add(_ rows: [UInt8]) {
        guard !rows.isEmpty, let records = try? HistoryRows.count(rows) else { return }
        live.add(rows) {
            queue.async { self.take(rows, records: records) }
        }
    }

    public var limits: Limits {
        get { shared.withLock { $0.limits } }
        set {
            shared.withLock { $0.limits = newValue }
            queue.async {
                self.disk.limitsAreNew = true
                guard self.disk.loaded else { return }
                self.applyLimits()
                self.report()
            }
        }
    }

    public var state: State { shared.withLock { $0.status.state } }
    /// The number of records.
    public var count: Int { shared.withLock { $0.status.count } }
    /// The time of the oldest record.
    public var oldest: UInt32? { shared.withLock { $0.status.oldest } }
    /// Bytes on disk.
    public var size: Int { shared.withLock { $0.status.size } }
    /// Blocks, records and holes that could not be read.
    public var damaged: Int { shared.withLock { $0.status.damaged } }
    /// Something that has been deleted from the history is still on disk, encrypted, or its key is
    /// still there. Removing it is tried again and again.
    public var hasLeftovers: Bool { shared.withLock { $0.status.hasLeftovers } }

    /// Runs on the main queue after any of the above has changed.
    public var onChange: (@Sendable () -> Void)? {
        get { shared.withLock { $0.onChange } }
        set { shared.withLock { $0.onChange = newValue } }
    }

    /// Returns once everything added before is on disk, as far as that is possible.
    public func flush() async { await flush(isLast: false) }

    /// The same before the process ends. What did not work before is tried once more, whatever the
    /// reason was and however short a time ago, because what is not written now is lost.
    public func close() async { await flush(isLast: true) }

    private func flush(isLast: Bool) async {
        await withCheckedContinuation { continuation in
            queue.async(qos: .userInitiated, flags: .enforceQoS) {
                if isLast, !self.disk.unsaved.isEmpty {
                    self.disk.lastTry = nil
                    self.ensureLoaded(isWanted: true, patience: self.patience.last)
                } else {
                    self.ensureLoaded()
                }
                self.save()
                if isLast { self.removeLeftovers() }
                try? self.disk.generation?.syncJournal()
                self.report()
                continuation.resume()
            }
        }
    }

    /// The matching sentences, newest first. If the history could not be loaded, only those that wait to
    /// be saved can be found, and the result has the reason. If there are none, it is thrown.
    public func search(_ query: SearchQuery, limit: Int) async throws -> SearchResult {
        let (snapshot, problem) = try await onQueue {
            self.ensureLoaded(isWanted: true)
            return (try self.snapshot(), self.disk.problem)
        }
        try Task.checkCancellation()
        var result = try snapshot.search(query, limit: limit)
        if result.sentences.isEmpty, let problem { throw problem }
        result.problem = problem
        return result
    }

    func onQueue<T: Sendable>(_ body: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            queue.async(qos: .userInitiated, flags: .enforceQoS) {
                continuation.resume(with: Result { try body() })
            }
        }
    }

    /// Notes what there is now for the other threads. Everything on the queue ends with this.
    func report() {
        retryLater()
        var status = Status()
        if disk.loaded {
            status.state = switch disk.problem {
            case .unreadable: .unreadable
            case .locked: .locked
            case .failed: .failed
            case .taken: .taken
            case nil: disk.saveFailed || disk.limitsFailed ? .failed : .ready
            }
        }
        status.count = disk.count
        var oldest = disk.generation?.blocks.map(\.oldest).min() ?? .max
        for rows in [disk.generation?.journalRows ?? [], disk.unsaved] {
            for record in Rows.records(rows) { oldest = min(oldest, record.time) }
        }
        status.oldest = status.count == 0 ? nil : oldest
        status.size = disk.generation?.size ?? 0
        status.damaged = disk.damaged
        status.hasLeftovers = !disk.leftovers.isEmpty
        let onChange: (@Sendable () -> Void)? = shared.withLock {
            if $0.status == status { return nil }
            $0.status = status
            return $0.onChange
        }
        if let onChange { DispatchQueue.main.async(execute: onChange) }
    }
}
