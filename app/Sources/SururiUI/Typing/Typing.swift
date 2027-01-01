import AppKit
import SururiCore
import SururiStore

/// The window of choices, as far as typing needs it.
@MainActor
protocol ChoiceWindow: AnyObject {
    var onPick: (Int) -> Void { get set }
    func show(_ choices: Panel, at anchor: TextPlace, level: Int)
    func hide()
}

extension CandidateWindow: ChoiceWindow {}

/// Carries the keys of one text field to its session, and what comes out to the field, the history
/// and the window of choices.
@MainActor
public final class Typing {
    private let method: InputMethod
    private let client: any TextClient
    private let session: Session
    private let use: Use
    /// The app of the field, once it has said which one it is.
    private var app: String?
    /// What the field shows inline.
    private var marked = Marked()
    /// Choices that wait to be shown.
    private var waiting: Panel?
    /// Whether the window of choices is open for this field.
    private var isOpen = false
    /// Where the window is. Nil once the text that it is at has ended.
    private var place: Place?
    /// Whether the field has the focus.
    private(set) var isActive = false
    /// Whether the keys come from the person. If not, nothing that was typed elsewhere is shown to the app.
    private var isTrusted = true
    /// Whether a text is being typed.
    var isTyping: Bool { !marked.isEmpty }
    /// Told of every key of the session, and of what came of it.
    var onKey: ((KeyPress.Key, Reply) -> Void)?
    /// What a practice remembers, in place of the history.
    private var practised = HistoryIndex.empty
    /// Counts what has been handed to the field. An app may move the focus while it takes something,
    /// and then the next call comes before the one before it is over.
    private var turns = 0
    /// Finds other ways to say what has been typed, for as long as they are wanted.
    private(set) var asking: Task<Void, Never>?

    /// What a field is for.
    enum Use {
        case app
        /// In a window of Sururi's own. What is typed there is for Sururi and does not go into the history.
        case own
        /// The same for the reading of a word: nothing is to be made of the kana.
        case reading
        /// The practice of the welcome, which is the same for everybody. It does not know the history, and what
        /// is typed there comes back only there.
        case practice
    }

    private struct Place {
        /// The character that the window is at, and where that is.
        var index: Int
        var text: TextPlace
        var level: Int
    }

    public convenience init(_ method: InputMethod, _ client: any TextClient) {
        self.init(method, client, .app)
    }

    init(_ method: InputMethod, _ client: any TextClient, _ use: Use) {
        self.method = method
        self.client = client
        self.use = use
        session = Session(dictionary: method.dictionary) { InputMethod.now }
    }

    // MARK: From the field

    /// Takes a key. False means that the app gets it.
    public func handle(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        if use == .app {
            findApp()
            isTrusted = method.keys.trusts(event, in: app ?? "")
        }
        guard let key = KeyPress(event) else {
            excuse()
            // A shortcut of the app works on finished text, and may change what is around it.
            commit()
            session.breakContext()
            return false
        }
        prepare()
        let keys = strayKeys
        let reply = session.handle(key)
        if !reply.handled { excuse() }
        take(reply, keys)
        onKey?(key.key, reply)
        return reply.handled
    }

    private func excuse() { if use == .app { method.keys.excuse() } }

    public func activate() {
        isActive = true
        // The cursor may be anywhere now.
        session.breakContext()
        method.activated(self)
    }

    public func deactivate() {
        commit()
        hide()
        isActive = false
        method.deactivated(self)
    }

    /// Commits what is shown.
    public func commit() {
        guard !marked.isEmpty else { return }
        checkRecording()
        let keys = strayKeys
        take(session.commit(), keys)
    }

    /// The reading of an abbreviation is its keys.
    private var strayKeys: String? { use == .reading ? session.strayKeys : nil }

    /// The system has switched the mode.
    public func select(_ mode: InputMode) {
        guard mode != session.mode else { return }
        checkRecording()
        take(session.select(mode))
    }

    public func hide() {
        waiting = nil
        place = nil
        if isOpen { method.choices.hide() }
        isOpen = false
    }

    public func menu() -> NSMenu { method.menu(obstacle) }

    public func openHistory() {
        commit()
        method.openHistory(for: self)
    }

    /// Registers something, which is most often what is selected in the field.
    public func registerWord() {
        commit()
        method.registerWord(method.isSecure() ? nil : client.selection)
    }

    /// Why nothing that is typed here is recorded, apart from the switch in the menu.
    var obstacle: Obstacle? {
        if method.isSecure() { return .password }
        findApp()
        // One that does not say which it is may be one that is left out.
        guard let app else { return .unknown }
        // The panels for opening and saving belong to an app of their own. What is typed there counts
        // for the one in front too.
        let excluded = method.preferences.excludedApps
        let isExcluded = [app, method.front()].contains { $0.map(excluded.contains) == true }
        return isExcluded ? .excluded : nil
    }

    enum Obstacle { case password, excluded, unknown }

    private func findApp() {
        if app == nil { app = client.app.flatMap { $0.isEmpty ? nil : $0 } }
    }

    func isOfSameApp(as other: Typing) -> Bool {
        findApp()
        other.findApp()
        return app != nil && app == other.app
    }

    /// Puts text into the field that was not typed.
    func insert(_ text: String) {
        commit()
        client.insert(text)
        session.breakContext()
    }

    /// What comes next has nothing to do with what is there now.
    func startOver() {
        commit()
        session.breakContext()
    }

    /// Lets a practice remember what these keys would write in one go, and nothing else if it is `alone`.
    func remember(_ keys: String, alone: Bool) {
        let other = Session(dictionary: method.dictionary) { InputMethod.now }
        other.settings.suggests = false
        for key in keys.utf8 { _ = other.handle(KeyPress(.character(key))) }
        _ = other.handle(KeyPress(.space))
        if alone { practised = .empty }
        practise(other.handle(KeyPress(.enter)).rows)
    }

