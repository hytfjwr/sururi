import AppKit
import Metal
import SururiCore
import Testing
@testable import SururiUI

@MainActor
final class FakeWelcomeHost: WelcomeHost {
    var source: InputSourceState { didSet { onSourceChange?() } }
    var other: String? { didSet { onSourceChange?() } }
    var onSourceChange: (() -> Void)?
    var words = SettingsWords("ja-JP", source: "ひらがな (するり)")
    var calls: [String] = []

    init(_ source: InputSourceState = .absent) { self.source = source }

    /// Brings the welcome to a page. That of selecting is only there once Sururi has been added.
    func turn(_ flow: WelcomeFlow?, to page: WelcomePage) {
        if page == .select { source = .added }
        while let flow, flow.next != nil, flow.page.rawValue < page.rawValue { flow.goOn() }
    }

    func openSystemSettings() { calls.append("system") }
    func selectSource() {
        calls.append("select")
        source = .selected
    }
    func openSettings(_ part: WelcomeSettingsPart) { calls.append("\(part)") }
}

/// A Mac on which nothing is ever shown. The time is told by the test, and so is what other windows do: those of other
/// tests are open at the same time.
@MainActor
private func surroundings(
    isDark: Bool = false, moves: Bool = true, draws: Bool = false, isSeen: Bool? = nil, apps: NotificationCenter = NotificationCenter(),
    windows: NotificationCenter = NotificationCenter(),
    screen: @escaping () -> WelcomeSurroundings.Screen = { .usual }, present: @escaping (NSWindow) -> Void = { _ in }
) -> WelcomeSurroundings {
    WelcomeSurroundings(
        screen: { _ in screen() },
        makePainter: { draws ? Painter() : nil }, isDark: { isDark }, moves: { moves }, isSpoken: { false }, present: present, isSeen: { _ in isSeen ?? draws },
        front: { 1 }, apps: apps, windows: windows, makeClock: { _, _, _ in nil })
}

extension WelcomeSurroundings.Screen {
    fileprivate static let usual = Self(frame: NSRect(x: 0, y: 0, width: 1680, height: 1050), visible: NSRect(x: 0, y: 80, width: 1680, height: 940), bar: 30, scale: 1)
    /// That of a small MacBook on which everything is shown larger.
    fileprivate static let narrow = Self(frame: NSRect(x: 0, y: 0, width: 1280, height: 800), visible: NSRect(x: 0, y: 76, width: 1280, height: 694), bar: 30, scale: 2)
    /// To the left of the usual one, and four times as large.
    fileprivate static let large = Self(
        id: 1, frame: NSRect(x: -3840, y: 100, width: 3840, height: 2160), visible: NSRect(x: -3840, y: 180, width: 3840, height: 2055), bar: 25, scale: 1)
}

/// A welcome that has begun, on the first page.
@MainActor
private final class Showing {
    let desk = Desk()
    let host: FakeWelcomeHost
    let apps = NotificationCenter(), windows = NotificationCenter()
    let window: WelcomeWindow
    var ends = 0
    var presented = 0

    /// Where the thread of this size is on the screen.
    func lies(_ size: CGSize) throws -> NSRect {
        let light = try #require(showing?.light), sky = try #require(light.contentView?.subviews.first), root = try #require(sky.layer)
        light.displayIfNeeded()
        func all(in layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap { all(in: $0) } }
        let layer = try #require(all(in: root).first { $0.bounds.size == size && ($0 is CAMetalLayer || $0 is CAShapeLayer) })
        return light.convertToScreen(sky.convert(layer.convert(layer.bounds, to: root), to: nil))
    }

    var screen: WelcomeSurroundings.Screen

    init(
        _ source: InputSourceState = .absent, moves: Bool = false, draws: Bool = false, isSeen: Bool? = nil,
        on screen: WelcomeSurroundings.Screen = .usual, first: Double = 6
    ) async throws {
        host = FakeWelcomeHost(source)
        self.screen = screen
        var count: () -> Void = {}, ask = { screen }
        let surroundings = surroundings(moves: moves, draws: draws, isSeen: isSeen, apps: apps, windows: windows, screen: { ask() }) { _ in count() }
        window = WelcomeWindow(host: host, method: desk.method, version: "1.2.3", surroundings)
        count = { [weak self] in self?.presented += 1 }
        ask = { [weak self] in self?.screen ?? screen }
        window.onClose = { [weak self] in self?.ends += 1 }
        window.show()
        try await wait { self.window.showing?.course != nil }
        pass(first)
    }

    var showing: WelcomeShowing? { window.showing }
    var course: WelcomeCourse? { window.showing?.course }
    var page: WelcomePage? { course?.flow.page }

    func pass(_ seconds: Double = 6) { for _ in 0..<Int(seconds * 10) { window.showing?.advance(by: 0.1) } }

    func button(_ title: String) -> WelcomeButton? {
        let view: NSView? = course?.spot == .corner ? course?.small : course?.stage
        return view.flatMap { all(in: $0) }?.compactMap { $0 as? WelcomeButton }.last { $0.title == title && !$0.isHiddenOrHasHiddenAncestor }
    }

    func press(_ title: String) throws {
        try #require(button(title), "no button \(title)").performClick(nil)
        pass()
    }
}

@MainActor private func all(in view: NSView) -> [NSView] { [view] + view.subviews.flatMap { all(in: $0) } }

