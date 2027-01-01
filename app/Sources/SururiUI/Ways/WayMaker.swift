import Foundation
import SururiCore

/// Says a text in other ways. Whatever does it runs on this Mac.
protocol WayMaker: Sendable {
    /// The same in polite Japanese. There are two manners, 0 and 1, because neither is always right.
    func polite(_ text: String, _ manner: Int) async throws -> String?
    /// The most free one first, and the most literal one last.
    func english(_ text: String) async throws -> [String]
    /// Names that a part of a program could have.
    func names(_ text: String) async throws -> [String]
    /// What a text in English says, in Japanese.
    func meaning(_ english: String) async throws -> String?
}

extension WayMaker {
    /// Tells of the ways that have been found, each time that there are more of them or that more is known about them.
    /// What cannot be made is left out.
    func find(_ text: String, _ tell: @MainActor ([Way]) -> Void) async {
        var ways: [Way] = []
        let isPhrase = Phrase.isName(text)
        if !isPhrase, !Phrase.isPolite(text) {
            // Nobody waits for the rest once it has been cancelled.
            for manner in 0...1 where !Task.isCancelled {
                guard let answer = try? await polite(text, manner) else { continue }
                let way = Way(Phrase.ending(answer, like: text), .polite)
                if way.text == text || ways.contains(way) { continue }
                ways.append(way)
                await tell(ways)
            }
        }
        if Task.isCancelled { return }
        async let some = try? english(text)
        async let names = isPhrase ? try? names(text) : nil
        let (english, short) = await (some ?? [], names ?? [])
        // Beside a name one is enough.
        ways += (short.isEmpty ? english : english.suffix(1)).map { Way($0, .english) } + short.map { Way($0, .name) }
        await tell(ways)
        for i in ways.indices where ways[i].kind == .english && !Task.isCancelled {
            ways[i].meaning = try? await meaning(ways[i].text)
            await tell(ways)
        }
    }
}

/// What kind of text it is, as far as its words tell.
enum Phrase {
    private static let politeEnds = [
        "です", "ます", "ません", "ました", "でした", "ください", "ましょう", "でしょう", "ですか", "ますか", "ませんか", "ましたか",
        "でしたか", "ましょうか", "でしょうか", "ですね", "ますね", "ましたね", "ですよ", "ますよ",
    ]
    private static let sentenceEnds = ["ます", "です", "た", "ません", "ください", "ね", "よ", "な", "て"]
    private static let links = ["の", "を", "済み"]

    /// Whether it ends as one speaks to those whom one does not know well.
    static func isPolite(_ text: String) -> Bool {
        let end = text.trimmingCharacters(in: CharacterSet(charactersIn: "。！？!?、 　"))
        return politeEnds.contains { end.hasSuffix($0) }
    }

    /// Whether it could be what a part of a program does or is, and not something that is said to somebody.
    static func isName(_ text: String) -> Bool {
        if text.count > 20 || text.contains(where: { "。、！？!?は".contains($0) }) { return false }
        // When something happens.
        if text.hasSuffix("とき") { return true }
        return !text.contains { "がに".contains($0) } && links.contains { text.contains($0) } && !sentenceEnds.contains { text.hasSuffix($0) }
    }

    /// Without the full stop that has come with an answer though the text has none. In a chat many leave it out.
    static func ending(_ answer: String, like text: String) -> String {
        answer.hasSuffix("。") && text.last?.isLetter == true ? String(answer.dropLast()) : answer
    }

    /// An answer that can be typed in one go. A line break would run a command in a terminal, and one that is far too long
    /// says more than it was asked for.
    static func line(_ answer: String, atMost count: Int) -> String? {
        let text = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        let isLine = !text.contains(where: \.isNewline) && !text.unicodeScalars.contains { $0.properties.generalCategory == .control }
        return !text.isEmpty && text.count <= count && isLine ? text : nil
    }

    /// A name like unreadCount with its words apart, as in unread_count.
    static func snake(_ name: String) -> String {
        name.replacing(/([a-z0-9])([A-Z])/) { "\($0.1)_\($0.2)" }
            .replacing(/([A-Z])([A-Z][a-z])/) { "\($0.1)_\($0.2)" }.lowercased()
    }
}

/// What can be made on this Mac as it is set up now.
enum WaySupply {
    /// This macOS has nothing for it.
    case absent
    /// It has, but it is switched off.
    case off
    case english
    case all

    /// What makes it, if this macOS has anything for it.
    static let maker: (any WayMaker)? = {
        #if compiler(>=6.4)
        if #available(macOS 26.0, *) { return SystemWays() }
        #endif
        return nil
    }()

    static func ask() async -> WaySupply {
        #if compiler(>=6.4)
        if #available(macOS 26.0, *) { return await SystemWays.supply() }
        #endif
        return .absent
    }
}
