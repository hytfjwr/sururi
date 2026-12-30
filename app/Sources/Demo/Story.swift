/// A key of the script.
enum Key: Equatable {
    case character(Character)
    case space, tab, enter, down
    /// Not a key: the history is opened from the input menu.
    case menu

    /// What is pressed, for messages and for the line with the keys.
    var name: String {
        switch self {
        case .character(let c): String(c)
        case .space: "space"
        case .tab: "tab"
        case .enter: "enter"
        case .down: "down"
        case .menu: "menu"
        }
    }
}

/// A part of the script: keys, how long each one takes, and how long the last one stays.
struct Beat {
    var keys: [Key]
    var pace: Int
    var rest: Int

    static func type(_ text: String, pace: Int = 78, rest: Int) -> Beat {
        Beat(keys: text.map(Key.character), pace: pace, rest: rest)
    }

    static func press(_ key: Key, _ times: Int = 1, pace: Int = 260, rest: Int) -> Beat {
        Beat(keys: Array(repeating: key, count: times), pace: pace, rest: rest)
    }
}

struct Scene {
    var id: String
    var caption: [Language: String]
    /// What the sentence says, for those who do not read Japanese.
    var meaning: String
    var beats: [Beat]
    /// The line that has to come out. The demo fails if the input method writes another one.
    var result: String
}

enum Language: String, CaseIterable { case ja, en }

let story = [
    Scene(
        id: "mixed",
        caption: [.ja: "英単語が混ざっても、切り替えずに打つ", .en: "Japanese and English, no switching"],
        meaning: "“This engine is written in Blood.”",
        beats: [
            .type("konoenjinhaBlooddekaiteimasu.", rest: 900),
            .press(.space, rest: 900),
            .press(.enter, rest: 500),
        ],
        result: "このエンジンはBloodで書いています。"),
    Scene(
        id: "correction",
        caption: [.ja: "打ち間違えても、直した候補が出る", .en: "A typo still finds the right word"],
        meaning: "“Thank you.” (arigatou)",
        beats: [
            .type("arigaotu", pace: 110, rest: 1300),
            .press(.tab, 2, pace: 350, rest: 800),
            .press(.enter, rest: 500),
        ],
        result: "ありがとう"),
    Scene(
        id: "address",
        caption: [.ja: "アドレスは、文の途中でもそのまま残る", .en: "Addresses stay as they are"],
        meaning: "“For the material, see https://…”",
        beats: [
            .type("siryouhahttps://example.com/kaigiwomite.", pace: 66, rest: 900),
            .press(.space, rest: 800),
            .press(.enter, rest: 500),
        ],
        result: "資料はhttps://example.com/kaigiを見て。"),
    Scene(
        id: "history",
        caption: [.ja: "前に打った文を、探して貼り付ける", .en: "Find what you wrote before"],
        meaning: "kaigi = “meeting”",
        beats: [
            .press(.menu, rest: 600),
            .type("kaigi", pace: 130, rest: 900),
            .press(.down, 2, pace: 300, rest: 700),
            .press(.enter, rest: 2100),
        ],
        result: "明日の会議はオンラインでお願いします"),
]

/// What the made-up person has written before: the keys, what they became, and how long ago, in hours.
let past: [(keys: String, text: String, hours: Int)] = [
    ("kaigidetukausiryouwotukurimasita", "会議で使う資料を作りました", 24 * 40 + 6),
    ("atarasiikaigisituwosagasiteimasu", "新しい会議室を探しています", 24 * 27 + 1),
    ("kaiginogijirokuwokyouyuusimasu", "会議の議事録を共有します", 24 * 19 + 5),
    ("raisyuunokaiginisankadekimasuka", "来週の会議に参加できますか", 24 * 12 + 3),
    ("kaigisituwoyoyakusimasita", "会議室を予約しました", 24 * 5 + 2),
    ("tenkigayoinodesanposimasu", "天気が良いので散歩します", 24 * 4 + 6),
    ("kaiginojikanwohenkousitaidesu", "会議の時間を変更したいです", 24 * 3 + 4),
    ("asitanokaigihaonraindeonegaisimasu", "明日の会議はオンラインでお願いします", 24 * 2 + 1),
    ("kaiginosiryouwookurimasu", "会議の資料を送ります", 24 + 5),
]