@MainActor @Suite struct WelcomeFlowTests {
    @Test func nothingIsAddedYet() {
        let host = FakeWelcomeHost(), flow = WelcomeFlow(host)
        var seen: [WelcomePage] = [], waits: [Bool] = [], ends = 0
        flow.onTurn = { seen.append($0) }
        flow.onWait = { waits.append($0) }
        flow.onEnd = { ends += 1 }
        #expect(flow.pages == WelcomePage.allCases)
        flow.goOn()
        flow.add()
        #expect(flow.isWaiting && host.calls == ["system"])
        host.source = .added
        #expect(!flow.isWaiting && flow.page == .select && flow.hasAdded)
        flow.select()
        #expect(flow.page == .type)
        for _ in 0..<3 { flow.goOn() }
        #expect(seen == [.add, .select, .type, .short, .settings] && waits == [true, false] && ends == 1)
    }

    @Test func whatIsDoneIsLeftOut() {
        #expect(WelcomeFlow(FakeWelcomeHost(.added)).pages == [.title, .select, .type, .short, .settings])
        let flow = WelcomeFlow(FakeWelcomeHost(.selected))
        #expect(flow.pages == [.title, .type, .short, .settings])
        flow.goOn()
        #expect(flow.page == .type)
        flow.goBack()
        #expect(flow.page == .title && flow.previous == nil)
    }

    @Test func backWhileItIsBeingAdded() {
        let host = FakeWelcomeHost(), flow = WelcomeFlow(host)
        flow.goOn()
        flow.add()
        flow.goBack()
        #expect(!flow.isWaiting && flow.page == .add)
        // It may be there and selected in one step, and not only while the window makes room.
        host.source = .selected
        #expect(flow.page == .type && flow.hasAdded)
    }

    /// What has not been added cannot be selected.
    @Test func addingIsPutOff() {
        let host = FakeWelcomeHost(), flow = WelcomeFlow(host)
        flow.goOn()
        flow.goOn()
        #expect(flow.page == .type && host.calls == [])
        flow.goBack()
        #expect(flow.page == .add)
        // Somebody has opened the system settings without the button.
        host.source = .added
        #expect(flow.page == .select)
        flow.goOn()
        flow.goBack()
        #expect(flow.page == .select)
    }

    /// The list in the system settings begins with another one chosen, and "Add" takes that.
    @Test func somethingElseIsAdded() {
        let host = FakeWelcomeHost(), flow = WelcomeFlow(host)
        var others: [String?] = []
        flow.onOther = { others.append($0) }
        flow.goOn()
        host.other = "ABC"
        #expect(others == [])
        flow.add()
        host.other = "かな (ほか)"
        host.other = nil
        #expect(others == ["かな (ほか)", nil] && flow.isWaiting && flow.page == .add && !flow.hasAdded)
        host.source = .added
        #expect(others.count == 2 && !flow.isWaiting && flow.page == .select)
    }

    @Test func nothingIsAddedOnAnotherPage() {
        let host = FakeWelcomeHost(), flow = WelcomeFlow(host)
        flow.add()
        #expect(!flow.isWaiting && host.calls == [])
    }

    @Test func nobodyIsAskedAfterTheEnd() {
        let host = FakeWelcomeHost(), flow = WelcomeFlow(host)
        flow.end()
        #expect(host.onSourceChange == nil)
    }
}

/// One after the other, since all of them hear of the same windows.
@MainActor @Suite(.serialized) struct WelcomeWindowTests {
    @Test(arguments: [false, true]) func theWholeWayByItsButtons(moves: Bool) async throws {
        let it = try await Showing(moves: moves, draws: moves)
        it.pass(9)
        try it.press("はじめる")
        #expect(it.page == .add)
        try it.press("システム設定を開く")
        #expect(it.course?.spot == .corner && it.showing?.small != nil && it.showing?.soft?.ignoresMouseEvents == true)
        it.host.source = .added
        it.pass()
        #expect(it.page == .select && it.course?.spot == .page && it.showing?.small == nil && it.showing?.soft?.ignoresMouseEvents == false)
        it.course?.flow.select()
        it.pass()
        #expect(it.page == .type)
        try it.press("次へ")
        try it.press("次へ")
        #expect(it.page == .settings)
        try it.press("使いはじめる")
        #expect(!it.window.isVisible && it.ends == 1 && it.host.onSourceChange == nil)
    }

    @Test func backFromTheCorner() async throws {
        let it = try await Showing()
        it.course?.flow.goOn()
        it.course?.flow.add()
        it.pass()
        try it.press("システム設定を開く")
        #expect(it.host.calls == ["system", "system"] && it.course?.spot == .corner)
        try it.press("もどる")
        #expect(it.page == .add && it.course?.spot == .page && it.showing?.small == nil)
    }

    /// It names what is to be seen in the settings of this Mac, and what went wrong there.
    @Test func theWayThroughTheSystemSettings() async throws {
        let it = try await Showing()
        it.host.words = SettingsWords("en-JP", source: "Hiragana (Sururi)")
        it.course?.flow.goOn()
        it.course?.flow.add()
        it.pass()
        func says(_ text: String) -> Bool {
            guard let small = it.course?.small else { return false }
            return all(in: small).contains { ($0 as? NSTextField)?.stringValue.contains(text) ?? ($0 as? KeyName)?.accessibilityLabel()?.contains(text) ?? false }
        }
        #expect(["「Japanese」", "Hiragana (Sururi)", "「Add」", "「Edit…」"].allSatisfy(says))
        it.host.other = "Katakana (Other)"
        it.pass()
        #expect(says("「Katakana (Other)」が追加されました。") && says("Hiragana (Sururi)") && !says("「Edit…」"))
        it.host.other = nil
        it.pass()
        #expect(!says("Katakana") && says("「Edit…」"))
        it.host.source = .added
        it.pass()
        #expect(it.page == .select && it.course?.spot == .page)
    }

