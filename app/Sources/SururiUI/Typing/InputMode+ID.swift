import SururiCore

extension InputMode {
    /// The name of the mode in the Info.plist.
    public var id: String {
        switch self {
        case .hiragana: "com.apple.inputmethod.Japanese"
        case .katakana: "com.apple.inputmethod.Japanese.Katakana"
        case .roman: "com.apple.inputmethod.Roman"
        }
    }

    /// The mode with this name, or the first one.
    public init(id: String) { self = [.katakana, .roman].first { $0.id == id } ?? .hiragana }
}
