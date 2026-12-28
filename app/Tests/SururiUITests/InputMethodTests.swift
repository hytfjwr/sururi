import AppKit
import SururiCore
import SururiStore
import Testing
@testable import SururiUI

/// Waits for something that takes its time, however busy the computer is.
@MainActor
func wait(until isDone: () -> Bool) async throws {
    for _ in 0..<1000 where !isDone() { try await Task.sleep(for: .milliseconds(5)) }
}

@MainActor
@Suite struct InputMethodTests {
    @Test func theMenuSaysWhyNothingIsRecorded() {
        let desk = Desk()
        func titles() -> [String] { desk.typing.menu().items.filter { !$0.isSeparatorItem }.map(\.title) }
        let plain = ["履歴を探す…", "確定した文を記録する", "設定…", "するりについて"]
        #expect(titles() == plain && desk.typing.menu().items[1].state == .on)

        desk.preferences.excludedApps = ["com.example.editor"]
        #expect(titles()[2] == "このアプリでは記録しません" && !desk.typing.menu().items[2].isEnabled)
        desk.isSecure = true
        #expect(titles()[2] == "パスワードを守るため、いまは記録していません")

        // While paused there is nothing to explain.
        desk.method.toggleRecording()
        #expect(titles() == plain && desk.typing.menu().items[1].state == .off)
        #expect(!desk.preferences.recordsHistory)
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
}
