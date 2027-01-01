import AppKit
import SururiCore

/// What comes of the settings: a few keys and the sentence that they give, converted as in any app.
struct SampleSentence: Equatable {
    static let keys = "rustde3kokaita!"
    /// The parts that the settings change, in each of their forms.
    private static let parts = [["Rust", "るst"], ["3", "３"], ["！", "!"]]

    var text: String
    /// The space that is typed after it.
    var space: String

    /// Nothing from the history of the person is used or shown.
    init(_ dictionary: DictionaryFile, _ settings: Settings) {
        let session = Session(dictionary: dictionary) { 0 }
        session.settings = settings
        session.records = false
        var typed = ""
        for key in Self.keys.utf8.map({ KeyPress(.character($0)) }) + [KeyPress(.space), KeyPress(.enter)] {
            typed += session.handle(key).commit
        }
        text = typed
        // A key that is left to the app gives what it says.
        let reply = session.handle(KeyPress(.space))
        space = reply.handled ? reply.commit : " "
    }

    var marks: [Range<String.Index>] {
        Self.parts.compactMap { forms in forms.lazy.compactMap { text.range(of: $0) }.first }
    }
}

/// The keys, and below them the sentence with lines under what the settings change.
final class SampleStage: StageView {
    static let height: CGFloat = 84
    private static let keysFont = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
    private static let font = NSFont.systemFont(ofSize: 25, weight: .medium)

    var sample: SampleSentence? { didSet { if sample != oldValue { needsDisplay = true } } }

    override func accessibilityValue() -> Any? {
        sample.map { "打ったキー \(SampleSentence.keys)、出る文 \($0.text)、続くスペースは\($0.space == " " ? "半角" : "全角")" }
    }

    override func draw(_ palette: Palette) {
        guard let sample else { return }
        drawName("打ったキー", 22, palette)
        TextLine(SampleSentence.keys, Self.keysFont, palette.second)
            .draw(x: SettingsPane.axis, baseline: TextLine.baseline(22, Self.keysFont))
        drawName("出る文", 54, palette)
        let line = TextLine(sample.text, Self.font, palette.label)
        line.draw(x: SettingsPane.axis, baseline: TextLine.baseline(53, Self.font))

        palette.head.setFill()
        func mark(_ from: CGFloat, _ to: CGFloat) {
            NSBezierPath(roundedRect: NSRect(x: from, y: 71, width: to - from, height: 2.5), xRadius: 1.2, yRadius: 1.2).fill()
        }
        for part in sample.marks {
            func x(_ index: String.Index) -> CGFloat {
                CTLineGetOffsetForStringIndex(line.line, index.utf16Offset(in: sample.text), nil)
            }
            mark(SettingsPane.axis + x(part.lowerBound) + 1, SettingsPane.axis + x(part.upperBound) - 1)
        }
        let start = SettingsPane.axis + line.width + 3
        let width: CGFloat = sample.space == " " ? 9 : 21
        mark(start - 1, start + width + 1)
        palette.drawSpace(x: start, width: width, bottom: 62, palette.second)
    }
}

/// How typing behaves.
final class InputPane: SettingsPane {
    private let preferences: Preferences
    private let dictionary: DictionaryFile
    private let environment: SettingsEnvironment
    let stage = SampleStage(height: SampleStage.height)
    let english = Tiles((.text("Rust"), "見分ける"), (.text("るst"), "見分けない"))
    let digits = Tiles((.text("3"), "半角"), (.text("３"), "全角"))
    let symbols = Tiles((.text("！"), "全角"), (.text("!"), "半角"))
    let space = Tiles((.space(isFull: true), "全角"), (.space(isFull: false), "半角"))
    let suggests = Tiles((.none, "出す"), (.none, "出さない"))
    let ways = Tiles((.text("⇧⏎"), "で出す"), (.none, "出さない"))
    let waysNote = Form.note("", width: InputPane.noteWidth)
    /// What this Mac has for the other ways, once that is known.
    private var supply: WaySupply?
    private static let noteWidth = SettingsPane.width - SettingsPane.axis - SettingsPane.margin
    /// The settings that the sentence belongs to.
    private var shown: Settings?

    init(_ preferences: Preferences, _ dictionary: DictionaryFile, _ environment: SettingsEnvironment) {
        self.preferences = preferences
        self.dictionary = dictionary
        self.environment = environment
        super.init()
    }

    override func build() -> [NSView] {
        english.onChoose = { [preferences] in preferences.findsEnglish = $0 == 0 }
        digits.onChoose = { [preferences] in preferences.fullWidthDigits = $0 == 1 }
        symbols.onChoose = { [preferences] in preferences.fullWidthSymbols = $0 == 0 }
        space.onChoose = { [preferences] in preferences.fullWidthSpace = $0 == 0 }
        suggests.onChoose = { [preferences] in preferences.suggests = $0 == 0 }
        ways.onChoose = { [preferences] in preferences.offersWays = $0 == 0 }
        let note = Form.note("英単語を見分けないときは、大文字を打つと、そこから確定するまでが英字になります。", width: Self.noteWidth)
        let below = NSStackView(views: [note, waysNote])
        below.orientation = .vertical
        below.alignment = .leading
        below.edgeInsets = NSEdgeInsets(top: 4, left: SettingsPane.axis, bottom: 0, right: 0)
        return [
            stage, Form.space(8),
            Form.row("英単語", english), Form.row("数字", digits), Form.row("記号", symbols), Form.row("スペース", space),
            Form.row("途中の候補", suggests), Form.row("ほかの言い方", ways),
            below, Form.space(18),
        ]
    }

    override func refresh() {
        english.show(preferences.findsEnglish ? 0 : 1)
        digits.show(preferences.fullWidthDigits ? 1 : 0)
        symbols.show(preferences.fullWidthSymbols ? 0 : 1)
        space.show(preferences.fullWidthSpace ? 0 : 1)
        suggests.show(preferences.suggests ? 0 : 1)
        ways.show(preferences.offersWays ? 0 : 1)
        ways.isEnabled = supply != .absent
        waysNote.stringValue = Self.note(supply)
        // The store asks for a refresh too, each time that something is recorded.
        if shown != preferences.session {
            shown = preferences.session
            stage.sample = SampleSentence(dictionary, preferences.session)
        }
    }

    /// Finds out what this Mac has for the other ways. The person may have changed it in the System Settings.
    func look() {
        Task { [weak self, environment] in
            let now = await environment.supply()
            guard let self, now != supply else { return }
            supply = now
            guard isViewLoaded else { return }
            refresh()
            onResize()
        }
    }

    static func note(_ supply: WaySupply?) -> String {
        if supply == .absent { return "ほかの言い方は、macOS 26 以降で使えます。" }
        let what = "打っている途中に shift + return を押すと、丁寧な言い方、英語、プログラムで使う名前が出ます。macOS の翻訳と Apple Intelligence が作り、文は Mac の外に出ません。"
        return switch supply {
        case .off: what + "いまは使えません。システム設定で Apple Intelligence をオンにすると使えます。"
        case .english: what + "いまは Apple Intelligence が使えないので、英語だけが出ます。"
        case .all, .absent, nil: what
        }
    }
}
