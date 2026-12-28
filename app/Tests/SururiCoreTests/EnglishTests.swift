import SururiCore
import Testing

/// English words are found among the romaji, without a switch.
@Suite struct EnglishTests {
    /// What is on the screen after each key.
    func steps(_ keys: String) -> [String] {
        let t = Typist()
        return Typist.parse(keys).map { t.press($0); return t.marked }
    }

    @Test func aWordAppearsWhileItIsTyped() {
        #expect(steps("harust") == ["ｈ", "は", "はｒ", "はる", "はるｓ", "はRust"])
        #expect(steps("rustde").suffix(2) == ["Rustd", "Rustで"])
    }

    /// Keys behind a word may go on with it, and look like that at once. Nothing jumps with Enter.
    @Test(arguments: ["herdr", "gksk", "mozc", "nginx", "kubectl", "zsh", "median", "Tokyo", "Tanaka", "www"])
    func aWordThatIsNotKnownIsInOnePiece(word: String) {
        #expect(steps(word).last == word && committed(word + "<enter>") == word)
        #expect(steps("kyouha" + word).last == "きょうは" + word)
        #expect(committed("kyouha" + word + "<enter>") == "きょうは" + word)
        #expect(committed(word + "<space><enter>") == word)
    }

    @Test(arguments: [
        ("konoapurike-syonharustdekaite", "このあぷりけーしょんはRustでかいて"), ("githubnipushsita", "GitHubにpushした"),
        ("slackderenrakusuru", "Slackでれんらくする"), ("kyouhaapigaii", "きょうはAPIがいい"),
        ("zoomnourl", "ZoomのURL"), ("pdfwosouhu", "PDFをそうふ"), ("typescriptto", "TypeScriptと"),
        ("example.comni", "example.comに"), ("src/main.rswo", "src/main.rsを"), ("v1.2.3wo", "v1.2.3を"),
        ("ec2wotateru", "EC2をたてる"), ("wi-figa", "Wi-Fiが"), ("wifiga", "wifiが"), ("c++de", "C++で"),
        ("3dpurinta-", "3Dぷりんたー"), ("machinelearningno", "machinelearningの"),
    ])
    func inJapanese(keys: String, text: String) {
        #expect(shown(keys) == text)
    }

    /// Japanese that starts like an English word, or that is spelled like one.
    @Test(arguments: [
        ("arigatou", "ありがとう"), ("demo", "でも"), ("node", "ので"), ("made", "まで"), ("sore", "それ"), ("site", "して"),
        ("are", "あれ"), ("kara", "から"), ("sono", "その"), ("konnnitiha", "こんにちは"), ("syuusei", "しゅうせい"),
        ("tesuto", "てすと"), ("sumaho", "すまほ"), ("guuguru", "ぐうぐる"), ("minasann", "みなさん"),
        ("otukaresamadesu", "おつかれさまです"), ("yorosikuonegaiitasimasu", "よろしくおねがいいたします"),
    ])
    func japaneseStays(keys: String, text: String) {
        #expect(shown(keys) == text)
        #expect(committed(keys + "<enter>") == text)
    }

    @Test func aCapitalBeginsAWordThatEndsByItself() {
        #expect(shown("APIwotukau") == "APIをつかう" && shown("RUSTde") == "RUSTで")
        #expect(shown("Bloodde") == "Bloodで" && shown("kyouhaGoogleni") == "きょうはGoogleに")
    }

    @Test func aSentenceIsConverted() {
        let t = Typist()
        t.type("konoapurike-syonharustdekaite<space>")
        #expect(t.segments == ["この", "アプリケーションは", "Rustで", "書いて"])
        t.type("<enter>")
        #expect(t.committed == "このアプリケーションはRustで書いて")
        #expect(Record.read(t.rows)[0].segments.map(\.reading) == ["この", "あぷりけーしょんは", "rustで", "かいて"])
    }

    @Test func otherWaysToWriteAWord() {
        let t = Typist()
        t.type("rust<space><space>")
        #expect(t.choices.map(\.text) == ["Rust", "rust", "RUST", "Ｒｕｓｔ"])
        #expect(shown("wifi<space>") == "Wi-Fi")
    }

    // MARK: Words of both languages

    @Test(arguments: [("demo", "demo"), ("node", "node"), ("ai", "AI"), ("demoha", "demoは"), ("site", "site")])
    func theEnglishWordIsOfferedAsWell(keys: String, word: String) {
        let t = Typist()
        t.type(keys + "<space><space><space>")
        #expect(t.selected == 2 && t.choices[2].text == word && t.choices.filter { $0.text == word }.count == 1)
        t.type("<enter>")
        #expect(t.committed == word)
        #expect(Record.read(t.rows)[0].segments[0].reading.first?.isASCII == true)
    }

    @Test func theJapaneseWordIsOfferedAsWell() {
        let t = Typist()
        t.type("nodewo<space><space>")
        #expect(t.choices[0].text == "nodeを" && t.choices.contains { $0.text == "のでを" })
        // Not for a word that is no kana.
        t.type("<esc><esc>rustwo<space><space>")
        #expect(!t.choices.contains { $0.text.contains("る") })
    }

