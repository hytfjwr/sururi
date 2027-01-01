/// Another way to say a text.
public struct Way: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The same in polite Japanese.
        case polite
        case english
        /// A name for a part of a program.
        case name
    }

    public var text: String
    public var kind: Kind
    /// What the English says once it has been turned back into Japanese. It shows a mistake to those who would not
    /// see it in the English.
    public var meaning: String?

    public init(_ text: String, _ kind: Kind, meaning: String? = nil) {
        self.text = text
        self.kind = kind
        self.meaning = meaning
    }
}

/// The ways to say a text. They come one after the other, because it takes time to make them.
public struct Ways: Equatable, Sendable {
    public var text: String
    public var all: [Way]
    public var selected = 0
    /// Whether no more will come.
    public var isComplete: Bool

    public init(_ text: String, _ all: [Way] = [], isComplete: Bool = false) {
        self.text = text
        self.all = all
        self.isComplete = isComplete
    }

    /// Whether it is certain that there is none.
    public var isInVain: Bool { isComplete && all.isEmpty }
}
