import AppKit
import SururiCore

/// What a button of a page asks for.
enum WelcomeWish { case goOn, add, select, openWords, openSettings }

/// The texts and the buttons of a page. The large words are at the lower left, as in the opening, and the
/// thread draws at the right.
class PageSheet: WelcomeSheet {
    fileprivate static let left: CGFloat = 48
    fileprivate static let button: CGFloat = 414
    let wish: (WelcomeWish) -> Void

    init(_ look: WelcomeLook, moves: Bool, _ wish: @escaping (WelcomeWish) -> Void) {
        self.wish = wish
        super.init(look, moves: moves)
        build()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func build() {}

    fileprivate func addWords(_ title: String, _ body: String, bottom: CGFloat = 390, after delay: Double = 0.7) {
        let body = WelcomeType.label(body, 15, 4, look.second, line: 26)
        let y = bottom - body.frame.height
        let lines = title.split(separator: "\n")
        for (i, line) in lines.enumerated() {
            let label = WelcomeType.label(String(line), 44, 7, look.label, kern: -0.5, isHeading: i == 0)
            // VoiceOver gets the whole heading at once.
            label.setAccessibilityElement(i == 0)
            if i == 0 { label.setAccessibilityValue(title.replacingOccurrences(of: "\n", with: "")) }
            // A bracket has half of its square empty in front of it.
            let hang: CGFloat = line.hasPrefix("「") ? 22 : 0
            add(label, Self.left - 4 - hang, y - 22 - CGFloat(lines.count - i) * 58, after: delay + Double(i) * 0.14)
        }
        add(body, Self.left, y, after: delay + 0.45)
    }

    fileprivate func addButtons(_ main: String, _ wanted: WelcomeWish, _ other: (String, WelcomeWish)? = nil, after delay: Double = 1.5) {
        let button = WelcomeButton(main, .plate, look) { [weak self] in self?.wish(wanted) }
        button.keyEquivalent = "\r"
        add(button, Self.left, Self.button, after: delay)
        if let (title, wanted) = other {
            add(WelcomeButton(title, .words, look) { [weak self] in self?.wish(wanted) }, Self.left + button.frame.width + 12, Self.button, after: delay + 0.12)
        }
    }

    static func make(
        _ page: WelcomePage, _ look: WelcomeLook, moves: Bool, version: String, hasAdded: Bool, _ method: InputMethod, _ wish: @escaping (WelcomeWish) -> Void
    ) -> PageSheet {
        switch page {
        case .title: TitleSheet(look, moves: moves, version: version, wish)
        case .add: AddSheet(look, moves: moves, wish)
        case .select: SelectSheet(look, moves: moves, hasAdded: hasAdded, wish)
        case .type: TypeSheet(look, moves: moves, method, wish)
        case .short: ShortSheet(look, moves: moves, wish)
        case .settings: SettingsSheet(look, moves: moves, wish)
        }
    }
}

final class TitleSheet: PageSheet {
    private let version: String

    init(_ look: WelcomeLook, moves: Bool, version: String, _ wish: @escaping (WelcomeWish) -> Void) {
        self.version = version
        super.init(look, moves: moves, wish)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func build() {
        // Each letter comes by itself. VoiceOver gets the whole word.
        var x: CGFloat = 40
        for (i, letter) in "するり".enumerated() {
            let label = WelcomeType.label(String(letter), 92, 7, look.label, isHeading: i == 0)
            label.setAccessibilityElement(i == 0)
            if i == 0 { label.setAccessibilityValue("するり") }
            add(label, x, 334 - label.firstBaselineOffsetFromTop, after: Double(i) * 0.22)
            x += 92 * [0.90, 0.88, 1][i]
        }
        add(WelcomeType.label("英字も日本語も、ひと続きに打てる。", 16.5, 5, look.second, kern: 0.2), 48, 356, after: 0.75)
        let button = WelcomeButton("はじめる", .plate, look) { [weak self] in self?.wish(.goOn) }
        button.keyEquivalent = "\r"
        add(button, PageSheet.left, PageSheet.button, after: 1.3)
        let number = NSTextField(labelWithAttributedString: NSAttributedString(string: version, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium), .foregroundColor: look.second,
        ]))
        number.sizeToFit()
        number.setAccessibilityLabel("バージョン \(version)")
        add(number, 216, 481, after: 1.5)
    }
}