    @Test func addingIsSkipped() async throws {
        let it = try await Showing()
        try it.press("はじめる")
        try it.press("とばす")
        #expect(it.page == .type && it.host.calls == [])
    }

    /// The thread has a window of its own, under the one with the words. AppKit has its own mind about where the
    /// layer of a view begins.
    @Test(arguments: [false, true], [WelcomeSurroundings.Screen.usual, .large]) func theThreadLiesUnderItsWords(draws: Bool, screen: WelcomeSurroundings.Screen) async throws {
        let it = try await Showing(moves: draws, draws: draws, isSeen: true, on: screen, first: 15)
        guard !draws || it.course?.stage.loom != nil else { return }
        let page = try #require(it.showing?.page), zoom = screen.zoom, lift = screen.place.lift
        let around = draws ? WelcomeSky.margin : Point(0, 0)
        let size = draws ? CGSize(width: 940, height: 560 + lift) : WelcomeStage.size
        let thread = try it.lies(size)
        #expect(thread.minX == page.frame.minX - CGFloat(around.x) * zoom && thread.maxY == page.frame.maxY + CGFloat(around.y) * zoom)
        #expect(thread.size == CGSize(width: size.width * zoom, height: size.height * zoom))
        it.course?.flow.goOn()
        it.course?.flow.add()
        it.pass()
        #expect(try it.lies(WelcomeAside.size(.adding)) == it.showing?.small?.frame)
    }

    /// The last button to press in the system settings would be under the lower corner there.
    @Test(arguments: [false, true]) func theSmallPagesAreInTheUpperCornerOfANarrowScreen(draws: Bool) async throws {
        let it = try await Showing(moves: draws, draws: draws, isSeen: true, on: .narrow, first: 15)
        guard !draws || it.course?.stage.loom != nil else { return }
        func corner(_ side: WelcomeAside.Side) -> NSRect {
            let size = WelcomeAside.size(side)
            return NSRect(origin: NSPoint(x: 1280 - 4 - size.width, y: 800 - 38 - size.height), size: size)
        }
        it.course?.flow.goOn()
        it.course?.flow.add()
        it.pass()
        #expect(it.showing?.small?.frame == corner(.adding))
        #expect(try it.lies(WelcomeAside.size(.adding)) == it.showing?.small?.frame)
        try it.press("もどる")
        #expect(it.page == .add && it.course?.spot == .page && it.showing?.small == nil)
        // The person may also go to the system settings without waiting to be told how.
        it.course?.pause()
        it.pass()
        #expect(it.showing?.small?.frame == corner(.later))
        // The end of a thread would peep out at its edge.
        #expect(it.course?.small?.loom == nil)
    }

    /// The person may choose another size for the screen while the way is told.
    @Test func theWayGoesToTheOtherCornerWithTheScreen() async throws {
        let it = try await Showing(on: .narrow)
        it.course?.flow.goOn()
        it.course?.flow.add()
        it.pass()
        it.screen = .usual
        it.windows.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
        it.pass()
        #expect(it.showing?.small?.frame.origin == NSPoint(x: 1680 - WelcomeAside.size(.adding).width - 20, y: 20))
        #expect(it.course?.glow.frames(with: nil).map(\.place.w) == [0])
    }

    /// Without a graphics processor the light is one picture for each page, and the first page needs its own too.
    @Test func theStillLightIsThereFromTheFirstPageOn() async throws {
        let it = try await Showing(moves: false)
        let root = try #require(it.showing?.light?.contentView?.subviews.first?.layer), place = it.screen.place
        func all(in layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap { all(in: $0) } }
        var picture: CGImage?
        for _ in 0..<500 where picture == nil {
            try await Task.sleep(for: .milliseconds(10))
            picture = all(in: root).lazy.filter { $0.bounds.size == place.screen }.compactMap { $0.contents.map { $0 as! CGImage } }.first
        }
        let light = try #require(picture), data = [UInt8](try #require(light.dataProvider?.data as Data?))
        let words = (x: Int(place.left) + 100, y: Int(place.top) + 300)
        #expect(data[words.y * light.bytesPerRow + words.x * 4 + 3] > 230)
    }

    @Test func itClosesOnEveryPage() async throws {
        for page in WelcomePage.allCases {
            let it = try await Showing()
            it.host.turn(it.course?.flow, to: page)
            it.pass()
            #expect(it.page == page)
            it.showing?.page?.cancelOperation(nil)
            #expect(it.window.isVisible)
            it.pass()
            #expect(!it.window.isVisible && it.ends == 1, "\(page)")
        }
        // In the corner too, and with the keys of a window.
        let it = try await Showing()
        it.course?.pause()
        it.pass()
        let event = try keyEvent("w", code: 13, .command)
        #expect(it.showing?.small?.performKeyEquivalent(with: event) == true)
        it.pass()
        #expect(!it.window.isVisible && it.ends == 1)
    }

    /// It must not stand before an app that the person goes to.
    @Test func anotherAppComesToTheFront() async throws {
        let it = try await Showing()
        it.showing?.appCame(1)
        #expect(it.course?.spot == .page)
        it.showing?.appCame(2)
        it.pass()
        #expect(it.course?.isPaused == true)
        try it.press("つづける")
        #expect(it.course?.spot == .page)
        it.showing?.appCame(3)
        it.pass()
        it.window.show()
        it.pass()
        #expect(it.course?.spot == .page && it.ends == 0)
        it.apps.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        #expect(it.course?.isPaused == true)
    }

