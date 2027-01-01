import Foundation

/// One input context: it takes keys and says what to show and what to commit. It lives on the main
/// thread. It reads no file and no clock of its own.
public final class Session {
    enum Stage {
        case empty
        case composing
        /// A suggestion is selected.
        case choosing(Int)
        case converting(Conversion)
        /// Other ways to say it are wanted or on show.
        indirect case ways(Asked)
    }

    let dictionary: DictionaryFile
    let now: () -> UInt32

    public var past = Past.none {
        didSet {
            composition.context.past = past
            // Something that can still be chosen may have been deleted. What is new in the history comes with
            // the next key: until then the choices are those that the person sees.
            if past.removals != oldValue.removals || past.user !== oldValue.user { renewChoices() }
        }
    }
    public var settings = Settings()
    /// Says which day and hour it is where the person is.
    public var calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        return calendar
    }()
    public private(set) var mode = InputMode.hiragana
    /// A password field: nothing is suggested or recorded.
    public var isPrivate = false {
        didSet {
            guard isPrivate, !oldValue else { return }
            front = .none
            past = .none
            renewChoices()
        }
    }
    /// False in an excluded app or while paused: nothing is recorded.
    public var records = true

    var stage = Stage.empty
    var composition: Composition
    var suggestions = ChoiceList([])
    /// The first suggestion is the text as it is shown already.
    var suggestsTyped = false
    /// The suggestion that Tab selects first. What is shown already needs no choice.
    var firstToChoose: Int? { suggestions.isEmpty ? nil : suggestsTyped ? 1 : 0 }
    /// The phrase in front of the input.
    var front = Front.none
    /// When the last record was written, if the next one may go on with its sentence.
    var openSentence: UInt32? { didSet { if openSentence == nil { held = [] } } }
    /// The record of a number, or of something like a password. It is written once the sentence goes on with words.
    var held: [UInt8] = []
    /// How many digits the text in front ends with.
    var digits = 0
    /// The flag for the space that was typed since then.
    var space: UInt8 = 0

    public init(dictionary: DictionaryFile, now: @escaping () -> UInt32) {
        self.dictionary = dictionary
        self.now = now
        composition = Composition(dictionary)
    }

    var context: Composition.Context {
        .init(past: past, before: front.rightID, now: now(), findsEnglish: settings.findsEnglish)
    }

    public func handle(_ key: KeyPress) -> Reply {
        var reply = Reply()
        var key = key.normalized
        composition.context = context
        if case .empty = stage {
            idle(key, &reply)
        } else {
            if key.control {
                guard let alias = key.alias else { return shown(reply) }
                key = alias
            }
            if key.key == .foreign {
                // The app writes it behind the text.
                commitAll(&reply)
                breakContext()
                reply.handled = false
                return shown(reply)
            }
            press(key, &reply)
        }
        return shown(reply)
    }

    /// A key while something is being typed.
    func press(_ key: KeyPress, _ reply: inout Reply) {
        if key.key == .enter, key.shift, settings.offersWays, !isPrivate, !isAsking { return ask(&reply) }
        switch stage {
        case .empty: break
        case .composing: composing(key, &reply)
        case .choosing(let selected): choosing(selected, key, &reply)
        case .converting(let conversion): converting(conversion, key, &reply)
        case .ways(let asked): choosingWay(asked, key, &reply)
        }
    }

    /// The person clicked on a choice of the panel. A candidate is picked for its phrase, and anything else is
    /// committed.
    public func pick(_ index: Int) -> Reply {
        var reply = Reply()
        switch stage {
        case .composing where suggestions.indices.contains(index), .choosing where suggestions.indices.contains(index):
            stage = .choosing(index)
            commitAll(&reply)
        case .converting(var conversion):
            conversion.pick(index)
            stage = .converting(conversion)
        case .ways(var asked) where asked.ways.all.indices.contains(index):
            asked.choose(index)
            stage = .ways(asked)
            commitAll(&reply)
        default:
            break
        }
        return shown(reply)
    }

    /// The mode was switched from outside. If the new one takes no input, what is shown is committed.
    public func select(_ new: InputMode) -> Reply {
        var reply = Reply()
        if new == .roman { commitAll(&reply) }
        mode = new
        return shown(reply)
    }

    /// Focus is lost: commits what is shown.
    public func commit() -> Reply {
        var reply = Reply()
        // The field shows the text itself, whatever has been chosen.
        if case .ways(let asked) = stage { stage = asked.source }
        commitAll(&reply)
        return shown(reply)
    }

    /// Discards what is being typed.
    public func cancel() -> Reply {
        discard()
        return shown(Reply())
    }

    /// The cursor moved elsewhere: the text in front is no longer what was committed.
    public func breakContext() {
        front = .none
        openSentence = nil
        digits = 0
        if case .empty = stage { composition.followsWord = false }
    }

    /// Ends the composition without committing it.
    func discard() {
        stage = .empty
        composition = Composition(dictionary, context)
        suggestions = ChoiceList([])
        suggestsTyped = false
    }

    func switchMode(_ new: InputMode, _ reply: inout Reply) {
        mode = new
        reply.mode = new
    }

    /// Adds what is on the screen now.
    func shown(_ reply: Reply) -> Reply {
        var reply = reply
        switch stage {
        case .empty:
            break
        case .composing:
            let display = composition.display(settings.width, katakana: mode == .katakana)
            reply.marked = Marked(segments: [.init(text: display.text, style: .typing)], cursor: display.cursor)
            if !suggestions.isEmpty { reply.panel = .suggestions(suggestions, selected: nil, next: firstToChoose) }
        case .choosing(let selected):
            let candidate = suggestions.candidate(selected)
            let text = composition.lead(candidate.text) + candidate.preview
            reply.marked = Marked(segments: [.init(text: text, style: .focused)], cursor: text.utf16.count)
            if !isPrivate { reply.panel = .suggestions(suggestions, selected: selected, next: nil) }
        case .converting(let conversion):
            reply.marked = conversion.marked(lead: composition.lead(conversion.clauses[0].candidate.text))
            reply.panel = conversion.panel
        case .ways(let asked):
            let text = composition.lead(asked.ways.text.utf8) + asked.ways.text
            reply.marked = Marked(segments: [.init(text: text, style: .focused)], cursor: text.utf16.count)
            reply.panel = .ways(asked.ways)
        }
        return reply
    }
}
