import AppKit
import SururiCore
import SururiEngine
import Testing
@testable import SururiUI

/// The dictionary that tools/build-dictionary.sh makes.
let dictionary = try! DictionaryFile(
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../build/sururi.dic").standardizedFileURL)

/// Types and returns the panel that results.
func panel(_ keys: [KeyPress], past: Past = .none) -> Panel {
    let session = Session(dictionary: dictionary) { 1_800_000_000 }
    session.past = past
    var panel = Panel.hidden
    for key in keys { panel = session.handle(key).panel }
    return panel
}

func keys(_ text: String) -> [KeyPress] { text.utf8.map { KeyPress(.character($0)) } }

@MainActor @Suite struct CandidateWindowTests {
    @Test func onlyAGlanceUntilOneIsSelected() throws {
        let (some, _) = try #require(CandidateWindow.content(panel(keys("kaigi"))))
        #expect(some.rows.count == 5 && some.selected == nil && some.footer == nil)
        // A digit does not pick one yet.
        #expect(some.rows.allSatisfy { $0.number == nil })
        let (all, _) = try #require(CandidateWindow.content(panel(keys("kaigi") + [KeyPress(.tab)])))
        #expect(all.rows.count > 5 && all.selected == 0 && all.rows.map(\.number) == Array(1...all.rows.count))
    }

    @Test func pagesOfCandidates() throws {
        var typed = keys("kikaiwo") + [KeyPress(.space), KeyPress(.space)]
        let (page, first) = try #require(CandidateWindow.content(panel(typed)))
        #expect(first == 0 && page.rows.count == 9 && page.selected == 1 && page.footer?.hasPrefix("2 / ") == true)
        typed += [KeyPress(.pageDown)]
        let (next, second) = try #require(CandidateWindow.content(panel(typed)))
        #expect(second == 9 && next.selected == 1 && next.rows[0].number == 1 && next.footer?.hasPrefix("11 / ") == true)
    }

    @Test func corrections() throws {
        let (content, _) = try #require(CandidateWindow.content(panel(keys("arigatiu"))))
        #expect(content.rows[0] == .init(number: nil, text: "ありがとう", tag: .correction))
        #expect(CandidateWindow.content(.hidden) == nil)
    }

    /// In a terminal a line break runs a command, so it must be seen before the text is taken.
    @Test func whereALineEndsIsShown() throws {
        let table = try UserTable([UserWord(reading: "けす", text: "rm -rf build\nmake", kind: .text, time: 1)])
        let past = Past(main: .empty, recent: .empty, user: table)
        let (content, _) = try #require(CandidateWindow.content(panel(keys("kesu"), past: past)))
        #expect(content.rows.contains { $0.text == "rm -rf build ⏎ make" })
        #expect("一\r\n二\u{2028}三\n".inOneLine == "一 ⏎ 二 ⏎ 三 ⏎ " && "一".inOneLine == "一" && "".inOneLine.isEmpty)
    }

    /// An app may answer with anything when it is asked for its window and its text.
    @Test func whateverAnAppAnswers() {
        let menu = NSWindow.Level.popUpMenu.rawValue, highest = Int(CGWindowLevelForKey(.maximumWindow))
        #expect(CandidateWindow.level(above: 0).rawValue == menu && CandidateWindow.level(above: menu + 5).rawValue == menu + 6)
        #expect(CandidateWindow.level(above: .max).rawValue == highest && CandidateWindow.level(above: .min).rawValue == menu)

        #expect(NSRange(location: 5, length: 0).character(3) == NSRange(location: 8, length: 1))
        #expect(NSRange(location: 0, length: 9).character(0) == NSRange(location: 0, length: 1))
        for (location, index) in [(NSNotFound, 0), (NSNotFound, 1), (NSNotFound - 1, 1), (.max, .max), (.min, 0), (-1, 0), (.min, .min)] {
            #expect(NSRange(location: location, length: 0).character(index) == nil, "\(location) \(index)")
        }

        let screens = [NSRect(x: 0, y: 0, width: 1000, height: 800)]
        func isOn(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat = 1, _ height: CGFloat = 20) -> Bool {
            TextPlace(NSRect(x: x, y: y, width: width, height: height)).isOn(screens)
        }
        #expect(isOn(500, 400) && isOn(-1, 801) && !isOn(-3, 400) && !isOn(500, 900) && !isOn(500, 400, 1, 0))
        for bad in [CGFloat.nan, .infinity, -.infinity] {
            #expect(!isOn(bad, 400) && !isOn(500, bad) && !isOn(500, 400, bad) && !isOn(500, 400, 1, bad), "\(bad)")
        }
        #expect(!TextPlace(NSRect(x: 500, y: 400, width: 1, height: 20)).isOn([]))
    }

    /// The head of the band stands where Tab goes, which is not the first row if that is what was typed.
    @Test func theRowThatTabTakes() throws {
        func content(_ keys: [KeyPress]) throws -> CandidateView.Content { try #require(CandidateWindow.content(panel(keys))).0 }
        for typed in ["kaigi", "kaigidi", "mozc"] {
            let before = try content(keys(typed))
            let after = try content(keys(typed) + [KeyPress(.tab)])
            let next = try #require(before.next)
            #expect(after.selected == next && after.next == nil && before.rows[next].text == after.rows[next].text, "\(typed)")
        }
        #expect(try content(keys("kikaiwo") + [KeyPress(.space), KeyPress(.space)]).next == nil)
    }

    /// The text stays where it is when the numbers come, and the window when another row is selected.
    @Test func whatStaysWhenSomethingIsSelected() throws {
        let view = CandidateView()
        var content = CandidateView.Content(rows: [
            .init(text: "GitHub Actions を設定しました", tag: .used), .init(text: "GitHub Actions is running now", tag: .used), .init(text: "ぎ"),
        ])
        _ = view.show(content)
        #expect(view.textStart == 17)
        var widths: Set<CGFloat> = []
        for i in content.rows.indices {
            content.selected = i
            widths.insert(view.show(content).width)
            #expect(view.textStart == 36)
        }
        #expect(widths.count == 1)
        content.rows.append(.init(text: String(repeating: "とても長い文です。", count: 20), tag: .used))
        #expect(view.show(content).width == CandidateView.Metrics.maxWidth)
    }

    @Test func largerTextIfThePersonWantsIt() throws {
        #expect(TextSize.scale(body: 13) == 1 && TextSize.scale(body: 19.5) == 1.5 && TextSize.scale(body: 10) == 1 && TextSize.scale(body: 99) == 2)
        let window = CandidateWindow(speaker: Speaker(isOn: { false }, say: { _ in }))
        let screen = try #require(NSScreen.screens.first).visibleFrame
        window.view.window?.alphaValue = 0
        defer { window.hide() }
        let place = TextPlace(NSRect(x: screen.midX, y: screen.midY + 200, width: 1, height: 20))
        func show(_ scale: CGFloat) throws -> NSRect {
            window.hide()
            window.askScale = { scale }
            window.show(panel(keys("kaigi")), at: place, level: 0)
            return try #require(window.view.window).frame
        }
        let plain = try show(1)
        let large = try show(1.5)
        #expect(large.width == (plain.width * 1.5).rounded(.up) && large.height == (plain.height * 1.5).rounded(.up))
        let bounds = window.view.bounds.size
        #expect(abs(bounds.width - plain.width) < 0.01 && abs(bounds.height - plain.height) < 0.01 && large.minX == (place.rect.minX - 17 * 1.5).rounded())
        // The rows are found where they are drawn.
        let rows = try #require(window.view.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(rows.allSatisfy { large.contains($0.accessibilityFrame()) } && abs(rows[0].accessibilityFrame().height - 29 * 1.5) < 1)
        #expect(try show(1) == plain && window.view.bounds.size == plain.size)
    }

    @Test func theTextStartsUnderTheTyping() {
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let size = NSSize(width: 200, height: 100)
        let anchor = NSRect(x: 300, y: 500, width: 1, height: 20)
        #expect(CandidateWindow.frame(size, text: 28, anchor, screen, .below) == NSRect(x: 272, y: 396, width: 200, height: 100))
        // At the edges of the screen.
        #expect(CandidateWindow.frame(size, text: 28, anchor.offsetBy(dx: 650, dy: 0), screen, .below).maxX == 1000)
        #expect(CandidateWindow.frame(size, text: 28, anchor.offsetBy(dx: -290, dy: 0), screen, .below).minX == 0)
        // A text that has come close to the edge since the window opened.
        #expect(CandidateWindow.frame(size, text: 28, anchor.offsetBy(dx: 0, dy: -450), screen, .below).minY == 0)
        #expect(CandidateWindow.frame(size, text: 28, anchor.offsetBy(dx: 0, dy: screen.height - 530), screen, .above).maxY == screen.maxY)
        #expect(CandidateWindow.side(TextPlace(anchor), screen) == .below)
        let low = anchor.offsetBy(dx: 0, dy: -400)
        #expect(CandidateWindow.side(TextPlace(low), screen) == .above)
        #expect(CandidateWindow.frame(size, text: 28, low, screen, .above).minY == 124)
    }

    @Test func whatVoiceOverIsTold() throws {
        // Nothing is selected yet.
        #expect(CandidateWindow.spoken(panel(keys("kaigi"))) == nil && CandidateWindow.spoken(.hidden) == nil)
        let past = try samplePast()
        #expect(CandidateWindow.spoken(panel(keys("kaiginosiryou") + [KeyPress(.tab)], past: past)) == "会議の資料を送ります、履歴、3 件中 1 件目")
        let corrected = panel(keys("kaigidi") + [KeyPress(.tab), KeyPress(.down)], past: past)
        #expect(CandidateWindow.spoken(corrected)?.hasPrefix("会議室、もしかして、") == true)
        // The place among all of them, not on the page.
        let next = panel(keys("kikaiwo") + [KeyPress(.space), KeyPress(.space), KeyPress(.pageDown)])
        #expect(CandidateWindow.spoken(next)?.hasSuffix("件中 11 件目") == true)
    }

    @Test func voiceOverIsToldOnlyWhatIsNew() throws {
        var isOn = false
        var said: [String] = []
        let window = CandidateWindow(speaker: Speaker(isOn: { isOn }, say: { said.append($0) }))
        window.view.window?.alphaValue = 0
        defer { window.hide() }
        func show(_ keys: [KeyPress]) { window.show(panel(keys), at: TextPlace(NSRect(x: 300, y: 600, width: 1, height: 20)), level: 0) }
        let first = keys("kikaiwo") + [KeyPress(.space), KeyPress(.space)]
        show(first)
        #expect(said.isEmpty)
        isOn = true
        show(first)
        show(first)
        #expect(said.count == 1 && said[0].hasPrefix("機械を、"))
        show(first + [KeyPress(.space)])
        #expect(said.count == 2 && said[1].hasPrefix("器械を、"))
        // Its rows are where they are drawn.
        let rows = try #require(window.view.accessibilityChildren() as? [NSAccessibilityElement])
        let whole = try #require(window.view.window).frame
        #expect(rows.allSatisfy { whole.contains($0.accessibilityFrame()) })
        #expect(rows[0].accessibilityFrame().maxY == whole.maxY - 6 && rows[1].accessibilityFrame().maxY == whole.maxY - 35)
        // The same one again, in a window that has opened again.
        window.hide()
        show(first + [KeyPress(.space)])
        #expect(said.count == 3)
    }

    @Test func whatVoiceOverFindsInTheWindow() throws {
        let view = CandidateView()
        let content = try #require(CandidateWindow.content(panel(keys("kaigidi") + [KeyPress(.tab), KeyPress(.down)], past: samplePast()))).0
        view.setFrameSize(view.show(content))
        #expect(view.accessibilityRole() == .list && view.accessibilityLabel() == "候補")
        let rows = try #require(view.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(rows.count == content.rows.count && rows[0].accessibilityLabel() == "会議ぢ" && rows[1].accessibilityLabel() == "会議室、もしかして")
        #expect((view.accessibilitySelectedChildren() as? [NSAccessibilityElement])?.map { $0.accessibilityLabel() } == ["会議室、もしかして"])
        var picked: [Int] = []
        view.onPick = { picked.append($0) }
        #expect(rows[2].accessibilityPerformPress() && picked == [2])
    }

    /// The next lines come on the left, so that is where the window is.
    @Test func besideAVerticalLine() {
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let size = NSSize(width: 200, height: 100)
        let anchor = NSRect(x: 700, y: 500, width: 20, height: 1)
        func side(_ x: CGFloat) -> CandidateWindow.Side {
            CandidateWindow.side(TextPlace(NSRect(x: x, y: 500, width: 20, height: 1), isVertical: true), NSRect(x: 0, y: 0, width: 1200, height: 800))
        }
        #expect(side(700) == .left && side(1160) == .left && side(524) == .left)
        // The widest window would not fit on the left, and there is more room on the right.
        #expect(side(523) == .right && side(0) == .right)
        let left = CandidateWindow.frame(size, text: 28, anchor, screen, .left)
        #expect(left == NSRect(x: 496, y: 401, width: 200, height: 100))
        let right = CandidateWindow.frame(size, text: 28, anchor, screen, .right)
        #expect(right == NSRect(x: 724, y: 401, width: 200, height: 100))
        // At the foot of the line and at its head, as the menu bar cuts it.
        #expect(CandidateWindow.frame(size, text: 28, anchor.offsetBy(dx: 0, dy: -480), screen, .left).minY == 0)
        #expect(CandidateWindow.frame(size, text: 28, anchor.offsetBy(dx: 0, dy: 320), screen, .left).maxY == 800)
    }

    /// Wherever the line is, no window of any size covers it.
    @Test func aVerticalLineIsNeverCovered() {
        let screen = NSRect(x: 0, y: 0, width: 1280, height: 800)
        for x in stride(from: CGFloat(0), through: 1256, by: 8) {
            for y in stride(from: CGFloat(0), through: 799, by: 47) {
                let place = TextPlace(NSRect(x: x, y: y, width: 24, height: 1), isVertical: true)
                let side = CandidateWindow.side(place, screen)
                for size in [NSSize(width: 150, height: 33), NSSize(width: CandidateView.Metrics.maxWidth, height: CandidateView.Metrics.page)] {
                    let frame = CandidateWindow.frame(size, text: 36, place.rect, screen, side)
                    #expect(screen.contains(frame) && (frame.maxX < x || frame.minX > x + 24))
                }
            }
        }
    }

    /// The same for a usual line, before and after Tab, and at every edge.
    @Test func aLineIsNeverCovered() {
        let screen = NSRect(x: 0, y: 0, width: 1280, height: 800)
        for x in stride(from: CGFloat(0), through: 1279, by: 41) {
            for y in stride(from: CGFloat(0), through: 780, by: 6) {
                let place = TextPlace(NSRect(x: x, y: y, width: 1, height: 20))
                let side = CandidateWindow.side(place, screen)
                let sizes = [
                    (NSSize(width: 150, height: 41), CandidateView.Metrics.text),
                    (NSSize(width: CandidateView.Metrics.maxWidth, height: CandidateView.Metrics.page), CandidateView.Metrics.numberedText),
                ]
                for (size, text) in sizes {
                    let frame = CandidateWindow.frame(size, text: text, place.rect, screen, side)
                    #expect(screen.contains(frame) && (frame.maxY < y || frame.minY > y + 20))
                    if x > text, x + size.width - text < screen.maxX { #expect(frame.minX + text == x) }
                }
            }
        }
    }

    @Test func theOrientationThatTheSystemTells() {
        let wide = NSRect(x: 10, y: 10, width: 20, height: 0)
        #expect(TextPlace(wide, orientation: NSNumber(value: 0)).isVertical)
        #expect(!TextPlace(wide, orientation: NSNumber(value: 1)).isVertical && !TextPlace(wide, orientation: nil).isVertical)
        #expect(TextPlace(wide, isVertical: true).isKnown && !TextPlace(wide).isKnown && !TextPlace(.zero, isVertical: true).isKnown)
    }

    /// Draws the window's content into build/ui, to be looked at.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SURURI_PICTURES"] != nil))
    func pictures() throws {
        let system = Palette.ask
        defer { Palette.ask = system }
        func content(_ typed: String, _ more: [KeyPress] = [], past: Bool = true) throws -> CandidateView.Content {
            try #require(CandidateWindow.content(panel(keys(typed) + more, past: past ? samplePast() : .none))).0
        }
        let long = CandidateView.Content(rows: [
            .init(text: String(repeating: "次の会議までに確かめておきます。", count: 4), tag: .used), .init(text: "次の会議"),
        ], next: 0)
        let corrected = try content("kaigidi", [KeyPress(.tab), KeyPress(.down)])
        let greeting = UserWord(reading: "おせわ", text: "いつもお世話になっております。\n架空商事の山田です。", kind: .text, time: 1)
        let registered = Past(main: .empty, recent: .empty, user: try UserTable([greeting]))
        let lines = try #require(CandidateWindow.content(panel(keys("osewa") + [KeyPress(.tab)], past: registered))).0
        let cases: [(String, CandidateView.Content)] = [
            ("typing", try content("kaigi")), ("tab", try content("kaigi", [KeyPress(.tab)])),
            ("correction", try content("kaigidi")), ("correction-selected", corrected),
            ("conversion", try content("kikaiwo", [KeyPress(.space), KeyPress(.space)], past: false)),
            ("typed-first", try content("mozc")), ("long", long), ("lines", lines),
        ]
        func draw(_ content: CandidateView.Content, _ look: NSAppearance.Name, _ name: String, scale: CGFloat = 1) throws {
            let view = CandidateView()
            let size = view.show(content)
            view.setFrameSize(size)
            try picture(view, size: NSSize(width: size.width * scale, height: size.height * scale), look: look, name: "panel-" + name)
        }
        for (name, look) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            for (state, content) in cases { try draw(content, look, "\(state)-\(name)") }
            try draw(cases[1].1, look, "large-\(name)", scale: 1.5)
            let accents: [(String, NSColor)] = [
                ("purple", .systemPurple), ("pink", .systemPink), ("red", .systemRed), ("orange", .systemOrange),
                ("yellow", .systemYellow), ("green", .systemGreen), ("graphite", .systemGray),
            ]
            for (accent, color) in accents {
                Palette.ask = { (color, false) }
                try draw(corrected, look, "accent-\(accent)-\(name)")
            }
            Palette.ask = { (.controlAccentColor, true) }
            try draw(corrected, look, "contrast-\(name)")
            Palette.ask = system
        }
    }

    /// How long a change of the window takes, without what the window server does.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SURURI_BENCH"] != nil))
    func time() throws {
        let choices = panel(keys("kikaiwo") + [KeyPress(.space), KeyPress(.space)])
        let window = CandidateWindow()
        let clock = ContinuousClock()
        func measure(_ name: String, _ body: (Int) -> Void) {
            var times = (0..<300).map { i in clock.measure { body(i) } }
            print("\(name): first \(times[0])", terminator: "")
            times.sort()
            print(", median \(times[150]), 99% \(times[297])")
        }
        let glance = panel(keys("kaigi"))
        func show(_ i: Int, _ choices: Panel, _ x: Int = 300) {
            window.show(choices, at: TextPlace(NSRect(x: x, y: 600, width: 1, height: 20)), level: 0)
            window.display()
            CATransaction.flush()
        }
        measure("candidate window, same size") { show($0, choices) }
        measure("candidate window, other size") { show($0, $0 % 2 == 0 ? choices : glance) }
        measure("candidate window, other place") { show($0, choices, 300 + $0) }
        measure("candidate window, opening") { window.hide(); show($0, choices) }
        window.hide()
    }

    @Test func theScreenOfTheText() {
        let screens = [NSRect(x: 0, y: 0, width: 1000, height: 800), NSRect(x: 1000, y: 0, width: 1000, height: 800)]
        func index(_ x: CGFloat, _ y: CGFloat = 400) -> Int? {
            CandidateWindow.index(of: NSRect(x: x, y: y, width: 1, height: 20), among: screens)
        }
        #expect(index(500) == 0 && index(999) == 0 && index(1000) == 1 && index(1500) == 1)
        // Just outside, as some apps say at the end of a line.
        #expect(index(2000) == 1 && index(3000) == nil && index(500, 800) == 0)
    }
}