    /// Somebody opens it from the terminal and goes back to the browser, or closes the system settings after adding.
    @Test func whatWasMeantBeforeDoesNotPutItAside() async throws {
        let it = try await Showing(first: 0.5)
        func goesElsewhere(_ app: pid_t) {
            it.showing?.appCame(app)
            it.apps.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        }
        goesElsewhere(2)
        #expect(it.course?.spot == .page)
        it.course?.flow.goOn()
        it.course?.flow.add()
        it.pass()
        it.host.source = .added
        it.pass(2)
        goesElsewhere(3)
        #expect(it.page == .select && it.course?.spot == .page)
        // The clock goes on until that time is over, though nothing moves any more.
        #expect(it.course?.isStill == false)
        it.pass(1.5)
        #expect(it.course?.isStill == true)
        goesElsewhere(4)
        #expect(it.course?.isPaused == true)
    }

    /// A click is not for what cannot be seen yet, nor for what is on its way out.
    @Test func clicksGoToWhatIsSeen() async throws {
        let it = try await Showing(moves: true, draws: true, first: 0.5)
        guard it.course?.stage.loom != nil else { return }
        let soft = try #require(it.showing?.soft)
        #expect(soft.ignoresMouseEvents)
        it.pass(2)
        #expect(!soft.ignoresMouseEvents)
        it.course?.pause()
        it.pass(0.1)
        #expect(soft.ignoresMouseEvents)
    }

