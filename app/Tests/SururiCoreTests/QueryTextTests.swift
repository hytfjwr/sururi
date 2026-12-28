import SururiCore
import Testing

/// Types keys, written as for `Typist`, into the query line.
private func type(_ keys: String, into line: inout QueryText) {
    for press in Typist.parse(keys) {
        switch press.key {
        case .character(let c): line.type(c)
        case .space: line.space()
        case .backspace: line.backspace()
        case .delete: line.delete()
        case .left: line.left()
        case .right: line.right()
        case .home: line.home()
        case .end: line.end()
        default: Issue.record("no such key in a query line")
        }
    }
}

private func typed(_ keys: String) -> QueryText {
    var line = QueryText(dictionary)
    type(keys, into: &line)
    return line
}

@Suite struct QueryTextTests {
    @Test(arguments: [
        ("kaigi", "かいぎ", "kaigi"), ("kaig", "かいg", "kaig"), ("kan", "かn", "kan"), ("GitHub", "GitHub", "GitHub"),
        ("ra-men", "らーめn", "ra-men"), ("ra-menn", "らーめん", "ra-menn"), ("3.5", "3.5", "3.5"), ("1,000-2", "1,000-2", "1,000-2"),
        ("100%", "100%", "100%"), ("(a)", "(あ)", "(a)"), ("kaigi sh", "かいぎ sh", "kaigi sh"),
    ])
    func typing(keys: String, shown: String, query: String) {
        let line = typed(keys)
        #expect(line.shown == shown && line.query == query)
        #expect(line.cursor == shown.utf16.count)
    }

    @Test func theKeysOfAnEnglishWordStay() {
        let line = typed("github")
        #expect(line.query == "github" && line.shown == "GitHub")
        var moved = line
        type("<left><left><left><home><end>", into: &moved)
        #expect(moved.query == "github")
    }

    @Test func spacesBetweenTerms() {
        #expect(typed(" ").isEmpty && typed(" ").shown.isEmpty)
        let two = typed(" kaigi  siryou ")
        #expect(two.shown == "かいぎ しりょう " && two.query == "kaigi siryou ")
    }

    @Test func backspaceGoesBackIntoTheTermBefore() {
        var line = typed("kaigi ")
        line.backspace()
        #expect(line.shown == "かいぎ")
        line.backspace()
        #expect(line.shown == "かい" && line.query == "kai" && line.cursor == 2)
        type("a", into: &line)
        #expect(line.shown == "かいあ" && line.query == "kaia")
    }

    @Test func editingInsideATerm() {
        #expect(typed("ka<bs>").shown.isEmpty && typed("ka<bs>").isEmpty)
        #expect(typed("A<bs>ka").shown == "か")
        let middle = typed("aiu<left><bs>")
        #expect(middle.shown == "あう" && middle.cursor == 1 && middle.query == "au")
        let deleted = typed("kaigi<home><del>")
        #expect(deleted.shown == "いぎ" && deleted.cursor == 0)
        let right = typed("sasisu<home><right><right>ke")
        #expect(right.shown == "さしけす" && right.cursor == 3)
        // The cursor stays in the term that is being typed.
        let term = typed("kai si<left><left><left>")
        #expect(term.shown == "かい し" && term.cursor == 3)
    }

    @Test func pastedText() {
        var line = typed("kai")
        line.paste("会議")
        #expect(line.shown == "かい会議" && line.query == "kai会議" && line.cursor == 4)
        type("si", into: &line)
        #expect(line.shown == "かい会議し" && line.query == "kai会議si")
        for _ in 0..<5 { line.backspace() }
        #expect(line.isEmpty && line.shown.isEmpty && line.query.isEmpty)
        line.backspace()
        #expect(line.isEmpty)
    }

    @Test func pastedLinesAndControls() {
        var line = QueryText(dictionary)
        line.paste("\n資料\r\n\tを\u{7}送る")
        #expect(line.shown == "資料 を送る" && line.query == line.shown)
        line.clear()
        #expect(line.isEmpty && line.query.isEmpty)
        line.paste(String(repeating: "あ", count: 10_000))
        #expect(line.shown.count == 200 && line.query.count == 200)
    }
}