final class AddSheet: PageSheet {
    override func build() {
        addWords("入力ソースに\n追加する", "システム設定で、するりを加えます。\n手順は、画面の隅に出ます。")
        addButtons("システム設定を開く", .add)
    }
}

final class SelectSheet: PageSheet {
    private let hasAdded: Bool

    init(_ look: WelcomeLook, moves: Bool, hasAdded: Bool, _ wish: @escaping (WelcomeWish) -> Void) {
        self.hasAdded = hasAdded
        super.init(look, moves: moves, wish)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func build() {
        addWords("するりに\n切り替える", hasAdded ? "追加できました。あとは、切り替えるだけです。" : "どのアプリでも、するりで打てるようになります。", bottom: 342)
        // How to do it later, in one line with the keys in it.
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 360, height: 28))
        var x: CGFloat = 0
        func put(_ view: NSView, _ gap: CGFloat) {
            view.setFrameOrigin(NSPoint(x: x, y: ((28 - view.frame.height) / 2).rounded()))
            row.addSubview(view)
            x += view.frame.width + gap
        }
        put(WelcomeType.label("次からは", 13.5, 4, look.second), 8)
        put(KeyName("地球儀", symbol: "globe", look), 8)
        put(WelcomeType.label("か", 13.5, 4, look.second), 8)
        put(KeyName("control", look), 5)
        put(KeyName("space", look), 8)
        put(WelcomeType.label("で。", 13.5, 4, look.second), 0)
        add(row, PageSheet.left, 358, after: 1.35)
        addButtons("切り替える", .select, after: 1.6)
    }
}

/// The practice: a field that writes with the real engine, on the line that the thread draws. It leads from one key
/// to the next, and once all of them have been used, to the next page.
final class TypeSheet: PageSheet {
    enum Hint: Int, CaseIterable { case space, enter, tab }

    /// Something to write, and the keys that finish it.
    struct Lesson {
        let words: String
        /// What to type, and how that is said by VoiceOver.
        let keys, said: String
        /// What comes of it.
        let text: String
        let hints: [Hint]
    }

    static let example = "このアプリケーションはBloodで書かれています。"
    static let sentence = Lesson(
        words: "英字も日本語も、切り替えずに。", keys: "konoapurike-shonhaBlooddekakareteimasu.", said: example, text: example, hints: [.space, .enter])
    static let again = Lesson(words: "一度書いた文は、途中まで打って tab。", keys: "kono", said: "この", text: example, hints: [.tab, .enter])
    /// For whoever has written something without space.
    static let conversion = Lesson(words: "漢字にするときは、space。", keys: "henkan", said: "へんかん", text: "変換", hints: [.space, .enter])
    static let paper = NSRect(x: 48, y: 272, width: 724, height: 42)

    let field: OwnField
    private(set) var lesson = TypeSheet.sentence
    /// The keys that have done what they are for.
    private(set) var used: Set<Hint> = []
    private var names: [KeyName] = []
    /// What changes with the lesson: the words, the keys to type, and what is to come of them.
    private var words, guide, ghost: NSTextField?
    /// For how long what has been written has been there to look at.
    private var rest: Double?
    /// For how long the text of the last lesson has been going.
    private var fading: Double?
    private var hasSaidTheEnd = false
    var speaker = Speaker.voiceOver

    init(_ look: WelcomeLook, moves: Bool, _ method: InputMethod, _ wish: @escaping (WelcomeWish) -> Void) {
        field = OwnField(method, .practice, hasLines: false, font: WelcomeType.font(26, 5))
        super.init(look, moves: moves, wish)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func build() {
        add(WelcomeType.label("打ってみる", 44, 7, look.label, kern: -0.5, isHeading: true), PageSheet.left - 4, 78, after: 0.7)
        // They stand over the text, since the window of choices opens below it.
        var x: CGFloat = 0
        let row = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 28))
        for (name, meaning) in [("space", "変換"), ("return", "確定"), ("tab", "候補を選ぶ")] {
            let key = KeyName(name, look), label = WelcomeType.label(meaning, 13.5, 4, look.second)
            key.setFrameOrigin(NSPoint(x: x, y: 0))
            label.setFrameOrigin(NSPoint(x: key.frame.maxX + 7, y: ((28 - label.frame.height) / 2).rounded()))
            row.addSubview(key)
            row.addSubview(label)
            names.append(key)
            x = label.frame.maxX + 22
        }
        add(row, PageSheet.left, 184, after: 1.4)
        show(Self.sentence, after: (1.1, 1.6, 1.8), from: 20, text: 20)

