import AppKit
import SururiCore
import Testing
@testable import SururiStore
@testable import SururiUI

/// Waits for something that takes its time, however busy the computer is: up to half a minute.
@MainActor
func wait(until isDone: () -> Bool) async throws {
    for _ in 0..<6000 where !isDone() { try await Task.sleep(for: .milliseconds(5)) }
}

@MainActor
@Suite struct InputMethodTests {
    @Test func theMenuSaysWhyNothingIsRecorded() {
        let desk = Desk()
        func titles() -> [String] { desk.typing.menu().items.filter { !$0.isSeparatorItem }.map(\.title) }
        let plain = ["履歴を探す…", "単語を登録…", "確定した文を記録する", "設定…", "使い方…", "するりについて"]
        #expect(titles() == plain && desk.typing.menu().items[2].state == .on)

        desk.preferences.excludedApps = ["com.example.editor"]
        #expect(titles()[3] == "このアプリでは記録しません" && !desk.typing.menu().items[3].isEnabled)
        desk.isSecure = true
        #expect(titles()[3] == "パスワードを守るため、いまは記録していません")

        // While paused there is nothing to explain.
        desk.method.toggleRecording()
        #expect(titles() == plain && desk.typing.menu().items[2].state == .off)
        #expect(!desk.preferences.recordsHistory)
    }

    /// The app in front says which of them has been chosen, and could name anything else.
    @Test func onlyWhatTheMenuHasCanBeAskedFor() {
        let desk = Desk()
        let actions = desk.typing.menu().items.compactMap(\.action)
        #expect(actions == InputMethod.Action.allCases.map(\.selector) && actions.allSatisfy(InputMethod.Action.has))
        for name in ["terminate:", "commitComposition:", "hidePalettes", "openHistory", "release"] {
            #expect(!InputMethod.Action.has(Selector((name))), "\(name)")
        }
        #expect(!InputMethod.Action.has(nil))
    }

