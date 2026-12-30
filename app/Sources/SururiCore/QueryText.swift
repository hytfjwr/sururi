/// What is typed into the search of the history. Romaji shows as kana, and the keys are kept, because
/// a search looks for both.
public struct QueryText {
    /// What is finished, in front of the composition being typed.
    private enum Piece {
        case composition(Composition)
        case space
        case character(Character)
    }

    private static let width = WidthRule(digits: .half, symbols: .half)
    private static let pasteLimit = 200

    private let dictionary: DictionaryFile
    private var pieces: [Piece] = []
    private var current: Composition

    /// What to search for: the keys of what was typed, and pasted text as it is. Moving the cursor
    /// does not change it.
    public private(set) var query = ""

    public init(_ dictionary: DictionaryFile) {
        self.dictionary = dictionary
        current = Composition(dictionary)
    }

    public var isEmpty: Bool { pieces.isEmpty && current.isEmpty }

    public var shown: String { line.text }
    public var cursor: Int { line.cursor }

    /// The line as it is shown, and the cursor in it, in UTF-16 units.
    public var line: (text: String, cursor: Int) {
        var out = ""
        for piece in pieces {
            switch piece {
            case .composition(let composition): out += composition.display(Self.width, katakana: false).text
            case .space: out += " "
            case .character(let c): out.append(c)
            }
        }
        // Its waiting keys are half width, unlike in a text that is being written.
        let typed = current.display(Self.width, katakana: false, waiting: .half)
        return (out + typed.text, out.utf16.count + typed.cursor)
    }

    // MARK: Editing

    /// Types a printable ASCII key, 0x21 to 0x7E.
    public mutating func type(_ key: UInt8) {
        guard (0x21...0x7E).contains(key) else { return }
        current.insert(key)
        update()
    }

    public mutating func space() {
        finish()
        addSpace()
        update()
    }

    public mutating func backspace() {
        if current.isEmpty {
            guard case .composition(let composition) = pieces.popLast() else { return update() }
            current = composition
        }
        current.backspace()
        update()
    }

    public mutating func delete() {
        current.delete()
        update()
    }

    public mutating func left() { current.moveLeft() }
    public mutating func right() { current.moveRight() }
    public mutating func home() { current.moveToStart() }
    public mutating func end() { current.moveToEnd() }

    /// Adds text behind what is there. Line breaks and tabs become spaces.
    public mutating func paste(_ text: String) {
        finish()
        for c in text.prefix(Self.pasteLimit) {
            if c.isWhitespace {
                addSpace()
            } else if !c.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
                pieces.append(.character(c))
            }
        }
        update()
    }

    public mutating func clear() {
        pieces = []
        current = Composition(dictionary)
        query = ""
    }

    private mutating func finish() {
        guard !current.isEmpty else { return }
        current.moveToEnd()
        pieces.append(.composition(current))
        current = Composition(dictionary)
    }

    /// Never two in a row, and none at the start.
    private mutating func addSpace() {
        switch pieces.last {
        case nil, .space: return
        default: pieces.append(.space)
        }
    }

    private mutating func update() {
        var out = ""
        for piece in pieces {
            switch piece {
            case .composition(let composition): out += Self.keys(composition)
            case .space: out += " "
            case .character(let c): out.append(c)
            }
        }
        query = out + Self.keys(current)
    }

    private static func keys(_ composition: Composition) -> String {
        String(decoding: composition.allKeys, as: UTF8.self)
    }
}