        field.frame = NSRect(origin: .zero, size: Self.paper.size)
        field.minSize = Self.paper.size
        field.drawsBackground = false
        field.textContainerInset = .zero
        field.textContainer?.lineFragmentPadding = 0
        field.textColor = look.label
        field.insertionPointColor = look.accent
        field.setAccessibilityLabel("打ってみる欄")
        field.onEdit = { [weak self] in
            guard let self else { return }
            ghost?.isHidden = !field.string.isEmpty && fading == nil
        }
        field.onKey = { [weak self] in self?.follow($0, $1) }
        // A long text goes on to the right, and the line under it stays.
        let scroll = NSScrollView(frame: NSRect(origin: .zero, size: Self.paper.size))
        scroll.documentView = field
        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.horizontalScrollElasticity = .none
        scroll.verticalScrollElasticity = .none
        let paper = TouchView(look, size: Self.paper.size)
        paper.addSubview(scroll)
        add(paper, Self.paper.minX, Self.paper.minY, after: 1.6)
        addButtons("次へ", .goOn, after: 1.9)
    }

    /// Puts a lesson in the place of the one before it, each of its parts a little after the last.
    private func show(_ lesson: Lesson, after delays: (words: Double, keys: Double, text: Double), from below: CGFloat, text rise: CGFloat) {
        if words == nil || lesson.keys != self.lesson.keys {
            [words, guide].forEach { $0.map(take) }
            let words = WelcomeType.label(lesson.words, 15, 4, look.second)
            let guide = NSTextField(labelWithAttributedString: NSAttributedString(string: lesson.keys, attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: 13, weight: .regular), .foregroundColor: look.second,
            ]))
            guide.sizeToFit()
            guide.setAccessibilityLabel("例：\(lesson.said)")
            add(words, PageSheet.left, 146, after: delays.words, from: below)
            add(guide, PageSheet.left - 2, 244, after: delays.keys, from: below)
            (self.lesson, self.words, self.guide) = (lesson, words, guide)
        }
        ghost.map(take)
        let ghost = WelcomeType.label(lesson.text, 26, 5, look.label.withAlphaComponent(look.isDark ? 0.42 : 0.52), kern: nil)
        ghost.setAccessibilityElement(false)
        add(ghost, PageSheet.left - 2, Self.paper.minY - 1, after: delays.text, from: rise)
        self.ghost = ghost
    }

    /// The page has been turned by hand, so it does not turn by itself as well.
    override func leave() {
        super.leave()
        rest = nil
    }

    // MARK: What the person does

    /// A key is on its way into the field. The text of the last lesson does not wait until it has faded.
    func makeWay() { if fading != nil { empty() } }

    private func empty() {
        fading = nil
        field.clear()
        field.alphaValue = 1
    }

    private func follow(_ key: KeyPress.Key, _ reply: Reply) {
        let isDone = key == .enter && !reply.commit.isEmpty
        // Space turns to the next choice, too, but then it has converted nothing.
        var isChoice = false
        if case .suggestions = reply.panel { isChoice = true }
        if reply.marked.segments.contains(where: { $0.style == .focused }) {
            if key == .tab, isChoice { used.insert(.tab) }
            if key == .space, !isChoice { used.insert(.space) }
        }
        if isDone { used.insert(.enter) }
        // One return too many does not count as going on with the text.
        let hasWritten = reply.marked.isEmpty && used.contains(.enter) && !field.text.isEmpty
        rest = hasWritten || hasUsedAll ? 0 : nil
    }

    private var hasUsedAll: Bool { used.count == Hint.allCases.count }

    /// How long that may be looked at before it goes on. Somebody who commits phrase by phrase is still writing.
    private var patience: Double {
        if hasUsedAll { return field.hasMarkedText() ? 2.4 : 1.2 }
        if field.text == lesson.text { return 0.9 }
        return lesson.hints == Self.sentence.hints && lesson.text.hasPrefix(field.text) ? 8 : 3
    }

    private func goOn() {
        guard hasUsedAll else {
            let next = used.contains(.space) ? Self.again : Self.conversion
            // The sentence is to come back as a whole, even if only a piece of it was written, or something else.
            if next.hints.contains(.tab) { field.remember(Self.sentence.keys, alone: Self.example.hasPrefix(field.text)) }
            // What has been written turns into what is to be written, so that comes where it stands.
            show(next, after: (0, 0.15, 0), from: 6, text: 0)
            fading = 0
            if speaker.isOn() { speaker.say("\(next.words)例：\(next.said)") }
            return
        }
        // A page that turns by itself would cut off what is being read out.
        guard speaker.isOn() else { return wish(.goOn) }
        if !hasSaidTheEnd { speaker.say("ひととおり打てました。「次へ」で進みます。") }
        hasSaidTheEnd = true
    }

    // MARK: Time

    /// Where the text ends, on the line.
    var cursor: CGFloat {
        guard let layout = field.layoutManager, let container = field.textContainer else { return Self.paper.minX }
        layout.ensureLayout(for: container)
        return Self.paper.minX + min(layout.usedRect(for: container).maxX, Self.paper.width)
    }

    override func advance(by seconds: Double) {
        super.advance(by: seconds)
        let wanted = lesson.hints.first { !used.contains($0) } ?? Hint.allCases.first { !used.contains($0) }
        for (hint, name) in zip(Hint.allCases, names) {
            (name.isWanted, name.isLit) = (hint == wanted, used.contains(hint))
            name.advance(by: seconds)
        }
        if let time = fading {
            fading = time + seconds
            field.alphaValue = 1 - Ease.both((time + seconds) / 0.9)
            if time + seconds >= 0.9 { empty() }
        }
        guard let time = rest else { return }
        rest = time + seconds
        guard time + seconds >= patience else { return }
        rest = nil
        goOn()
    }
    override var isSettled: Bool { super.isSettled && rest == nil && fading == nil && names.allSatisfy(\.isSettled) }
}

