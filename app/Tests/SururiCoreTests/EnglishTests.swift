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
    @Test(arguments: ["herdr", "gksk", "mozc", "nginx", "kubectl", "zsh", "median", "Tokyo", "Tanaka", "Osaka", "www"])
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

    /// The last keys of these wait for more, and the kana in front of them is no word. Enter makes one of
    /// it, as nobody means あぼうt.
    @Test(arguments: [
        ("about", "あぼうｔ", "about"), ("and", "あんｄ", "and"), ("know", "kのｗ", "know"), ("canary", "かなｒｙ", "canary"),
        ("freedom", "freeどｍ", "freedom"), ("audio", "Audiお", "audio"), ("gke", "gけ", "GKE"), ("iostat", "iOSたｔ", "iostat"),
        ("korehaabout", "これはあぼうｔ", "これはabout"), ("any", "あｎｙ", "any"),
    ])
    func aWordInPartIsWholeInTheEnd(keys: String, marked: String, text: String) {
        #expect(shown(keys) == marked && committed(keys + "<enter>") == text)
        #expect(shown(keys + "<space>") == text)
        // In the middle of a text it has been seen, and stays.
        #expect(committed(keys + "<left><right><enter>") == MixedTextTests.settled(marked))
    }

    /// Once the cursor has passed them, keys that waited are the letters that were typed. A conversion
    /// that is given up does not make a word of them.
    @Test(arguments: [("kaits", "かいts"), ("kait", "かいt"), ("kakk", "かっk"), ("hony", "ほんy"), ("hon", "ほん"), ("sakis", "さきs")])
    func lettersThatWaitedStay(keys: String, text: String) {
        #expect(shown(keys + "<left>") == text)
        for after in ["<f6><esc>", "<space><esc>", "<space><space><esc>", "<right>", "<home><end>"] {
            #expect(shown(keys + "<left>" + after) == text && committed(keys + "<left>" + after + "<enter>") == text, "\(after)")
        }
    }

    /// A last n is ん, and what is in kana from end to end stays like that.
    @Test(arguments: [
        ("run", "るん"), ("pen", "ぺん"), ("won", "をん"), ("con", "こん"), ("korehapen", "これはぺん"), ("de1UP", "で1UP"),
    ])
    func whatCouldBeAWordStaysKana(keys: String, text: String) {
        #expect(committed(keys + "<enter>") == text)
    }

    /// Letters behind the cursor stay letters, although an n there could be the ん of what is typed.
    @Test(arguments: [("don't-", "n't-"), ("IKEAnDHC", "nDHC"), ("konon2.5", "n2.5"), ("konon2.5", "のn2.5")])
    func lettersBehindTheCursorStay(keys: String, back: String) {
        for more in ["ka", "sya", "te", "ho", "nihongo"] {
            let t = Typist()
            t.type(keys + String(repeating: "<left>", count: back.count) + more)
            let behind = Array(t.marked.utf16)[t.reply.marked.cursor...]
            #expect(String(decoding: behind, as: UTF16.self) == back, "\(more): \(t.marked)")
        }
    }

    /// The last key is missing, or a w laughs. That makes no word of the kana in front.
    @Test(arguments: [
        ("arigatougozaimas", "ありがとうございまs"), ("onegaisimas", "おねがいしまs"), ("itumad", "いつまd"), ("kakkoiiw", "かっこいいw"),
        ("otukaresamades", "おつかれさまでs"), ("wakarimasit", "わかりましt"), ("nodesuk", "のですk"),
    ])
    func aMissingKeyMakesNoWord(keys: String, text: String) {
        #expect(committed(keys + "<enter>") == text)
        let t = Typist()
        t.type(keys + "<space>")
        // Nor is it the S of a size.
        #expect(t.marked.filter { $0.isASCII && $0.isLetter } == String(text.last!), "\(t.marked)")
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

    /// Most of these hold a particle or the start of another word, as the de of Code.
    @Test(arguments: [
        ("Codekanri", "Codeかんり"), ("Datakanri", "Dataかんり"), ("Pagesakusei", "Pageさくせい"), ("Nodekanri", "Nodeかんり"),
        ("Demogamenn", "Demoがめん"), ("Modekirikae", "Modeきりかえ"), ("Suzukikakuninn", "Suzukiかくにん"),
        ("Tanakakanri", "Tanakaかんり"), ("Tshatu", "Tしゃつ"), ("Ssaizu", "Sさいず"), ("Tokyoeki", "Tokyoeki"),
        ("Agata", "Aがた"), ("Ogatadesu", "Oがたです"), ("Bgata", "Bがた"), ("ABgata", "ABがた"), ("Eme-ru", "Eめーる"),
        ("Zsedai", "Zせだい"), ("Ddoraibu", "Dどらいぶ"), ("githubTshatu", "githubTしゃつ"),
    ])
    func aCapitalInFrontOfAnotherWord(keys: String, text: String) {
        #expect(shown(keys) == text && committed(keys + "<enter>") == text)
        #expect(committed("kyouha" + keys + "<enter>") == "きょうは" + text)
    }

    @Test(arguments: [
        ("Agatadesu", "A型です"), ("Ogatano", "O型の"), ("Tshatuwo", "Tシャツを"), ("Codekanrino", "Code管理の"),
        ("atarasiiTshatugahosii", "新しいTシャツが欲しい"), ("watasihaBgatadesu", "私はB型です"),
    ])
    func aCapitalIsConvertedWithWhatIsBehindIt(keys: String, text: String) {
        #expect(shown(keys + "<space>") == text)
    }

    /// A hyphen draws kana out. It is one behind letters, with something behind it.
    @Test(arguments: [
        ("ne-", "ねー"), ("wa-", "わー"), ("me-", "めー"), ("ke-", "けー"), ("se-", "せー"), ("ga-", "がー"), ("be-", "べー"),
        ("i-", "いー"), ("re-", "れー"), ("a-", "あー"), ("e-", "えー"), ("n-", "んー"), ("e-mail", "e-mail"), ("wi-fi", "Wi-Fi"),
        ("foo-bar", "foo-bar"), ("ls-la", "ls-la"), ("-la", "-la"),
    ])
    func hyphens(keys: String, text: String) {
        #expect(committed(keys + "<enter>") == text)
        #expect(committed("sorede<enter>" + keys + "<enter>") == "それで" + text)
    }

    @Test(arguments: [
        "https://github.com/example/sururi", "http://localhost:3000/users", "localhost:3000/matome", "example.com/matome",
        "https://example.co.jp/kaigi?q=memo&n=2#sita", "192.168.0.1:8080/kanri", "tanaka@example.com", "info@sururi.jp",
        "h.satou+kaigi@mail.example.co.jp", "git@github.com:example/sururi.git", "~/Dev/sururi", "./sururi", "../kaigi",
        "tanaka@example.co.uk", "https://sururi.example", "https://example.com/work", "https://example.com/women/",
        "https://example.com/kaigi.min.js", "~/kaigi.foo", "~/kaigi.tar.gz", "~/.config/kaigi.toml", "tanaka.info@example.com",
    ])
    func addresses(keys: String) {
        #expect(committed(keys + "<enter>") == keys)
        #expect(committed(keys + "<space><enter>") == keys)
        #expect(committed("sorede<enter>" + keys + "<enter>") == "それで" + keys)
    }

    @Test(arguments: [
        ("me-ruhatanaka@example.comniokuttekudasai", "メールはtanaka@example.comに送ってください"),
        ("renrakusakihayamadahanako@example.iodesu", "連絡先はyamadahanako@example.ioです"),
        ("syousaihahttps://example.com/kaigiwomitekudasai", "詳細はhttps://example.com/kaigiを見てください"),
        ("localhost:3000niakusesudekinai", "localhost:3000にアクセスできない"),
        ("https://example.com/usersdeera-gaderu", "https://example.com/usersでエラーが出る"),
        ("https://example.com/nihon-no-rekisiwoyomu", "https://example.com/nihon-no-rekisiを読む"),
        ("~/Dev/sururiniaru", "~/Dev/sururiにある"),
        ("https://example.comwohiraku", "https://example.comを開く"),
        ("(tanaka@example.com)noken", "（tanaka@example.com）の件"),
        ("https://example.com/womitekudasai", "https://example.com/を見てください"),
        // A full stop is a part of an address, or the end of a sentence.
        ("https://example.com/kaigiwomite.yorosiku", "https://example.com/kaigiを見て。よろしく"),
        ("~/kaigi/memo.yorosiku", "~/kaigi/memo。よろしく"),
        ("https://example.com.yorosikuonegaisimasu", "https://example.com。よろしくお願いします"),
        ("tanaka@example.com.yorosikuonegaisimasu", "tanaka@example.com。よろしくお願いします"),
        ("kotiradesu.info@example.comnirennraku", "こちらです。info@example.comに連絡"),
        ("yorosikuonegaisimasu.tanaka@example.com", "よろしくお願いします。tanaka@example.com"),
        ("https://github.com/example/sururi.gitwohiraku", "https://github.com/example/sururi.gitを開く"),
    ])
    func addressesInASentence(keys: String, text: String) {
        #expect(shown(keys + "<space>") == text)
    }

    /// Where the cursor goes in an address, and what is typed into one.
    @Test(arguments: [
        ("https://example.com/kaigi<left><left>a<enter>", "https://example.com/kaiagi"),
        ("https://example.com/kaigi<bs><bs>i<enter>", "https://example.com/kaii"),
        ("tanaka@example.com<home>h.<enter>", "h.tanaka@example.com"),
        ("https://example.com/kaigi<space><esc>i<enter>", "https://example.com/kaigii"),
    ])
    func editingAnAddress(keys: String, text: String) {
        #expect(committed(keys) == text)
    }

    @Test(arguments: [
        ("kaigi.pdf", "会議.pdf"), ("siryou.xlsxwotenpusimasu", "資料.xlsxを添付します"), ("sekkei.md", "設計.md"), ("hana.jpg", "花.jpg"),
        ("main.swift", "main.swift"), ("main.go", "main.go"), ("README.md", "README.md"), ("Kaigi.pdf", "Kaigi.pdf"),
        ("demo.mp4", "demo.mp4"), ("2026-12-28.pdf", "2026-12-28.pdf"), ("kaigi.PDF", "会議.PDF"),
        ("owatta.pdfwomiru", "終わった。PDFを見る"), ("arimasu.shikasi", "あります。しかし"), ("desu.appuro-do", "です。アップロード"),
    ])
    func namesOfFiles(keys: String, text: String) {
        #expect(shown(keys + "<space>") == text)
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