    /// Whoever starts the process can give it arguments, and those come before what has been set.
    @Test func settingsDoNotComeFromTheCommandLine() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "sururi-ui-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = try #require(UserDefaults(suiteName: folder.appending(path: "defaults").path))
        defaults.setVolatileDomain(["recordsHistory": true, "excludedApps": [String]()], forName: UserDefaults.argumentDomain)
        let preferences = Preferences(defaults)
        #expect(!preferences.excludedApps.isEmpty)
        preferences.recordsHistory = false
        #expect(!preferences.recordsHistory)
    }

    /// The process that keeps the defaults can end before it has written them down.
    @Test func whatHasBeenSetHoldsThoughItIsLost() throws {
        final class Forgetful: UserDefaults, @unchecked Sendable {
            override func set(_ value: Any?, forKey key: String) {}
        }
        let preferences = Preferences(try #require(Forgetful(suiteName: "sururi-forgetful-\(UUID().uuidString)")))
        #expect(preferences.recordsHistory)
        preferences.recordsHistory = false
        preferences.excludedApps = ["com.example.editor"]
        preferences.historyDays = 30
        #expect(!preferences.recordsHistory && preferences.excludedApps == ["com.example.editor"])
        #expect(preferences.limits.seconds == 30 * 86400)
        preferences.recordsHistory = true
        preferences.excludedApps = []
        #expect(preferences.recordsHistory && preferences.excludedApps.isEmpty)
    }

    @Test func limitsReachTheStore() {
        let desk = Desk()
        _ = desk.method
        desk.preferences.historyCount = 50_000
        desk.preferences.historyDays = 30
        #expect(desk.store.limits == HistoryStore.Limits(count: 50_000, seconds: 30 * 86400))
    }

    @Test func aSentenceIsPastedWhereTheFocusIs() async throws {
        let desk = Desk()
        desk.typing.activate()
        try desk.type("ka")
        desk.method.paste("明日の会議です", desk.typing)
        try await wait { !desk.field.text.isEmpty }
        // What was being typed goes first, and only that is recorded.
        #expect(desk.field.text == "か明日の会議です")
        await desk.store.flush()
        #expect(desk.store.count == 1)
    }

    @Test func aSentenceWaitsForTheFocus() async throws {
        let desk = Desk()
        desk.typing.activate()
        desk.typing.deactivate()
        desk.method.pasteDelay = 600
        desk.method.paste("明日の会議です", desk.typing)
        await desk.settle()
        #expect(desk.field.text.isEmpty)
        desk.typing.activate()
        await desk.settle()
        #expect(desk.field.text == "明日の会議です")

        // An app that does not say so gets it a little later, and only once.
        desk.typing.deactivate()
        desk.method.pasteDelay = 0.02
        desk.method.paste("予定", desk.typing)
        try await wait { desk.field.text.hasSuffix("予定") }
        desk.typing.activate()
        await desk.settle()
        #expect(desk.field.text == "明日の会議です予定")
    }

    /// Two sentences for two fields, neither of which has the focus.
    @Test func noSentenceReplacesAnother() async throws {
        let desk = Desk()
        let field = FakeField()
        let other = Typing(desk.method, field)
        desk.method.pasteDelay = 0.02
        desk.method.paste("明日の会議です", desk.typing)
        desk.method.paste("予定", other)
        desk.method.paste("を送ります", other)
        try await wait { field.text.hasSuffix("を送ります") }
        #expect(desk.field.text == "明日の会議です" && field.text == "予定を送ります")
    }

    /// Some apps make a new field when the focus comes back to the old place.
    @Test func aNewFieldOfTheSameAppGetsTheSentence() async throws {
        let desk = Desk()
        desk.method.pasteDelay = 0.05
        desk.method.paste("明日の会議です", desk.typing)
        let field = FakeField()
        let other = Typing(desk.method, field)
        other.activate()
        await desk.settle()
        #expect(field.text == "明日の会議です")
        try await Task.sleep(for: .milliseconds(100))
        #expect(field.text == "明日の会議です" && desk.field.text.isEmpty)
    }

    /// The person has gone to another app, where the sentence does not belong.
    @Test func aFieldOfAnotherAppDoesNotGetTheSentence() async throws {
        for app in ["com.example.browser", nil] {
            let desk = Desk()
            desk.method.pasteDelay = 0.05
            desk.method.paste("明日の会議です", desk.typing)
            let field = FakeField()
            field.app = app
            let other = Typing(desk.method, field)
            var refused = 0
            desk.method.refuse = { refused += 1 }
            other.activate()
            try await wait { refused > 0 }
            // Nor does it get there when the delay is over.
            try await Task.sleep(for: .milliseconds(100))
            await desk.settle()
            #expect(field.text.isEmpty && desk.field.text.isEmpty && refused == 1)
        }
    }

    /// The focus had gone elsewhere before the sentence was chosen.
    @Test func whoHasTheFocusDecidesWhereASentenceGoes() async throws {
        for (app, text) in [("com.example.browser", ""), ("com.example.editor", "明日の会議です")] {
            let desk = Desk()
            desk.method.pasteDelay = 0.02
            let field = FakeField()
            field.app = app
            let other = Typing(desk.method, field)
            other.activate()
            var refused = 0
            desk.method.refuse = { refused += 1 }
            desk.method.paste("明日の会議です", desk.typing)
            try await wait { refused > 0 || !field.text.isEmpty }
            await desk.settle()
            #expect(field.text == text && desk.field.text.isEmpty)
        }
    }

    /// A sentence from the history is no password, and the screen would not show where it went.
    @Test func aSentenceDoesNotGoWhereAPasswordIsTyped() async throws {
        for isSame in [true, false] {
            let desk = Desk()
            var refused = 0
            desk.method.refuse = { refused += 1 }
            let field = FakeField()
            let other = Typing(desk.method, field)
            desk.typing.activate()
            desk.typing.deactivate()
            desk.method.paste("明日の会議です", desk.typing)
            desk.isSecure = true
            (isSame ? desk.typing : other).activate()
            await desk.settle()
            #expect(refused == 1 && field.text.isEmpty && desk.field.text.isEmpty)
        }
    }

    @Test func nothingIsLostWhenTheProcessEnds() async throws {
        let desk = Desk()
        desk.typing.activate()
        try desk.type("asita ")
        #expect(desk.field.text.isEmpty)
        await desk.method.finish()
        #expect(desk.field.text == "明日" && desk.field.marked.isEmpty && desk.store.count == 1)
        // Without the focus there is nothing to commit.
        desk.typing.deactivate()
        let calls = desk.field.calls
        await desk.method.finish()
        #expect(desk.field.calls == calls)
    }

    /// The disk is slow, and the person types on.
    @Test func whatIsTypedWhileTheProcessEnds() async throws {
        let desk = Desk()
        desk.typing.activate()
        try desk.type("asita ")
        desk.store.queue.suspend()
        let end = Task { await desk.method.finish() }
        try await wait { desk.field.text == "明日" }
        try desk.type("kaigi ")
        try desk.enter()
        try desk.type("yotei ")
        desk.store.queue.resume()
        await end.value
        #expect(desk.field.text == "明日会議予定" && desk.field.marked.isEmpty)
        #expect(desk.store.count == 3)
    }

    /// The history is on the disk by then, and only the user dictionary is late.
    @Test func whatIsTypedWhileTheWordsAreSaved() async throws {
        let desk = Desk()
        desk.typing.activate()
        try await desk.register("するり", "Sururi")
        desk.words.queue.suspend()
        let end = Task { await desk.method.finish() }
        try await Task.sleep(for: .milliseconds(50))
        try desk.type("kaigi ")
        desk.words.queue.resume()
        await end.value
        #expect(desk.field.text == "会議" && desk.field.marked.isEmpty && desk.store.count == 1)
    }
}
