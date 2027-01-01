/// What the keys are turned into.
public enum InputMode: Equatable, Sendable {
    case hiragana, katakana, roman
}

/// What the person has set.
public struct Settings: Equatable, Sendable {
    public var width = WidthRule()
    /// Tell English words among the romaji by themselves.
    public var findsEnglish = true
    /// Suggest while typing.
    public var suggests = true
    /// A space outside of a composition is full width; shift gives the other one.
    public var fullWidthSpace = true
    /// Shift and Enter offer other ways to say what has been typed. Otherwise they are Enter.
    public var offersWays = false

    public init() {}
}
