import Foundation
import SururiCore
import SururiStore

/// What the history search shows, without any view: the query, what it has found, the selection and
/// the question before deleting.
@MainActor
final class HistoryModel {
    /// What stands in the middle of an empty list.
    enum Message: Equatable {
        case noRecords, unreadable, loading
        /// Nothing fits this.
        case notFound(String)

        var title: String {
            switch self {
            case .noRecords: "まだ履歴がありません"
            case .notFound(let query): "「\(query)」に合う文はありません"
            case .unreadable: "履歴を読めません"
            case .loading: "読み込み中"
            }
        }

        /// What it means, or what to do now.
        var detail: String? {
            switch self {
            case .noRecords: "確定した文が、ここに新しい順で並びます。"
            case .notFound: "短くするか、別の読みで探してください。"
            case .unreadable: "設定の「履歴」で確かめられます。"
            case .loading: nil
            }
        }
    }

    enum Footer: Equatable {
        case hints
        /// These are not all: the history on disk could not be read.
        case incomplete
        /// Whether to delete this sentence.
        case asking(Sentence)
        /// Deleting did not work.
        case failed
    }

    /// How the last search that was answered went.
    private enum Outcome {
        case waiting
        case answered(queryWasEmpty: Bool)
        case unreadable
    }

    static let firstLimit = 200
    /// More is loaded when the selection or the scrolling is this near the end.
    static let margin = 20
    private static let patience = Duration.milliseconds(300)

    /// Called after any change. The argument says whether to scroll to the selection.
    var onChange: (_ scrolls: Bool) -> Void = { _ in }

    private let store: HistoryStore
    private let dictionary: DictionaryFile
    private(set) var query: QueryText
    private(set) var sentences: [Sentence] = []
    private(set) var selection: Int?
    private(set) var footer = Footer.hints
    /// What the footer says when there is nothing to ask or to tell.
    private var resting = Footer.hints
    /// Counts the changes of `sentences`.
    private(set) var revision = 0

    private var outcome = Outcome.waiting
    private var isSlow = false
    /// False if there are more than those that have been loaded.
    private(set) var isComplete = true
    private var limit = HistoryModel.firstLimit
    /// The next result is that of a new query.
    private var selectsFirst = true
    private var isSearching = false
    /// What a key asked for before the search had an answer.
    private var waiting: (() -> Void)?
    /// Counts openings and closings, so that nothing late comes through.
    private var session = 0

    private(set) var searching: Task<Void, Never>?
    private(set) var deletion: Task<Void, Never>?
    private var isDeleting = false
    private var slowness: Task<Void, Never>?

    init(_ store: HistoryStore, _ dictionary: DictionaryFile) {
        self.store = store
        self.dictionary = dictionary
        query = QueryText(dictionary)
    }

    /// How many have been found. The search stops at its limit, and then there are more. Nil if there are none.
    var count: String? {
        sentences.isEmpty ? nil : sentences.count.formatted(.number.locale(Locale(identifier: "ja_JP"))) + (isComplete ? " 件" : " 件以上")
    }

    var selected: Sentence? { selection.map { sentences[$0] } }

    var message: Message? {
        if !sentences.isEmpty { return nil }
        switch outcome {
        case .waiting: return isSlow ? .loading : nil
        case .answered(let queryWasEmpty): return queryWasEmpty ? .noRecords : .notFound(query.shown)
        case .unreadable: return .unreadable
        }
    }

    // MARK: Opening and closing

    func open() {
        reset()
        slowness = Task { [weak self] in
            try? await Task.sleep(for: Self.patience)
            guard !Task.isCancelled, let self else { return }
            isSlow = true
            onChange(false)
        }
        search()
        onChange(true)
    }

    /// Drops everything that came from the history or was typed.
    func close() {
        reset()
        onChange(true)
    }

    private func reset() {
        session += 1
        searching?.cancel()
        slowness?.cancel()
        query.clear()
        sentences = []
        revision += 1
        selection = nil
        footer = .hints
        resting = .hints
        outcome = .waiting
        isSlow = false
        isComplete = true
        limit = Self.firstLimit
        selectsFirst = true
        isSearching = false
        waiting = nil
        isDeleting = false
    }

    // MARK: Searching

    func edit(_ change: (inout QueryText) -> Void) {
        let before = query.query
        change(&query)
        if query.query != before {
            limit = Self.firstLimit
            selectsFirst = true
            search()
        }
        onChange(false)
    }

    private func search() {
        searching?.cancel()
        isSearching = true
        let text = query.query
        let needle = SearchQuery(text, dictionary: dictionary)
        searching = Task { [weak self, store, limit] in
            let result: SearchResult?
            do {
                result = try await store.search(needle, limit: limit)
            } catch is CancellationError {
                return
            } catch {
                result = nil
            }
            // Cancelled here, on the main actor, means that a newer search has started.
            guard !Task.isCancelled else { return }
            self?.apply(result, queryWasEmpty: text.isEmpty)
        }
    }

    private func apply(_ result: SearchResult?, queryWasEmpty: Bool) {
        slowness?.cancel()
        isSearching = false
        sentences = result?.sentences ?? []
        revision += 1
        isComplete = result?.isComplete ?? true
        outcome = result == nil ? .unreadable : .answered(queryWasEmpty: queryWasEmpty)
        let isNew = selectsFirst
        selectsFirst = false
        selection = sentences.isEmpty ? nil : isNew ? 0 : min(selection ?? 0, sentences.count - 1)
        resting = result?.problem == nil ? .hints : .incomplete
        switch footer {
        // The question is about the sentence that is marked in the list, never about another.
        case .asking(let sentence) where sentence == selected: break
        case .failed: break
        default: footer = resting
        }
        onChange(isNew)
        let action = waiting
        waiting = nil
        action?()
    }

    /// Does something with the selection: now, or as soon as the list belongs to what has been typed.
    func whenAnswered(_ action: @escaping () -> Void) {
        if isSearching { waiting = action } else { action() }
    }

    /// The selection or the scrolling has come to this row.
    func reached(_ row: Int) {
        guard !isComplete, !isSearching, row >= sentences.count - Self.margin else { return }
        limit *= 2
        search()
    }

    // MARK: Selecting

    func select(_ row: Int) {
        guard !sentences.isEmpty else { return }
        let row = min(max(row, 0), sentences.count - 1)
        waiting = nil
        selection = row
        footer = resting
        onChange(true)
        reached(row)
    }

    func move(by rows: Int) {
        guard let selection else { return }
        select(selection + rows)
    }

    // MARK: Deleting

    var isAsking: Bool { if case .asking = footer { true } else { false } }

    func askToDelete() {
        guard let selected, !isDeleting else { return }
        footer = .asking(selected)
        onChange(true)
    }

    /// Takes back the question, the note that deleting did not work, and what has not been done yet.
    func dismiss() {
        waiting = nil
        guard footer != resting else { return }
        footer = resting
        onChange(false)
    }

    func confirmDelete() {
        guard case .asking(let sentence) = footer else { return }
        footer = resting
        isDeleting = true
        deletion = Task { [weak self, store, session] in
            var failed = false
            do {
                try await store.delete(sentence)
            } catch {
                failed = true
            }
            guard let self, self.session == session else { return }
            isDeleting = false
            if failed {
                footer = .failed
                onChange(false)
            } else {
                search()
            }
        }
        onChange(false)
    }
}