    @Test func noEnglishWhereItMakesNoSense() {
        for keys in ["watasiha", "kaisya", "youka", "aite", "saseru", "sonoato"] {
            let t = Typist()
            t.type(keys + "<space><space>")
            let words = t.choices.map(\.text).filter { $0.contains { $0.isASCII && $0.isLetter } }
            // Only the keys themselves.
            #expect(words.allSatisfy { keys.hasPrefix($0.prefix { $0.isASCII }) } && words.count <= 1, "\(keys): \(words)")
        }
    }

    @Test func aChoiceIsRemembered() throws {
        let t = Typist()
        t.type("demo<space><space><space><enter>")
        #expect(t.committed == "demo")
        t.session.past.recent = try HistoryIndex.empty.adding(t.rows)
        t.session.breakContext()
        t.type("demo")
        #expect(t.marked == "demo")
        t.type("wo<space>")
        #expect(t.marked == "demoを")
        t.type("<esc><esc>")

        // And back again.
        t.type("demo<f6><enter>")
        #expect(t.committed == "demoでも")
        t.clock.time += 60
        t.session.past.recent = try HistoryIndex.empty.adding(t.rows)
        t.type("demo<f6><enter>")
        t.session.past.recent = try HistoryIndex.empty.adding(t.rows)
        t.session.breakContext()
        t.type("demo")
        #expect(t.marked == "でも")
    }

    @Test func aWordWithItsOwnCasingIsRemembered() throws {
        let t = Typist()
        t.type("Bloodde<space><enter>")
        #expect(t.committed == "Bloodで")
        t.session.past.recent = try HistoryIndex.empty.adding(t.rows)
        t.session.breakContext()
        #expect(t.type("bloodde").last?.marked.segments[0].text == "Bloodで")
    }

    // MARK: Editing

    @Test(arguments: [
        // A word that loses a letter keeps its look, and becomes whole again.
        ("github<bs>", "GitHu"), ("github<bs>b", "GitHub"), ("github<bs><bs><bs><bs><bs><bs>", ""),
        // What was told by the text behind it stays without that text.
        ("nodewo<bs>", "node"), ("nodewo<bs>ha", "nodeは"),
        // Japanese with a key missing is no word, and turns back when it is mended.
        ("onegaisimsu<bs><bs>masu", "おねがいします"), ("onegaisimsu<left>a", "おねがいします"),
        ("arigatpu<bs><bs>ou", "ありがとう"),
        // Moving changes nothing.
        ("konorustde<left><left><right><home><end>", "このRustで"), ("typesc<left><end>", "typesc"), ("kan<left><right>", "かん"),
        ("typesc<left><end>ript", "TypeScript"),
        // In the middle.
        ("rust<home>kono", "このRust"), ("rustde<left>ha", "Rustはで"), ("rust<home><del>", "ust"), ("rust<left><bs>", "Rut"),
        ("kakikukeko<left><left>a", "かきくあけこ"),
    ])
    func editing(keys: String, text: String) {
        #expect(shown(keys) == text)
    }

    @Test func theCursorIsAmongTheLetters() {
        let t = Typist()
        t.type("konorust<left><left>")
        #expect(t.marked == "このRust" && t.reply.marked.cursor == 4)
        t.type("<bs>")
        #expect(t.marked == "このRst" && t.reply.marked.cursor == 3)
        t.type("u")
        #expect(t.marked.lowercased() == "このrust" && t.reply.marked.cursor == 4)
    }

    @Test func goingBackFromAConversion() {
        #expect(shown("rustdekaku<space><esc>") == "Rustでかく")
        #expect(shown("rustdekaku<space><esc>node") == "Rustでかくので")
    }

    // MARK: Width

    @Test(arguments: [
        ("(api)", "（API）"), ("rust!", "Rust！"), ("api?", "API？"), ("foo(bar)", "foo(bar)"), ("rust(gengo)", "Rust（げんご）"),
        ("Wi-", "Wi-"), ("A-ranku", "A-らんく"), ("A/Bte-suto", "A/Bてーすと"), ("10:30kara", "10:30から"), ("(3tu)", "(3つ)"),
        (".env", ".env"), ("--help", "--help"), ("info@example.com", "info@example.com"),
    ])
    func symbols(keys: String, text: String) {
        #expect(shown(keys) == text)
    }

    @Test func digitsOfAWordStayHalfWidth() {
        let t = Typist()
        t.session.settings.width.digits = .full
        t.type("ec2ga3dai")
        #expect(t.marked == "EC2が３だい")
        t.type("<esc>v1.10de10")
        #expect(t.marked == "v1.10で１０")
    }

    // MARK: Spaces

