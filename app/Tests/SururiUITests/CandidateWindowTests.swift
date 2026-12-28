import AppKit
import SururiCore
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

    @Test func theTextStartsUnderTheTyping() {
        let screen = NSRect(x: 0, y: 0, width: 1000, height: 800)
        let size = NSSize(width: 200, height: 100)
        let anchor = NSRect(x: 300, y: 500, width: 1, height: 20)
        #expect(CandidateWindow.frame(size, anchor, screen, above: false) == NSRect(x: 272, y: 396, width: 200, height: 100))
        // At the edges of the screen.
        #expect(CandidateWindow.frame(size, anchor.offsetBy(dx: 650, dy: 0), screen, above: false).maxX == 1000)
        #expect(CandidateWindow.frame(size, anchor.offsetBy(dx: -290, dy: 0), screen, above: false).minX == 0)
        // A text that has come close to the edge since the window opened.
        #expect(CandidateWindow.frame(size, anchor.offsetBy(dx: 0, dy: -450), screen, above: false).minY == 0)
        #expect(CandidateWindow.frame(size, anchor.offsetBy(dx: 0, dy: screen.height - 530), screen, above: true).maxY == screen.maxY)
        #expect(!CandidateWindow.isAbove(anchor, screen))
        let low = anchor.offsetBy(dx: 0, dy: -400)
        #expect(CandidateWindow.isAbove(low, screen))
        #expect(CandidateWindow.frame(size, low, screen, above: true).minY == 124)
    }

    /// Draws the window's content into build/ui, to be looked at.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SURURI_PICTURES"] != nil))
    func pictures() throws {
        for (name, look) in [("dark", NSAppearance.Name.darkAqua), ("light", .aqua)] {
            for (i, typed) in [keys("kaigi"), keys("arigatpu"), keys("kikaiwo") + [KeyPress(.space), KeyPress(.space)], keys("yorosikuonegai") + [KeyPress(.tab)]].enumerated() {
                let view = CandidateView()
                let content = try #require(CandidateWindow.content(panel(typed, past: samplePast()))).0
                try picture(view, size: view.show(content), look: look, name: "panel-\(i)-\(name)")
            }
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
            window.show(choices, at: NSRect(x: x, y: 600, width: 1, height: 20), level: 0)
            window.display()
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
