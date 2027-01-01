import AppKit
import SururiCore
import Testing
@testable import SururiUI

/// Made up, like everything in the pictures.
private let text = "明日は休む。何かあれば同僚に連絡して。"
private let polite = [Way("明日は休ませていただきます。何かあれば同僚にご連絡ください。", .polite), Way("明日はお休みします。", .polite)]
private let english = [
    Way("I'll take tomorrow off, so please get in touch with my colleague if anything comes up.", .english, meaning: "明日は休みますので、何かあれば同僚に連絡してください。"),
    Way("I'll be off tomorrow.", .english, meaning: "明日は休みます。"),
]
private let names = [Way("Number of unread messages", .english, meaning: "未読メッセージの数"), Way("unreadCount", .name), Way("unread_count", .name)]

private func selecting(_ index: Int, _ ways: Ways) -> Ways {
    var ways = ways
    ways.selected = index
    return ways
}

@MainActor @Suite struct WaysViewTests {
    private let all = Ways(text, polite + english, isComplete: true)

    private func rows(_ view: WaysView) -> [NSRect] { (0..<view.rowCount).map(view.frame(ofRow:)) }

    @Test func theRowsOfAList() {
        let view = WaysView()
        let size = view.show(all)
        let rows = rows(view)
        #expect(rows.count == 4 && view.selectedRow == 0 && view.textStart == CandidateView.Metrics.numberedText)
        for (row, next) in zip(rows, rows.dropFirst()) { #expect(row.maxY == next.minY && row.width == size.width) }
        #expect(rows[0].minY > 0 && rows[3].maxY < size.height && size.width <= 520)
        // A long one takes more lines, and the meaning stands below it.
        #expect(rows[2].height > rows[3].height && rows[3].height > rows[1].height)
        // Selecting another one moves nothing.
        for i in 0..<4 { #expect(view.show(selecting(i, all)) == size && self.rows(view) == rows && view.selectedRow == i) }
    }

    /// Whoever is about to click on a row finds it where it was.
    @Test func nothingMovesWhenTheMeaningsCome() {
        let view = WaysView()
        let before = english.map { Way($0.text, $0.kind) }
        let size = view.show(Ways(text, polite + before))
        let some = rows(view)
        #expect(view.show(Ways(text, polite + [before[0], english[1]])) == size && rows(view) == some)
        #expect(view.show(all).width == size.width && rows(view)[...2] == some[...2])
        // What cannot be made leaves no gap.
        #expect(view.show(Ways(text, polite + before, isComplete: true)).height < size.height)
    }

    @Test func whileThereIsNothingAndWhenThereIsNone() {
        let view = WaysView()
        let size = view.show(Ways(text))
        #expect(view.isWaiting && view.selectedRow == nil && view.rowCount == 0 && view.accessibilityValue() as? String == "作っています")
        #expect(view.show(Ways(text, isComplete: true)) == size)
        #expect(!view.isWaiting && view.accessibilityValue() as? String == WaysView.inVain)
        _ = view.show(all)
        #expect(!view.isWaiting && view.accessibilityValue() == nil)
    }

    /// Each view has its own colours, and every row of it something to read.
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua]) func everyRowIsDrawn(_ look: NSAppearance.Name) throws {
        let view = WaysView()
        view.setFrameSize(view.show(all))
        let image = try drawn(view, look: look)
        func isDrawn(_ rect: NSRect) -> Bool {
            let back = image.colorAt(x: Int(rect.minX * 2) + 1, y: Int(rect.minY * 2) + 1)
            return stride(from: rect.minX, to: rect.maxX, by: 0.5).contains { x in
                stride(from: rect.minY, to: rect.maxY, by: 1).contains { image.colorAt(x: Int(x * 2), y: Int($0 * 2)) != back }
            }
        }
        for row in rows(view) { #expect(isDrawn(NSRect(x: 40, y: row.minY + 6, width: 120, height: row.height - 12))) }
        #expect(isDrawn(NSRect(x: 40, y: view.bounds.height - 26, width: 120, height: 14)))
    }

    @Test func theLightStandsStillIfThePersonWantsThat() {
        let view = WaysView()
        view.moves = { false }
        _ = view.show(Ways(text))
        #expect(view.phase == 0.5)
        _ = view.show(all)
        #expect(view.phase == 0)
    }

    @Test func whatVoiceOverFinds() throws {
        let view = WaysView()
        view.setFrameSize(view.show(selecting(3, all)))
        #expect(view.accessibilityRole() == .list && view.accessibilityLabel() == "ほかの言い方")
        let rows = try #require(view.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(rows.map { $0.accessibilityLabel() } == [
            polite[0].text + "、丁寧", polite[1].text + "、丁寧", english[0].text + "、英語、" + english[0].meaning!, "I'll be off tomorrow.、英語、明日は休みます。",
        ])
        #expect((view.accessibilitySelectedChildren() as? [NSAccessibilityElement])?.count == 1)
        var picked: [Int] = []
        view.onPick = { picked.append($0) }
        #expect(rows[2].accessibilityPerformPress() && picked == [2])
        // The same place has something else in it now.
        _ = view.show(Ways(text, names, isComplete: true))
        #expect(rows[2].accessibilityPerformPress() && picked == [2])
    }

    /// Draws the list into build/ui, to be looked at.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SURURI_PICTURES"] != nil)) func pictures() throws {
        let system = Palette.ask
        defer { Palette.ask = system }
        let cases: [(String, Ways)] = [
            ("waiting", Ways(text)), ("some", Ways(text, Array(polite))), ("meanings", Ways(text, polite + english.map { Way($0.text, $0.kind) })),
            ("all", all), ("third", selecting(2, all)), ("names", selecting(1, Ways("未読の件数", names, isComplete: true))), ("vain", Ways(text, isComplete: true)),
            ("one", Ways(text, [english[1]], isComplete: true)),
        ]
        func draw(_ ways: Ways, _ look: NSAppearance.Name, _ name: String, scale: CGFloat = 1) throws {
            let view = WaysView()
            view.moves = { false }
            let size = view.show(ways)
            view.setFrameSize(size)
            try picture(view, size: NSSize(width: size.width * scale, height: size.height * scale), look: look, name: "ways-" + name)
        }
        for (name, look) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            for (state, ways) in cases { try draw(ways, look, "\(state)-\(name)") }
            try draw(cases[4].1, look, "large-\(name)", scale: 1.5)
            Palette.ask = { (.controlAccentColor, true) }
            try draw(cases[4].1, look, "contrast-\(name)")
            Palette.ask = system
        }
    }
}