    @Test(arguments: [
        ("machine<space>learning<space>no<enter>", "machine learningの"), ("iphone<space>15<enter>", "iPhone 15"),
        ("github<space>niageru<enter>", "GitHubにあげる"), ("kyou<space>github<enter>", "今日GitHub"),
        ("machine<space><enter>learning<enter>", "machinelearning"), ("github<enter><space>", "GitHub"),
        // More than two of them, and those that end in a number or a mark.
        ("iphone<space>15<space>pro<enter>", "iPhone 15 pro"), ("python<space>3.12<space>release<enter>", "Python 3.12 release"),
        ("c++<space>code<enter>", "C++ code"), ("2027<space>nen<enter>", "2027ねん"),
        // What is typed in place of something else still comes behind a word.
        ("machine<space>l<bs>learning<enter>", "machine learning"), ("machine<space>ka<esc>learning<enter>", "machine learning"),
        ("machine<space>l<bs><space>learning<enter>", "machinelearning"),
        // It is the text that counts, not how it was read at first.
        ("github<space>demo<space><space><space><enter>", "GitHub demo"), ("machine<space>to<f10><enter>", "machine to"),
        ("github<space>nodewo<space><space><f6><enter>", "GitHubのでを"), ("github<space>demo<f7><enter>", "GitHubデモ"),
    ])
    func betweenWords(keys: String, text: String) {
        #expect(committed(keys) == text)
    }

    @Test func theSpaceIsShownAndBelongsToNoWord() {
        let t = Typist()
        t.type("machine<space>l")
        #expect(t.committed == "machine" && t.marked == "ｌ")
        t.type("earning")
        #expect(t.marked == " learning" && t.reply.marked.cursor == 9)
        t.type("<space>")
        #expect(t.segments == [" ", "learning"] && t.reply.marked.cursor == 1)
        t.type("<esc><home>")
        #expect(t.marked == " learning")
        t.type("<enter>")
        #expect(t.committed == "machine learning")
        let records = Record.read(t.rows)
        #expect(records.flatMap(\.segments).map(\.text) == ["machine", "learning"])
        #expect(records.map(\.flags) == [0, 0b101])
    }

    @Test func aSpaceBehindAWordIsHalfWidth() {
        let t = Typist()
        t.type("github<enter><space>")
        #expect(!t.reply.handled && t.reply.commit.isEmpty)
        t.type("<S-space>")
        #expect(t.reply.commit == "\u{3000}")
        t.type("ka<enter><space>")
        #expect(t.reply.commit == "\u{3000}")
    }

    // MARK: Function keys

    @Test(arguments: [
        ("rust<f10>", "rust"), ("rust<f10><f10>", "RUST"), ("rust<f9>", "ｒｕｓｔ"), ("node<f7>", "ノデ"),
        ("nodewo<f6>", "のでを"), ("nodewo<f8>", "ﾉﾃﾞｦ"), ("konorustde<f7>", "コノルstデ"),
    ])
    func functionKeys(keys: String, text: String) {
        #expect(shown(keys) == text)
    }

    @Test func aFormIsRecordedWithItsKeys() {
        let t = Typist()
        t.type("kana<f10><enter>nodewo<space><f7><enter>")
        #expect(Record.read(t.rows).map { $0.segments[0].reading } == ["kana", "のでを"])
    }

    // MARK: Suggestions

    @Test func suggestionsForWords() {
        let t = Typist()
        t.type("typesc")
        #expect(t.choices.contains { $0.text == "TypeScript" })
        t.type("<tab>")
        while t.marked != "TypeScript" && t.selected != nil { t.type("<tab>") }
        t.type("de<enter>")
        #expect(t.committed == "TypeScriptで")
    }

    @Test func mistakesAreStillCorrected() {
        let t = Typist()
        t.type("onegaisimsu")
        #expect(t.choices.contains { $0.isCorrection && $0.text == "お願いします" })
    }

    // MARK: The switch

    @Test func switchedOff() {
        let t = Typist()
        t.session.settings.findsEnglish = false
        t.type("rustde")
        #expect(t.marked == "るstで")
        t.type("<esc>rustga<space><space>")
        #expect(!t.choices.contains { $0.text.contains("Rust") })
        // Everything behind a capital is a letter until the text is committed.
        t.type("<esc><esc>kanAde,.<enter>de<enter>")
        #expect(t.committed == "かんAde,.で")
        t.type("machine<f10>Learning<enter><space>")
        #expect(t.committed.hasSuffix("machineLearning\u{3000}"))
    }

    /// Only a capital that is still there, in front of the cursor, makes letters of the keys.
    @Test(arguments: [
        ("kanA<bs>ka", "かんか"), ("watasiAPI<home>kyou", "きょうわたしAPI"), ("openAI", "おぺんAI"), ("kanAPI<left>ka", "かんAPkaI"),
        ("kkA", "っkA"), ("API<home>ka<end>de", "かAPIde"), ("APIde<left><left><bs><bs><bs>ka", "かde"),
    ])
    func lettersBehindACapital(keys: String, text: String) {
        let t = Typist()
        t.session.settings.findsEnglish = false
        t.type(keys)
        #expect(t.marked == text)
        t.type("<enter>")
        #expect(t.committed == text)
    }

    @Test(arguments: ["openAI", "amazonEC2", "onAir", "konnnitihaA"])
    func theKeysInFrontOfACapital(keys: String) {
        let t = Typist()
        t.session.settings.findsEnglish = false
        t.type(keys + "<f10>")
        #expect(t.marked == keys)
    }
}
