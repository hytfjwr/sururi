import Foundation
import SururiEngine

/// What can be told of something that is to be registered.
enum WordRules {
    /// The longest that is taken for a name.
    private static let longest = 20
    /// What stands in names besides letters and digits.
    private static let marks: Set<Character> = [" ", "\u{3000}", "・", "-", ".", "'", "’", "&", "+", "#", "/", "=", "＝"]

    /// What the person most likely wants. A name finds its place in every sentence. An address, a number or a
    /// greeting behind a short reading would only be in the way there.
    static func kind(reading: String, text: String) -> UserWord.Kind {
        guard let first = text.first, first.isLetter, text.count <= longest,
              text.allSatisfy({ $0.isLetter || $0.isNumber || marks.contains($0) }), !hasNumberWithDashes(text),
              !isShort(reading, for: text)
        else { return .text }
        return .word
    }

    /// As in a telephone number or the number of a house.
    private static func hasNumberWithDashes(_ text: String) -> Bool {
        text.range(of: "[0-9０-９][-−‐–ー][0-9０-９]", options: .regularExpression) != nil
    }

    /// Whether the reading leaves out a part of the text. Each kana and kanji is read as one kana at least, and
    /// letters behind letters are the same ones.
    private static func isShort(_ reading: String, for text: String) -> Bool {
        if reading.allSatisfy(\.isASCII) { return UserWord.normalized(text) != UserWord.normalized(reading) }
        return reading.count < text.lazy.filter { !$0.isASCII && $0.isLetter }.count
    }
}

/// Registered words as lines of text: the reading, a tab, the word, a tab, the kind. Other input methods
/// write lists that begin with the same two, so those can be read as well.
enum WordLines {
    private static let word = "単語"
    private static let text = "定型文"
    /// How some lists mark what must never be suggested.
    private static let unwanted = "抑制単語"

    static func write(_ words: [UserWord]) -> String {
        words.map { [$0.reading, escaped($0.text), $0.kind == .word ? word : text].joined(separator: "\t") + "\n" }.joined()
    }

    /// Leaves out the lines that cannot be registered, and the head of a list.
    static func read(_ lines: String, time: UInt32) -> [UserWord] {
        UserWord.cleaned(lines).split(whereSeparator: \.isNewline).compactMap { line in
            let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard columns.count >= 2, let reading = UserWord.normalized(columns[0]) else { return nil }
            var word = UserWord(reading: reading, text: columns[1], kind: .word, time: time)
            switch columns.count > 2 ? columns[2] : "" {
            case unwanted: return nil
            case Self.word: word.text = unescaped(word.text)
            case text: (word.text, word.kind) = (unescaped(word.text), .text)
            // Others begin their heads like this.
            case _ where line.hasPrefix("#") || line.hasPrefix("!"): return nil
            default: word.kind = WordRules.kind(reading: reading, text: word.text)
            }
            return word.isValid ? word : nil
        }
    }

    // Not by characters: a voice mark behind the n of \n would make one of the two.

    private static func escaped(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        for c in text.unicodeScalars {
            switch c {
            case "\\": out.append(contentsOf: ["\\", "\\"])
            case "\t": out.append(contentsOf: ["\\", "t"])
            case "\n": out.append(contentsOf: ["\\", "n"])
            default: out.append(c)
            }
        }
        return String(out)
    }

    private static func unescaped(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        var isMarked = false
        for c in text.unicodeScalars {
            if isMarked {
                out.append(c == "n" ? "\n" : c == "t" ? "\t" : c)
                isMarked = false
            } else if c == "\\" {
                isMarked = true
            } else {
                out.append(c)
            }
        }
        return String(out)
    }
}