    private func practise(_ rows: [UInt8]) { if let more = try? practised.adding(rows) { practised = more } }

    // MARK: To the field

    /// A key comes: takes over how things are now.
    private func prepare() {
        if marked.isEmpty {
            session.settings = use == .practice ? Settings() : method.preferences.session
            if use == .reading { session.settings.suggests = false }
            if use == .reading || method.maker == nil { session.settings.offersWays = false }
            session.records = true
        }
        checkRecording()
        session.isPrivate = method.isSecure()
        session.past = session.isPrivate || !isTrusted ? .none : past
    }

    private var past: Past {
        var past = method.past
        if use == .practice { (past.main, past.recent) = (.empty, practised) }
        return past
    }

    /// A text of which any part was typed where nothing may be recorded is not, whatever comes later.
    private func checkRecording() {
        if session.records { session.records = mayRecord }
    }

    private var mayRecord: Bool {
        switch use {
        case .app: method.preferences.recordsHistory && obstacle == nil
        case .practice: !method.isSecure()
        case .own, .reading: false
        }
    }

    private func record(_ rows: [UInt8]) {
        if use == .practice {
            practise(rows)
        } else if isTrusted {
            method.record(rows)
        } else {
            // What comes next must not go on from what is not there.
            session.breakContext()
        }
    }

    /// `keys` go to the field in place of what is committed.
    private func take(_ reply: Reply, _ keys: String? = nil) {
        turns += 1
        let turn = turns
        // The system is told in any case, unless another call has changed the mode again.
        defer { if let mode = reply.mode, mode == session.mode { client.select(mode) } }
        if !reply.rows.isEmpty { record(reply.rows) }
        if !reply.commit.isEmpty {
            // The key may have begun the next text. What holds for that is how things were when it came.
            let mayRecord = mayRecord
            client.insert(keys ?? reply.commit)
            guard turn == turns else { return }
            marked = Marked()
            if !reply.isPartial { session.records = mayRecord }
            checkRecording()
        }
        if reply.marked != marked {
            marked = reply.marked
            client.mark(marked)
            guard turn == turns else { return }
        }
        // There is one of this for every field, and an index that has been replaced is to go.
        if marked.isEmpty { session.past = .none }
        show(reply.panel)
        if let question = reply.question {
            ask(question)
        } else if !session.isAsking {
            asking?.cancel()
            asking = nil
        }
    }

    /// Has other ways to say a text made, and shows them as they come.
    private func ask(_ text: String) {
        asking?.cancel()
        asking = Task { [weak self, maker = method.maker] in
            var all: [Way] = []
            await maker?.find(text) {
                all = $0
                self?.take(all, for: text, isAll: false)
            }
            self?.take(all, for: text, isAll: true)
        }
    }

    private func take(_ ways: [Way], for text: String, isAll: Bool) {
        // Nobody waits for them any more.
        if Task.isCancelled { return }
        take(session.take(ways, for: text, isAll: isAll))
    }

    /// Shows the choices once the app has its answer, and only the last ones if keys come fast. The
    /// window takes longer than all the rest.
    private func show(_ panel: Panel) {
        let isScheduled = waiting != nil
        if case .hidden = panel {
            place = nil
            if !isOpen && !isScheduled { return }
        }
        waiting = panel
        if !isScheduled { DispatchQueue.main.async { [weak self] in self?.showWaiting() } }
    }

    private func showWaiting() {
        guard let panel = waiting else { return }
        waiting = nil
        if case .hidden = panel { return hide() }
        let turn = turns
        let place = findPlace(panel)
        // Other calls come in while the app is asked. The text may have ended, or gone on.
        if marked.isEmpty { self.place = nil }
        guard turn == turns else { return }
        guard choicesAreCurrent else { return hide() }
        method.choices.onPick = { [weak self] in self?.pick($0) }
        method.choices.show(panel, at: place.text, level: place.level)
        isOpen = true
    }

    /// A password that has begun since they were made is no place for what the history suggests, and
    /// what has been deleted must not come back.
    private var choicesAreCurrent: Bool {
        session.isPrivate || !isTrusted || (!method.isSecure() && session.past.removals == method.store.past.removals
            && session.past.user === method.words.table)
    }

    private func pick(_ index: Int) {
        // Until it has been drawn anew, the window shows what was there before the last key.
        guard waiting == nil else { return }
        // The next key brings others.
        guard choicesAreCurrent else { return hide() }
        checkRecording()
        take(session.pick(index))
    }

    /// The place of the text that the choices are for. It is asked for until the app tells it, and then
    /// kept, because some apps give another answer while the text changes.
    private func findPlace(_ panel: Panel) -> Place {
        let index = marked.focus
        let end = max(0, marked.length - 1)
        var place = place ?? Place(index: -1, text: Self.somewhere, level: client.level)
        var isNew = false
        if place.index != index, let text = client.place(at: index) {
            place.index = index
            place.text = text
            isNew = true
        }
        let isForAll = switch panel {
        case .suggestions, .ways: true
        case .candidates, .hidden: false
        }
        if isForAll, !(isNew && index == end), let last = client.place(at: end) {
            // The text may go on in another line. The window must not cover it.
            place.text.stretch(to: last)
        }
        self.place = place
        return place
    }

    /// For apps that do not tell where their text is.
    private static var somewhere: TextPlace {
        let visible = NSScreen.main?.visibleFrame ?? .zero
        return TextPlace(NSRect(x: visible.midX, y: visible.minY + visible.height / 4, width: 0, height: 0))
    }
}