    /// The settings come before it, and it comes back when they close.
    @Test func anotherWindowOfSururi() async throws {
        let it = try await Showing()
        let other = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 10, height: 10), styleMask: .titled, backing: .buffered, defer: true)
        other.isReleasedWhenClosed = false
        it.windows.post(name: NSWindow.didBecomeKeyNotification, object: other)
        #expect(it.course?.isPaused == true)
        it.pass()
        it.windows.post(name: NSWindow.willCloseNotification, object: other)
        // The app from before comes to the front then.
        it.showing?.appCame(2)
        #expect(it.course?.spot == .page)
    }

    @Test func shownAgainWhileItGoes() async throws {
        let it = try await Showing(moves: true, draws: true)
        it.window.close()
        it.window.show()
        #expect(it.window.isVisible && it.ends == 0)
        try await wait { it.course != nil }
        #expect(it.course?.spot == .page)
        it.window.close()
        it.pass()
        #expect(it.ends == 1)
    }

    @Test func closedBeforeItBegins() async throws {
        let desk = Desk(), window = WelcomeWindow(host: FakeWelcomeHost(), method: desk.method, version: "1.2.3", surroundings())
        var ends = 0
        window.onClose = { ends += 1 }
        window.show()
        window.close()
        #expect(!window.isVisible && ends == 1)
        try await Task.sleep(for: .milliseconds(30))
        #expect(!window.isVisible)
    }

    /// A click during the opening only makes it hurry.
    @Test func theOpeningCanBeHurried() async throws {
        let it = try await Showing(moves: true, draws: true, first: 1.5)
        guard it.course?.stage.loom != nil else { return }
        #expect(it.showing?.page?.onTouch() == true)
        it.pass(1)
        #expect(it.showing?.page?.onTouch() == false)
        #expect(it.page == .title)
    }

    /// The person is typing somewhere else until they click here.
    @Test func itTakesNoKeys() async throws {
        let it = try await Showing()
        for panel in [it.showing?.soft, it.showing?.light] { #expect(panel?.canBecomeKey == false) }
        for panel in [it.showing?.soft, it.showing?.light, it.showing?.page] {
            #expect(panel?.styleMask.contains(.nonactivatingPanel) == true && panel?.isKeyWindow == false)
        }
        // Neither the blur nor the light lies over the menu bar.
        #expect(it.showing?.soft?.frame.maxY == 1020 && it.showing?.light?.frame.maxY == 1020)
    }

    /// A return or a click that comes just when the page turns was for the page before.
    @Test(arguments: [false, true]) func thePageAfterIsNotSkipped(draws: Bool) async throws {
        let it = try await Showing(.selected, moves: true, draws: draws, first: 12)
        let panel = try #require(it.showing?.page), stage = try #require(it.course?.stage), root = try #require(panel.contentView)
        let enter = try keyEvent("\r", code: 36)
        #expect(it.page == .title)
        for page in [WelcomePage.type, .short, .settings] {
            let button = try #require(stage.sheet?.subviews.compactMap { $0 as? WelcomeButton }.first { !$0.isQuiet })
            let middle = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: root)
            // The field of the practice keeps its return to itself.
            if it.page == .type { panel.makeFirstResponder(nil) }
            #expect(root.hitTest(middle) === button)
            panel.sendEvent(enter)
            #expect(it.page == page)
            for _ in 0..<4 {
                if page != .type { panel.sendEvent(enter) }
                #expect(!(root.hitTest(middle) is WelcomeButton))
                it.pass(0.1)
            }
            #expect(it.page == page)
            it.pass()
        }
    }

    /// The practice ends by itself, but not once more after the person has gone on.
    @Test func thePracticeTurnsThePageOnce() async throws {
        let it = try await Showing(.selected)
        func practise() throws {
            let panel = try #require(it.showing?.page), sheet = try #require(it.course?.stage.sheet as? TypeSheet)
            #expect(sheet.used == [] && sheet.field.string == "" && panel.firstResponder === sheet.field)
            func type(_ keys: String) throws { for key in keys { panel.sendEvent(try keyEvent(String(key))) } }
            func press(_ keys: (String, UInt16)...) throws { for (text, code) in keys { panel.sendEvent(try keyEvent(text, code: code)) } }
            try type(TypeSheet.sentence.keys)
            try press((" ", 49), ("\r", 36))
            it.pass(3)
            try type(TypeSheet.again.keys)
            try press(("\t", 48), ("\r", 36))
            #expect(sheet.used.count == 3 && it.page == .type)
        }
        try it.press("はじめる")
        try practise()
        it.pass()
        #expect(it.page == .short)
        // Whoever comes back begins anew.
        try it.press("もどる")
        #expect(it.page == .type)
        try practise()
        it.pass(1)
        try #require(it.button("次へ")).performClick(nil)
        #expect(it.page == .short)
        it.pass()
        #expect(it.page == .short)
        try it.press("もどる")
        try practise()
        // Even in the corner it goes on only as far as this.
        it.course?.pause()
        it.pass()
        it.course?.comeBack()
        it.pass()
        #expect(it.page == .short && it.ends == 0)
    }

    /// The system brings a window that is clicked, or shown again, before all the others of its level. The blur would
    /// lie over the light and the words.
    @Test func theBlurStaysBehindTheWords() async throws {
        let it = try await Showing()
        it.course?.pause()
        it.pass()
        let levels = [it.showing?.soft, it.showing?.light, it.showing?.page].compactMap { $0?.level.rawValue }
        #expect(levels.count == 3 && zip(levels, levels.dropFirst()).allSatisfy { $0 < $1 })
        #expect(it.showing?.small?.level == it.showing?.page?.level)
        // Over the Dock and under the menu bar.
        #expect(levels.allSatisfy { $0 > Int(CGWindowLevelForKey(.dockWindow)) && $0 < NSWindow.Level.mainMenu.rawValue })
    }

    /// On a large screen all of it is larger, and what is clicked is what is seen.
    @Test(arguments: [false, true]) func itGrowsWithTheScreen(draws: Bool) async throws {
        let it = try await Showing(moves: draws, draws: draws, on: .large, first: 15)
        let page = try #require(it.showing?.page), button = try #require(it.button("はじめる"))
        #expect(page.frame == NSRect(x: -2740, y: 180, width: 1640, height: 1040))
        #expect(it.showing?.soft?.frame == NSRect(x: -3840, y: 100, width: 3840, height: 2135) && it.showing?.light?.frame == it.showing?.soft?.frame)
        let seen = button.convert(button.bounds, to: nil)
        #expect(seen.size == NSSize(width: button.bounds.width * 2, height: button.bounds.height * 2))
        #expect(page.contentView?.hitTest(NSPoint(x: seen.maxX - 4, y: seen.minY + 4)) === button)
        it.course?.pause()
        it.pass()
        let small = try #require(it.showing?.small)
        #expect(small.frame == NSRect(x: -720, y: 140, width: 680, height: 320))
        // The person asks for it again, at the other screen.
        it.screen = .usual
        it.window.show()
        it.pass()
        #expect(page.frame == NSRect(x: 430, y: 80, width: 820, height: 520) && it.showing?.page === page)
        #expect(button.convert(button.bounds, to: nil).size == button.bounds.size)
        #expect(it.showing?.light?.frame == NSRect(x: 0, y: 0, width: 1680, height: 1020))
    }

    /// A clock that rests goes on when something happens, also with less movement.
    @Test func itRestsAndGoesOn() async throws {
        let it = try await Showing()
        it.pass(12)
        #expect(it.course?.isStill == true)
        it.course?.flow.goOn()
        #expect(it.course?.isStill == false)
    }

    @Test(arguments: [false, true]) func nothingIsLeft(draws: Bool) async throws {
        let desk = Desk()
        weak var showing: WelcomeShowing?, course: WelcomeCourse?, stage: WelcomeStage?, loom: Loom?, painter: Painter?
        weak var page: NSWindow?, light: NSWindow?, small: NSWindow?, sky: NSView?
        weak var device: (any MTLCommandQueue)?
        func use() async throws {
            let window = WelcomeWindow(
                host: FakeWelcomeHost(), method: desk.method, version: "1.2.3", surroundings(moves: draws, draws: draws))
            window.show()
            try await wait { window.showing?.course != nil }
            autoreleasepool {
                for _ in 0..<100 { window.showing?.advance(by: 0.1) }
                window.showing?.course?.pause()
                for _ in 0..<30 { window.showing?.advance(by: 0.1) }
                (showing, course) = (window.showing, window.showing?.course)
                (stage, loom, painter) = (course?.stage, course?.stage.loom, course?.stage.loom?.painter)
                (page, light, small) = (showing?.page, showing?.light, showing?.small)
                (sky, device) = (light?.contentView?.subviews.first, painter?.queue)
                window.close()
                for _ in 0..<60 { window.showing?.advance(by: 0.1) }
            }
            #expect(!window.isVisible)
        }
        try await use()
        func isLeft() -> [String] {
            let all: [(String, AnyObject?)] = [
                ("showing", showing), ("course", course), ("stage", stage), ("loom", loom), ("painter", painter), ("page", page), ("light", light),
                ("small", small), ("sky", sky), ("queue", device),
            ]
            return all.filter { $0.1 != nil }.map(\.0)
        }
        // AppKit lets go of views a moment later.
        for _ in 0..<300 {
            if autoreleasepool(invoking: { isLeft().isEmpty }) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(isLeft() == [])
    }
}

@MainActor @Suite struct WelcomeLookTests {
    @Test(arguments: [
        (1280, 800, 1), (1512, 982, 1), (1080, 1920, 1), (1920, 1080, 1), (2560, 1440, 1.25), (3440, 1440, 1.25), (3840, 2160, 2), (5120, 2880, 2.5),
    ]) func asLargeAsTheScreen(width: Double, height: Double, zoom: Double) {
        let screen = WelcomeSurroundings.Screen(frame: NSRect(x: 0, y: 0, width: width, height: height), visible: NSRect(x: 0, y: 70, width: width, height: height - 100), scale: 2)
        #expect(Double(screen.zoom) == zoom)
        // All of the page is on the screen, over the Dock and under the menu bar.
        #expect(screen.place.left >= 0 && screen.place.top * zoom >= 30 && screen.place.lift * zoom == 70)
    }

