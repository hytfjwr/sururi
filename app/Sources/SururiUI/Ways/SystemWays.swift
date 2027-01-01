// The names that these parts of macOS have in Swift are not the same with an older Xcode. An app that has been built with
// one does without them.
#if compiler(>=6.4)
import Foundation
import FoundationModels
@preconcurrency import Translation

/// The ways that macOS finds with its own language model, if the person has switched it on, and with its translation.
/// Both run on this Mac, outside of Sururi's process.
@available(macOS 26.0, *)
struct SystemWays: WayMaker {
    private static let model = SystemLanguageModel(guardrails: .permissiveContentTransformations)
    private let toEnglish = Translator("ja", "en")
    private let toJapanese = Translator("en", "ja")

    static func supply() async -> WaySupply {
        if model.isAvailable { return .all }
        return await Translator.isInstalled("ja", "en") ? .english : .off
    }

    private static let manners = [
        "あなたは、書き手が打った下書きを、仕事で使う丁寧な文に書き直す道具です。下書きに返事をしてはいけません。依頼は依頼、質問は質問、報告は報告のままにし、だれがその動作をするのかも変えません。直した文だけを答えてください。",
        "次の文を、意味を変えずに丁寧な敬語に直してください。直した文だけを答えてください。",
    ]

    func polite(_ text: String, _ manner: Int) async throws -> String? {
        let answer = try await Self.answer(Self.manners[manner], manner == 0 ? "下書き: \(text)" : text, limit: 100 + 4 * text.count)
        return answer.flatMap { $0 == text ? nil : Phrase.line($0, atMost: 30 + 3 * text.count) }
    }

    /// It is told what some words mean at work, because it takes them in their first sense.
    private static let order = """
        You turn what a Japanese software engineer has written into natural English that a colleague would write. \
        Japanese often leaves out the subject: it is usually the writer. Read words in the sense that they have at work: \
        落ちる is to crash or to fail, 上がる is to leave work, 回す is to run, 投げる is to submit or to throw, 叩く is to call, 詰まる is to be stuck. \
        Keep names, code, numbers and URLs as they are. Answer with the English only.

        Japanese: バッチが夜中に落ちていました。
        English: The batch job crashed during the night.
        Japanese: 用事があるので、15時に上がらせてください。
        English: I have something to take care of, so please let me leave at 3 p.m.
        Japanese: 道が混んでいて、少し遅れそうです。
        English: Traffic is heavy, so I may be a little late.
        Japanese: ビルドを回しておきます。
        English: I'll run the build.
        Japanese: いつもお世話になっております。
        English: I hope you are doing well.
        Japanese: 不要な分岐を消した。
        English: Removed an unneeded branch.
        """

    /// The model and the translation make different mistakes, so there is more often a good one among the two.
    func english(_ text: String) async throws -> [String] {
        let most = 60 + 6 * text.count
        async let free = try? Self.answer(Self.order, "Japanese: \(text)\nEnglish:", limit: 100 + 4 * text.count)
        async let literal = try? toEnglish.translate(text)
        var seen: Set<String> = []
        return await [free, literal].compactMap { $0.flatMap { Phrase.line($0, atMost: most) } }
            .filter { seen.insert($0.lowercased().filter(\.isLetter)).inserted }
    }

    func meaning(_ english: String) async throws -> String? { Phrase.line(try await toJapanese.translate(english), atMost: .max) }

    private static let naming = """
        You name functions and variables in a program. For the Japanese phrase, answer with one short name in lowerCamelCase as an \
        experienced programmer would choose. Functions begin with a verb, questions with is, has or should, events with on. Answer with the name only.

        Japanese: 画像を縮める
        Name: shrinkImage
        Japanese: 接続済みか
        Name: isConnected
        Japanese: 最大の幅
        Name: maxWidth
        Japanese: 窓を閉じたとき
        Name: onWindowClose
        """

    func names(_ text: String) async throws -> [String] {
        let answer = try await Self.answer(Self.naming, "Japanese: \(text)\nName:", limit: 24)
        guard let name = answer.flatMap({ Phrase.line($0, atMost: 60) }), name.wholeMatch(of: /[a-z][A-Za-z0-9]*/) != nil else { return [] }
        let snake = Phrase.snake(name)
        return snake == name ? [name] : [name, snake]
    }

    /// Without a limit the model may go on for ever.
    private static func answer(_ order: String, _ question: String, limit: Int) async throws -> String? {
        guard model.isAvailable else { return nil }
        let session = LanguageModelSession(model: model, instructions: order)
        let options = GenerationOptions(samplingMode: .greedy, maximumResponseTokens: limit)
        return try await session.respond(to: question, options: options).content
    }
}

/// The translation of macOS from one language to another, if both are on this Mac. It fetches none.
@available(macOS 26.0, *)
private actor Translator {
    private let source: Locale.Language
    private let target: Locale.Language
    private var session: TranslationSession?

    init(_ source: String, _ target: String) {
        self.source = Locale.Language(identifier: source)
        self.target = Locale.Language(identifier: target)
    }

    func translate(_ text: String) async throws -> String {
        let session = session ?? open()
        self.session = session
        do {
            return try await session.translate(text).targetText
        } catch {
            // The next one gets another chance with a new one.
            if !(error is CancellationError) { self.session = nil }
            throw error
        }
    }

    /// Which of its two ways macOS takes if none is named depends on the version of macOS that the app was built for, and
    /// each needs something else to be installed. This one takes the language model where there is one.
    private func open() -> TranslationSession {
        if #available(macOS 26.4, *) {
            return TranslationSession(installedSource: source, target: target, preferredStrategy: .highFidelity)
        }
        return TranslationSession(installedSource: source, target: target)
    }

    static func isInstalled(_ source: String, _ target: String) async -> Bool {
        let languages = if #available(macOS 26.4, *) { LanguageAvailability(preferredStrategy: .highFidelity) } else { LanguageAvailability() }
        return await languages.status(from: Locale.Language(identifier: source), to: Locale.Language(identifier: target)) == .installed
    }
}
#endif
