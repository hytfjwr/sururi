/// The text that is shown inline, not yet committed.
public struct Marked: Equatable, Sendable {
    public enum Style: Equatable, Sendable {
        /// Kana as they are typed.
        case typing
        /// A phrase of a conversion.
        case phrase
        /// What the next keys are about.
        case focused
    }

    public struct Segment: Equatable, Sendable {
        public var text: String
        public var style: Style
    }

    public var segments: [Segment] = []
    /// From the start, in UTF-16 units.
    public var cursor = 0

    public init() {}
    init(segments: [Segment], cursor: Int) {
        self.segments = segments
        self.cursor = cursor
    }

    public var isEmpty: Bool { segments.isEmpty }
}

/// The window of choices.
public enum Panel: Sendable {
    case hidden
    /// `next` is the one that Tab selects while none is.
    case suggestions(ChoiceList, selected: Int?, next: Int?)
    case candidates(ChoiceList, selected: Int)
    case ways(Ways)
}

/// What the app layer has to do after a key.
public struct Reply: Sendable {
    /// False: the app gets the key.
    public var handled = true
    /// Text to insert, before `marked` is shown.
    public var commit = ""
    /// Some of `marked` had been typed before this key, together with what is committed.
    public var isPartial = false
    public var marked = Marked()
    public var panel = Panel.hidden
    /// Records of the history for this commit.
    public var rows: [UInt8] = []
    /// A text that other ways to say it are wanted for. They go to `Session.take`.
    public var question: String?
    /// A switch of the input mode to make.
    public var mode: InputMode?
}