    @Test func theSettingsSpeakTheLanguageOfTheMac() {
        let words = ["ja-JP", "en-JP", "fr-FR"].map { SettingsWords($0, source: "") }
        #expect(words.map(\.language) == ["日本語", "Japanese", "japonais"])
        #expect(words.map(\.add) == ["追加", "Add", "Add"] && words.map(\.edit) == ["編集…", "Edit…", "Edit…"])
    }

    /// Of several, the list in the settings would have another one chosen from the start.
    @Test func onlyOneModeIsInTheList() throws {
        let support = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../Support")
        func read(_ path: String) throws -> [String: Any] {
            try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: support.appending(path: path)), format: nil) as? [String: Any])
        }
        let modes = try #require(read("Info.plist")["ComponentInputModeDict"] as? [String: Any]), all = try #require(modes["tsInputModeListKey"] as? [String: [String: Any]])
        #expect(Set(all.keys) == Set([InputMode.hiragana, .katakana, .roman].map(\.id)))
        for key in ["tsInputModeIsVisibleKey", "tsInputModeDefaultStateKey"] {
            #expect(all.filter { $0.value[key] as? Bool == true }.map(\.key) == [InputMode.hiragana.id], "\(key)")
        }
        #expect(modes["tsVisibleInputModeOrderedArrayKey"] as? [String] == [InputMode.hiragana.id])
        // The welcome looks for the name there.
        for language in ["ja", "en"] { #expect(try read("\(language).lproj/InfoPlist.strings")[InputMode.hiragana.id] is String) }
    }

    @Test(arguments: ["ja-JP", "en-JP", "de-DE"], [nil, "ABC", "Full-width Alphanumeric (Another Input Method)"]) func theSmallPageHasRoom(language: String, other: String?) {
        for side in [WelcomeAside.Side.adding, .later] {
            let small = WelcomeAside(
                side, SettingsWords(language, source: "Hiragana (Sururi)"), .light, moves: false, painter: nil, onBack: {}, onOpen: {}, onClose: {})
            small.tell(of: other)
            for _ in 0..<30 { small.advance(by: 0.1) }
            let parts = all(in: small).filter { $0 is NSTextField || $0 is KeyName || $0 is WelcomeButton }
            #expect(parts.count >= 3)
            for (i, part) in parts.enumerated() {
                let rect = part.convert(part.bounds, to: small)
                #expect(small.bounds.insetBy(dx: 8, dy: 8).contains(rect), "\(part) at \(rect)")
                for next in parts[(i + 1)...] {
                    let shared = rect.intersection(next.convert(next.bounds, to: small))
                    #expect(shared.isEmpty || min(shared.width, shared.height) < 3, "\(part) and \(next) share \(shared)")
                }
            }
        }
    }

    /// The course of the welcome at one page or in the corner, with everything where it ends up.
    private func course(
        _ look: WelcomeLook, _ page: WelcomePage, _ side: WelcomeAside.Side? = nil, painter: Painter?, _ desk: Desk, on place: WelcomePlace = Self.usual
    ) -> WelcomeCourse {
        let host = FakeWelcomeHost()
        let course = WelcomeCourse(host, desk.method, version: "1.2.3", look, place, moves: painter != nil, painter: painter)
        host.turn(course.flow, to: page)
        switch side {
        case .adding: course.flow.add()
        case .later: course.pause()
        case nil: break
        }
        for _ in 0..<120 { course.advance(by: 0.1) }
        return course
    }

    private static let states: [(WelcomePage, WelcomeAside.Side?)] = WelcomePage.allCases.map { ($0, nil) } + [(.add, .adding), (.add, .later)]
    private static let usual = WelcomePlace(screen: CGSize(width: 1680, height: 1050), lift: 84)
    private static let narrow = WelcomePlace(screen: CGSize(width: 1280, height: 800), lift: 76, bar: 30)
    private static let places: [(WelcomePage, WelcomeAside.Side?, WelcomePlace)] =
        states.map { ($0, $1, usual) } + [(.add, .adding, narrow), (.add, .later, narrow)]

    /// The light alone, as it lies over whatever is behind it.
    private func light(_ course: WelcomeCourse, _ painter: Painter?) throws -> CGImage {
        let size = course.glow.place.screen, frames = course.glow.frames(with: course.stage.loom?.picture().frame)
        guard let painter else {
            let last = try #require(frames.last)
            return try #require(StillLight.draw(last, size))
        }
        let (width, height) = (Int(size.width), Int(size.height))
        let target = try #require(painter.texture(width, height, Painter.format, .shared)), commands = try #require(painter.queue.makeCommandBuffer())
        painter.draw(lights: frames, size: Point(Float(width), Float(height)), into: target, commands)
        commands.commit()
        commands.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let colors = try #require(CGColorSpace(name: CGColorSpace.sRGB)), pixels = try #require(CGDataProvider(data: Data(bytes) as CFData))
        return try #require(CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: colors,
            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue), provider: pixels,
            decode: nil, shouldInterpolate: false, intent: .defaultIntent))
    }

    /// Every text that stands on the light, where it is on the screen, and its colour.
    private func texts(_ course: WelcomeCourse) throws -> [(String, CGRect, NSColor)] {
        let root: NSView = course.spot == .corner ? try #require(course.small) : course.stage, place = course.glow.place
        let origin = course.spot == .corner ? course.smallRect.origin : CGPoint(x: place.left, y: place.top)
        return all(in: root).filter { !$0.isHiddenOrHasHiddenAncestor }.compactMap { view in
            let rect = view.convert(view.bounds, to: root).offsetBy(dx: origin.x, dy: origin.y)
            if let label = view as? NSTextField, let color = label.attributedStringValue.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor {
                return (label.stringValue, rect, color)
            }
            if let button = view as? WelcomeButton, button.isQuiet { return (button.title, rect.insetBy(dx: 8, dy: 6), course.look.second) }
            if view is OwnField { return ("the typed text", rect, course.look.label) }
            return nil
        }
    }

    /// The desktop behind it may be white or black. What counts is the mean of three by three points, since
    /// the grain is finer than a stroke of a letter.
    @Test(arguments: [false, true], [false, true]) func everyTextCanBeRead(isDark: Bool, draws: Bool) throws {
        let painter = draws ? Painter() : nil
        if draws, painter == nil { return }
        let desk = Desk(), look = isDark ? WelcomeLook.dark : .light
        var lowest = 21.0
        // Without the graphics processor it is much slower, and the pages are much the same.
        for (page, side, place) in Self.places where draws || page == .title || page == .type || side == .adding || place == Self.narrow {
            let course = course(look, page, side, painter: painter, desk, on: place)
            // The light drifts, so not only at one moment.
            for _ in 0..<(draws ? 2 : 1) {
                let image = try light(course, painter), data = [UInt8](try #require(image.dataProvider?.data as Data?)), row = image.bytesPerRow
                let (red, blue) = draws ? (2, 0) : (0, 2)
                let texts = try texts(course)
                #expect(texts.count >= 2)
                for (text, rect, color) in texts {
                    let ink = Palette.parts(color), alpha = Double(color.alphaComponent)
                    // What is to be written stands there faintly. Its letters are large, and the keys for it are over it.
                    let goal = text == TypeSheet.example ? Contrast.shape : Contrast.enough
                    var worst = 21.0
                    for y in stride(from: Int(rect.minY), to: Int(rect.maxY) - 2, by: 5) {
                        for x in stride(from: Int(rect.minX), to: Int(rect.maxX) - 2, by: 5) {
                            var sum = SIMD4<Double>.zero
                            for k in 0..<9 {
                                let i = (y + k / 3) * row + (x + k % 3) * 4
                                sum += SIMD4(Double(data[i + red]), Double(data[i + 1]), Double(data[i + blue]), Double(data[i + 3])) / (255 * 9)
                            }
                            for back in [0.0, 1.0] {
                                let ground = SIMD3(sum.x, sum.y, sum.z) + (1 - sum.w) * back
                                worst = min(worst, Contrast.worst(Contrast.mix(ground, ink, alpha), [ground]))
                            }
                        }
                    }
                    if goal == Contrast.enough { lowest = min(lowest, worst) }
                    #expect(worst >= goal, "\(text) on \(page) \(side.map { "\($0)" } ?? "") at \(place.screen.width)")
                }
                for _ in 0..<30 { course.advance(by: 0.1) }
            }
        }
        #expect(lowest < 21)
        if ProcessInfo.processInfo.environment["SURURI_PICTURES"] == "1" { print("the lowest contrast of the welcome is", lowest) }
    }

    /// What is pressed in the system settings, from the upper left of their window: the first button, the first word
    /// of the row to choose, and the last button.
    private static let presses: [(String, CGRect)] = [
        ("+", CGRect(x: 54, y: 515, width: 24, height: 24)), ("the row", CGRect(x: 332, y: 157, width: 74, height: 25)),
        ("Add", CGRect(x: 554, y: 464, width: 70, height: 24)),
    ]

    /// The window of the system settings comes up in the middle between the menu bar and the Dock, 723 by 625 points
    /// large. The sizes are those of MacBooks and small displays, some with everything shown larger.
    @Test(arguments: [false, true]) func nothingToPressIsUnderTheLight(draws: Bool) throws {
        let painter = draws ? Painter() : nil
        if draws, painter == nil { return }
        let desk = Desk()
        let sizes: [(CGFloat, CGFloat)] = [(1024, 768), (1280, 800), (1440, 900)] + (draws ? [(1147, 745), (1280, 1024), (1352, 878), (1512, 982), (1728, 1117)] : [])
        for (width, height) in sizes {
            let place = WelcomePlace(screen: CGSize(width: width, height: height), lift: 76, bar: 30)
            let left = (width - 723) / 2, top = (place.bar + height - place.lift - 625) / 2
            for side in [WelcomeAside.Side.adding, .later] {
                let course = course(.light, .add, side, painter: painter, desk, on: place)
                for _ in 0..<(draws ? 3 : 1) {
                    let image = try light(course, painter), data = [UInt8](try #require(image.dataProvider?.data as Data?))
                    for (name, rect) in Self.presses {
                        let part = rect.offsetBy(dx: left, dy: top)
                        var sum = 0
                        for y in Int(part.minY)..<Int(part.maxY) { for x in Int(part.minX)..<Int(part.maxX) { sum += Int(data[y * image.bytesPerRow + x * 4 + 3]) } }
                        let cover = Double(sum) / Double(255 * Int(part.width) * Int(part.height))
                        #expect(cover < 0.25 && !part.intersects(course.smallRect), "\(name) at \(width) x \(height), \(side)")
                    }
                    for _ in 0..<30 { course.advance(by: 0.1) }
                }
            }
        }
    }

    /// The light at the upper edge is there only while the small page is, and takes no work before and after.
    @Test(arguments: [false, true]) func theUpperLightComesAndGoes(moves: Bool) {
        let desk = Desk(), host = FakeWelcomeHost()
        func hangs(_ course: WelcomeCourse, after seconds: Double) -> [Bool] {
            for _ in 0..<Int(seconds * 10) { course.advance(by: 0.1) }
            return course.glow.frames(with: nil).map { $0.place.w == 1 }
        }
        let course = WelcomeCourse(host, desk.method, version: "1.2.3", .light, Self.narrow, moves: moves, painter: moves ? Painter() : nil)
        #expect(hangs(course, after: 12) == [false])
        course.flow.goOn()
        #expect(hangs(course, after: 4) == [false])
        course.flow.add()
        #expect(Set(hangs(course, after: 0.3)) == [false, true])
        #expect(hangs(course, after: 4) == [true] && course.glow.still.place.w == 1 && course.glow.softness == 0)
        course.flow.goBack()
        #expect(Set(hangs(course, after: 0.3)) == [false, true] && course.glow.still.place.w == 0)
        #expect(hangs(course, after: 4) == [false])
        course.pause()
        #expect(hangs(course, after: 4) == [true])
        course.comeBack()
        #expect(hangs(course, after: 4) == [false])
        course.flow.add()
        #expect(hangs(course, after: 4) == [true])
        course.close()
        #expect(hangs(course, after: 0.3) == [true])
        #expect(hangs(course, after: 4) == [] && course.isOver)
    }

    @Test func voiceOverFindsEverything() throws {
        let desk = Desk()
        for (page, side) in Self.states {
            let course = course(.light, page, side, painter: nil, desk)
            let root: NSView = side == nil ? course.stage : try #require(course.small)
            let views = all(in: root).filter { !$0.isHiddenOrHasHiddenAncestor }
            let headings = views.filter { $0.accessibilityRole()?.rawValue == "AXHeading" }
            #expect(headings.count == 1, "\(page) \(side.map { "\($0)" } ?? "")")
            #expect(headings.allSatisfy { !($0.accessibilityValue() as? String ?? $0.accessibilityLabel() ?? "").isEmpty })
            let buttons = views.compactMap { $0 as? WelcomeButton }
            #expect(buttons.count >= 2 && buttons.contains { $0.title == "とじる" })
            for button in buttons {
                #expect(button.cell?.accessibilityRole() == .button && button.cell?.accessibilityTitle() == button.title)
                #expect(button.canBecomeKeyView && button.acceptsFirstMouse(for: nil))
            }
        }
    }

    /// The mark of the last page is the one that is really in the menu bar.
    @Test func theMarkIsThatOfTheIcons() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../../art/mark/strokes.svg")
        let drawing = try String(contentsOf: file, encoding: .utf8)
        for path in [Figure.markPath, Figure.smallMarkPath] { #expect(drawing.contains("\"\(path)\"")) }
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["SURURI_PICTURES"] == "1")) func pictures() async throws {
        let desk = Desk(), painter = Painter()
        for (look, name, desktop) in [(WelcomeLook.light, NSAppearance.Name.aqua, 0.86), (.dark, .darkAqua, 0.12)] {
            for (canvas, suffix) in [(painter, ""), (nil, "-still")] where canvas != nil || suffix != "" {
                for (page, side, place) in Self.places where suffix == "" || page == .title || page == .settings || place == Self.narrow {
                    let course = course(look, page, side, painter: canvas, desk, on: place), size = place.screen
                    let view = NSView(frame: NSRect(origin: .zero, size: size)), sky = NSImageView(frame: view.bounds)
                    sky.image = NSImage(cgImage: try light(course, canvas), size: size)
                    view.addSubview(sky)
                    let part: NSView = side == nil ? course.stage : try #require(course.small)
                    let origin = side == nil ? CGPoint(x: place.left, y: place.top) : course.smallRect.origin
                    let figure = side == nil ? page.figure : side == .adding ? .plus : nil
                    if let figure {
                        let line = StrokeView(figure.stroke, look.accent, part.frame.size)
                        line.setFrameOrigin(NSPoint(x: origin.x, y: size.height - origin.y - part.frame.height))
                        view.addSubview(line)
                    }
                    // On a screen it is a window of its own, and there are gaps in it for the thread.
                    let alone = try #require(NSBitmapImageRep(
                        bitmapDataPlanes: nil, pixelsWide: Int(part.frame.width) * 2, pixelsHigh: Int(part.frame.height) * 2, bitsPerSample: 8,
                        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
                    alone.size = part.frame.size
                    part.cacheDisplay(in: part.bounds, to: alone)
                    let words = NSImageView(frame: NSRect(x: origin.x, y: size.height - origin.y - part.frame.height, width: part.frame.width, height: part.frame.height))
                    words.image = NSImage(size: part.frame.size)
                    words.image?.addRepresentation(alone)
                    view.addSubview(words)
                    try picture(
                        view, size: size, look: name,
                        name: "welcome-\(side.map { "\($0)" } ?? "\(page)")\(place == Self.narrow ? "-narrow" : "")\(suffix)-\(look.isDark ? "dark" : "light")",
                        ground: NSColor(white: desktop, alpha: 1))
                }
            }
        }
    }
}

/// The stroke of a page, which the layers of the welcome draw on a screen.
private final class StrokeView: NSView {
    private let stroke: Stroke, color: NSColor

    init(_ stroke: Stroke, _ color: NSColor, _ size: NSSize) {
        (self.stroke, self.color) = (stroke, color)
        super.init(frame: NSRect(origin: .zero, size: size))
    }

    required init?(coder: NSCoder) { fatalError("not used") }
    override var isFlipped: Bool { true }
    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.addPath(stroke.path)
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(CGFloat(stroke.brush) * 2)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.strokePath()
    }
}
