import SururiCore
import Testing

@Suite struct FormTests {
    @Test(arguments: [
        ("<f6>", "らーめんだ"), ("<f7>", "ラーメンダ"), ("<f8>", "ﾗｰﾒﾝﾀﾞ"), ("<f9>", "ｒａ－ｍｅｎｄａ"), ("<f10>", "ra-menda"),
        ("<C-j>", "らーめんだ"), ("<C-k>", "ラーメンダ"), ("<C-;>", "ﾗｰﾒﾝﾀﾞ"), ("<C-l>", "ｒａ－ｍｅｎｄａ"),
        ("<C-'>", "ra-menda"),
    ])
    func whileTyping(key: String, text: String) {
        let t = Typist()
        t.type("ra-menda" + key)
        #expect(t.marked == text && t.focused == 0 && t.segments.count == 1 && t.isHidden)
    }

    @Test func halfWidthKatakana() {
        #expect(shown("pabiputwu,<f8>") == "ﾊﾟﾋﾞﾌﾟﾄｩ､")
        #expect(shown("vu[].<f8>") == "ｳﾞ｢｣｡")
        #expect(shown("ga1!<f8>") == "ｶﾞ1!")
    }

    @Test func rawKeysCycle() {
        let t = Typist()
        t.type("google<f10>")
        for expected in ["GOOGLE", "Google", "google"] {
            t.type("<f10>")
            #expect(t.marked == expected)
        }
        t.type("<f9>")
        #expect(t.marked == "ｇｏｏｇｌｅ")
        t.type("<f9>")
        #expect(t.marked == "ＧＯＯＧＬＥ")
        t.type("<enter>")
        #expect(t.committed == "ＧＯＯＧＬＥ" && !t.rows.isEmpty)
    }

    @Test func onAFocusedPhrase() {
        let t = Typist()
        t.type("watasinonamae<space><right><f7>")
        #expect(t.segments == ["私の", "ナマエ"] && t.focused == 1)
        t.type("<f10>")
        #expect(t.segments == ["私の", "namae"])
        t.type("<space>")
        #expect(t.isListing && t.selected == 0 && t.segments[1] == t.choices[0].text)
        t.type("<f6><up>")
        #expect(t.selected == 0)
        t.type("<f6><enter>")
        #expect(t.committed == "私のなまえ")
    }

    @Test func aPhraseThatSplitsAKana() {
        // The boundary is inside what one key sequence made.
        let t = Typist()
        t.type("kya<space><S-left><f10>")
        #expect(t.segments.first == "ki")
    }

    @Test func pendingKeysStayAsTyped() {
        #expect(shown("kan<f10>") == "kan")
    }
}