final class ShortSheet: PageSheet {
    override func build() {
        addWords("短く打って、\n長く出す", "前に書いた文は、途中まで打って tab。\nよく使う言葉は、短い読みで登録。")
        addButtons("次へ", .goOn, ("言葉を登録する", .openWords))
        func put(_ text: String, _ size: CGFloat, _ weight: Int, _ x: CGFloat, _ base: CGFloat, _ delay: Double, _ color: NSColor) {
            let label = WelcomeType.label(text, size, weight, color)
            add(label, x - 2, base - label.frame.height, after: delay)
        }
        put("いつも", 17, 5, 446, 115, 1.5, look.second)
        add(KeyName("tab", look), 616, 80, after: 1.7)
        put("いつもお世話になっております。", 18.5, 6, 446, 183, 1.9, look.label)
        put("めーる", 17, 5, 446, 262, 2.2, look.second)
        add(KeyName("space", look), 616, 228, after: 2.4)
        put("hanako@example.com", 20, 6, 446, 330, 2.6, look.label)
    }
}

final class SettingsSheet: PageSheet {
    override func build() {
        addWords("設定は、\nこの印から", "メニューバーの印を押すと、\n履歴、辞書、設定があります。")
        addButtons("使いはじめる", .goOn, ("設定を開く", .openSettings))
        // The mark is on its way into it.
        add(DrawnMenu(look), 452, 84, after: 4.1)
    }
}

/// The input menu under a piece of the menu bar, as macOS shows it.
final class DrawnMenu: NSView {
    private let look: WelcomeLook
    private static let rows: [(String, isOn: Bool)?] = [
        ("ひらがな (するり)", true), nil, ("履歴を探す…", false), ("単語を登録…", false), ("確定した文を記録する", true), nil, ("設定…", false),
        ("使い方…", false), ("するりについて", false),
    ]

