import SururiEngine
import Synchronization

/// What predictions read: a large index, and a small one of the rows that are not in it yet.
///
/// Any thread adds rows. Only the store's queue takes them over, which it does in the order they
/// were added, so what it has seen is always a prefix of the pending rows.
final class LiveIndex: Sendable {
    private struct State {
        var main = HistoryIndex.empty
        var recent = HistoryIndex.empty
        var removals = 0
        /// Rows that `main` does not have, oldest first.
        var pending: [UInt8] = []
        /// How much of the front of `pending` the queue has seen.
        var handedBytes = 0
        var handedCount = 0

        mutating func rebuildRecent() {
            if pending.isEmpty {
                recent = .empty
            } else if let next = try? HistoryIndex.empty.adding(pending) {
                recent = next
            }
        }

        mutating func dropHanded() {
            pending.removeFirst(handedBytes)
            handedBytes = 0
            handedCount = 0
        }
    }

    /// Held while an index is built, which `published` is not: reading never waits for that.
    private let state = Mutex(State())
    private let published = Mutex(Past.none)

    var past: Past { published.withLock { $0 } }

    private func publish(_ state: borrowing State) {
        var past = Past(main: state.main, recent: state.recent, removals: state.removals)
        published.withLock { swap(&$0, &past) }
        // The old indexes are freed here, where no reader waits for it.
    }

    /// `then` runs before another thread can add, so what it enqueues keeps the order of the rows.
    func add(_ rows: [UInt8], then: () -> Void) {
        state.withLock { state in
            state.pending += rows
            state.rebuildRecent()
            publish(state)
            then()
        }
    }

    /// Notes on the queue that it has seen the next rows.
    func hand(bytes: Int, records: Int) {
        state.withLock {
            $0.handedBytes += bytes
            $0.handedCount += records
        }
    }

    var handedCount: Int { state.withLock { $0.handedCount } }

    /// Takes the rows that the queue has seen into the large index. Called on the queue.
    func merge() {
        let (main, rows) = state.withLock { ($0.main, Array($0.pending[..<$0.handedBytes])) }
        // Built without the lock: rows added meanwhile stay pending.
        guard !rows.isEmpty, let next = try? main.adding(rows) else { return }
        state.withLock { state in
            state.main = next
            state.dropHanded()
            state.rebuildRecent()
            publish(state)
        }
    }

    /// Puts a new large index in place, which holds the rows that the queue has seen. `removes` says that
    /// some that were there may be missing.
    func replaceMain(_ main: HistoryIndex, removes: Bool) {
        state.withLock { state in
            state.main = main
            if removes { state.removals += 1 }
            state.dropHanded()
            state.rebuildRecent()
            publish(state)
        }
    }
}