/// The ways in the window beside the text, which nobody sees here.
@MainActor @Suite final class WaysWindowTests {
    private var isOn = false
    private var said: [String] = []
    private lazy var window = CandidateWindow(speaker: Speaker(isOn: { [unowned self] in isOn }, say: { [unowned self] in said.append($0) }))
    private let few = Ways(text, [polite[1]])
    private let all = Ways(text, polite + english, isComplete: true)
    private let choices = panel(keys("kaigi"))

    init() { window.view.window?.alphaValue = 0 }

    isolated deinit { window.hide() }

    private func screen() throws -> NSRect { try #require(NSScreen.screens.first).visibleFrame }
    private func middle() throws -> TextPlace { TextPlace(NSRect(x: try screen().midX, y: try screen().midY, width: 1, height: 20)) }

    private func show(_ panel: Panel, _ place: TextPlace? = nil) throws -> NSWindow {
        window.show(panel, at: try place ?? middle(), level: 0)
        return try #require((window.ways.window ?? window.view.window))
    }

    @Test func itGrowsOnOneSideOfTheText() throws {
        let screen = try screen()
        for (x, y) in [
            (screen.midX, screen.midY), (screen.minX + 2, screen.midY), (screen.maxX - 3, screen.midY), (screen.midX, screen.minY + 30),
            (screen.midX, screen.minY + 380), (screen.midX, screen.maxY - 25),
        ] {
            let line = NSRect(x: x, y: y, width: 1, height: 20)
            var sides: Set<Bool> = []
            for ways in [Ways(text), few, all] {
                let frame = try show(.ways(ways), TextPlace(line)).frame
                #expect(screen.contains(frame) && !frame.intersects(line), "\(x) \(y) \(frame)")
                sides.insert(frame.minY > line.minY)
            }
            #expect(sides.count == 1)
            window.hide()
        }
    }

    @Test(arguments: [Material.paper, .glass]) func itTakesThePlaceOfTheChoices(_ material: Material) throws {
        let system = Material.ask
        defer { Material.ask = system }
        Material.ask = { material }
        var picked: [Int] = []
        window.onPick = { picked.append($0) }
        let panel = try show(choices)
        #expect(window.view.window === panel && window.ways.window == nil)
        #expect(try show(.ways(all)) === panel && window.view.window == nil && panel.isVisible)
        #expect(!panel.isKeyWindow && !panel.canBecomeMain)
        // It fills the window, and its rows are where they are drawn.
        #expect(window.ways.frame.size == panel.frame.size && window.ways.bounds.size == window.ways.show(all))
        let rows = try #require(window.ways.accessibilityChildren() as? [NSAccessibilityElement])
        #expect(rows.count == 4 && rows.allSatisfy { panel.frame.contains($0.accessibilityFrame()) })
        window.ways.onPick(3)
        // The choices are on a page, and these are not.
        let second = SururiUITests.panel(keys("kikaiwo") + [KeyPress(.space), KeyPress(.space), KeyPress(.pageDown)])
        #expect(try show(second) === panel && window.ways.window == nil)
        window.view.onPick(1)
        _ = try show(.ways(all))
        window.ways.onPick(1)
        #expect(picked == [3, 10, 1])
        window.hide()
        #expect(!panel.isVisible)
    }

    @Test func itStandsWhereTheTextStarts() throws {
        // So far to the left that there is room for all of it, also on a small screen.
        let place = TextPlace(NSRect(x: try screen().minX + 80, y: try screen().midY, width: 1, height: 20))
        window.askScale = { 1 }
        let plain = try show(.ways(all), place).frame
        #expect(plain.minX == (place.rect.minX - 36).rounded())
        window.hide()
        window.askScale = { 1.5 }
        let large = try show(.ways(all), place).frame
        #expect(large.width == (plain.width * 1.5).rounded(.up) && large.height == (plain.height * 1.5).rounded(.up))
        #expect(large.minX == (place.rect.minX - 36 * 1.5).rounded())
    }

    @Test func whatVoiceOverIsTold() throws {
        isOn = true
        _ = try show(.ways(Ways(text)))
        #expect(said.isEmpty)
        _ = try show(.ways(few))
        #expect(said == ["明日はお休みします。、丁寧、1 件以上のうち 1 件目"])
        // More of them come while it is being heard.
        _ = try show(.ways(Ways(text, [polite[1]] + english)))
        _ = try show(.ways(Ways(text, [polite[1]] + english, isComplete: true)))
        #expect(said.count == 1)
        _ = try show(.ways(selecting(2, Ways(text, [polite[1]] + english, isComplete: true))))
        #expect(said.count == 2 && said[1] == "I'll be off tomorrow.、英語、明日は休みます。、3 件中 3 件目")
        window.hide()
        _ = try show(.ways(Ways(text, isComplete: true)))
        _ = try show(.ways(Ways(text, isComplete: true)))
        #expect(said.count == 3 && said[2] == WaysView.inVain)
    }

    @Test func theLightGoesOutWithTheWindow() async throws {
        window.ways.moves = { true }
        _ = try show(.ways(Ways(text)))
        try await wait { self.window.ways.phase > 0 }
        window.hide()
        try await Task.sleep(for: .milliseconds(60))
        let last = window.ways.phase
        try await Task.sleep(for: .milliseconds(60))
        #expect(window.ways.phase == last)
        // And comes back with it.
        _ = try show(.ways(Ways(text)))
        try await wait { self.window.ways.phase != last }
        _ = try show(.ways(all))
        #expect(window.ways.phase == 0)
    }
}