    init(_ look: WelcomeLook) {
        self.look = look
        super.init(frame: NSRect(x: 0, y: 0, width: 380, height: 260))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("メニューバーのするりの印を開いたところ。「履歴を探す…」「単語を登録…」「設定…」「使い方…」がある")
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        let paper = WelcomeLook.color(look.isDark ? 0x2B1A1F : 0xFFFFFF)
        let edge = look.label.withAlphaComponent(look.isDark ? 0.20 : 0.12)
        func box(_ rect: NSRect, _ radius: CGFloat) {
            let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            paper.setFill()
            shape.fill()
            edge.setStroke()
            shape.stroke()
        }
        // The thread runs around the icon. It is drawn on the ground, so it shows through here.
        let ring = Figure.menu.stroke
        let toHere = CGAffineTransform(translationX: -frame.minX, y: -frame.minY)
        let hole = ring.path.copy(
            strokingWithWidth: CGFloat(ring.brush) * 2 + 5, lineCap: .round, lineJoin: .round, miterLimit: 1, transform: toHere)
        if let context = NSGraphicsContext.current?.cgContext {
            context.addRect(bounds)
            context.addPath(hole.normalized())
            context.clip(using: .evenOdd)
        }
        box(NSRect(x: 0.5, y: 0.5, width: 340, height: 32), 16)
        func symbol(_ name: String, _ x: CGFloat) {
            let form = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular).applying(.init(paletteColors: [look.second]))
            guard let image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(form) else { return }
            image.draw(
                in: NSRect(x: x - image.size.width / 2, y: 16.5 - image.size.height / 2, width: image.size.width, height: image.size.height),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        }
        /// The mark as the menu bar shows it: 16 points, in one colour.
        func mark(_ middle: NSPoint, _ color: NSColor) {
            let scale: Float = 1.14 * 16 / 1000, corner = Point(Float(middle.x), Float(middle.y)) - Point(8, 8) - Point(1.12, 1.12)
            let line = NSBezierPath(cgPath: Stroke(Figure.smallMarkPath, brush: 1, scale: scale, at: corner).path)
            line.lineWidth = CGFloat(104 * scale)
            line.lineCapStyle = .round
            line.lineJoinStyle = .round
            color.setStroke()
            line.stroke()
        }
        func text(_ string: String, _ font: NSFont, _ color: NSColor, x: CGFloat, middle: CGFloat, centred: Bool = false) {
            let text = NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
            let size = text.size()
            text.draw(at: NSPoint(x: centred ? x - size.width / 2 : x, y: middle - size.height / 2))
        }
        mark(NSPoint(x: 104, y: 16.5), look.label)
        symbol("battery.75percent", 162)
        symbol("wifi", 206)
        symbol("switch.2", 246)
        text("9:41", .monospacedDigitSystemFont(ofSize: 13, weight: .medium), look.second, x: 290, middle: 16.5, centred: true)

        let menu = NSRect(x: 84.5, y: 40.5, width: 214, height: 204)
        box(menu, 11)
        let font = NSFont.systemFont(ofSize: 13)
        var y = menu.minY + 7
        for row in Self.rows {
            guard let (title, isOn) = row else {
                edge.setFill()
                NSRect(x: menu.minX + 14, y: y + 4, width: menu.width - 28, height: 1).fill()
                y += 9
                continue
            }
            let isWanted = title == "設定…"
            if isWanted {
                look.accent.setFill()
                NSBezierPath(roundedRect: NSRect(x: menu.minX + 6, y: y, width: menu.width - 12, height: 24), xRadius: 6, yRadius: 6).fill()
            }
            let color = isWanted ? WelcomeLook.color(look.isDark ? 0x2A1217 : 0xFFFFFF) : look.label
            if isOn { text("✓", font, color, x: menu.minX + 13, middle: y + 12) }
            let isMode = title == Self.rows[0]?.0
            if isMode { mark(NSPoint(x: menu.minX + 39, y: y + 12), color) }
            text(title, font, color, x: menu.minX + (isMode ? 54 : 30), middle: y + 12)
            y += 24.5
        }
    }
}
