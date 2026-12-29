import AppKit

/// Something to ask before records are deleted.
struct Question: Equatable {
    var title: String
    var message: String
    /// The button that deletes.
    var confirm: String

    static let fewerRecords = Question(
        title: "古い履歴が消えます", message: "設定した件数を超えた分は、古いものから消えます。元には戻せません。", confirm: "消して変更")
    static let shorterTime = Question(
        title: "古い履歴が消えます", message: "設定した期間より古いものが消えます。元には戻せません。", confirm: "消して変更")
    static let newWords = Question(
        title: "辞書を新しく始めますか?", message: "読めなくなった辞書のファイルを消します。元には戻せません。", confirm: "消して始める")
    static let everything = Question(
        title: "履歴をすべて消しますか?", message: "暗号の鍵も捨てるので、元には戻せません。予測も最初の状態に戻ります。", confirm: "すべて消す")
}

/// How the person is asked and told things. Tests answer in place of the sheets.
@MainActor
struct Prompts {
    var ask: (NSWindow?, Question, @escaping (Bool) -> Void) -> Void
    /// Deleting did not work.
    var deletionFailed: (NSWindow?) -> Void

    static let alerts = Prompts(
        ask: { window, question, answer in
            guard let window else { return answer(false) }
            alert(question).beginSheetModal(for: window) { answer($0 == .alertFirstButtonReturn) }
        },
        deletionFailed: { window in
            guard let window else { return }
            let alert = NSAlert()
            alert.messageText = "消せませんでした"
            alert.informativeText = "履歴はそのまま残っています。もう一度お試しください。"
            alert.window.preventsApplicationTerminationWhenModal = false
            alert.beginSheetModal(for: window)
        })

    /// Return presses neither button, so nothing is deleted by accident. Esc cancels.
    static func alert(_ question: Question) -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = question.title
        alert.informativeText = question.message
        let confirm = alert.addButton(withTitle: question.confirm)
        confirm.hasDestructiveAction = true
        confirm.keyEquivalent = ""
        alert.addButton(withTitle: "キャンセル").keyEquivalent = "\u{1b}"
        // An update must be able to end the process.
        alert.window.preventsApplicationTerminationWhenModal = false
        return alert
    }
}
