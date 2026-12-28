// Writes docs/numbers.json into the README: `swift tools/draw-numbers.swift`, from the root of the
// repository. So the numbers stand in one place only. Three things are made from it:
//
// - docs/images/numbers-<language>-<look>.svg, from the rows with the ids key, app and memory
// - in README.md and README.en.md what stands between <!-- numbers --> and <!-- /numbers -->: that
//   picture, and a table of the rows that have a name for it under "readme"
// - there, too, the amounts between <!-- number:<id> --> and <!-- /number -->
//
// Of the results of a row, "median" is the middle one, 99% are within "p99", and "single" is the only one.
import Foundation

struct Numbers: Decodable {
    struct Text: Decodable { var ja: String, en: String }
    struct Value: Decodable { var result: Double }
    struct Row: Decodable {
        var id: String?, readme: Text?
        var ja: String, en: String, unit: String
        var median: Value?, p99: Value?, single: Value?
    }
    struct Group: Decodable { var id: String, ja: String, en: String, rows: [Row] }
    var date: String, commit: String, machine: Text, groups: [Group]
}

struct Failure: Error { var what: String }

enum Language: String, CaseIterable {
    case ja, en
    func pick(_ ja: String, _ en: String) -> String { self == .ja ? ja : en }
    func pick(_ text: Numbers.Text) -> String { pick(text.ja, text.en) }
}

/// The colours of the mark.
struct Look {
    var name: String, ink: String, faint: String, time: String, key: String

    static let all = [
        Look(name: "light", ink: "#14261f", faint: "#4a6158", time: "#d5e6de", key: "#17795a"),
        Look(name: "dark", ink: "#e9f2ee", faint: "#9db5ab", time: "#1c3b30", key: "#6fd9b0"),
    ]
}

/// As in the file, without zeros that say nothing.
func plain(_ value: Double) -> String {
    let text = String(format: "%.3f", value)
    return text.contains(".") ? text.replacing(#/\.?0+$/#, with: "") : text
}

/// The hundredth of a millisecond counts where there is one.
func digits(_ value: Double, _ unit: String) -> String {
    unit == "ms" && value < 1 && value >= 0.01 ? String(format: "%.2f", value) : plain(value)
}

func amount(_ value: Double, _ unit: String) -> String { digits(value, unit) + (unit == "%" ? "%" : " " + unit) }

extension Numbers {
    /// The row with this id, and the result that is shown when there is room for one only.
    func main(_ id: String) throws -> (value: Double, unit: String) {
        guard let row = groups.flatMap(\.rows).first(where: { $0.id == id }), let value = row.median ?? row.single
        else { throw Failure(what: "there is no \(id)") }
        return (value.result, row.unit)
    }
}

// MARK: The picture

/// How long a screen shows a picture that is drawn 60 times a second, in milliseconds.
let refresh = 1000.0 / 60

/// Three large figures, and below them the time of one key in that of one picture on the screen, to scale.
func drawing(_ numbers: Numbers, _ language: Language, _ look: Look) throws -> String {
    let width = 640.0
    let key = try numbers.main("key"), app = try numbers.main("app"), memory = try numbers.main("memory")
    var body = ""
    func text(_ string: String, _ x: Double, _ y: Double, _ size: Double, _ color: String, _ more: String = "") {
        body += "<text x=\"\(plain(x))\" y=\"\(plain(y))\" font-size=\"\(plain(size))\" fill=\"\(color)\"\(more)>\(string)</text>\n"
    }
    let figures = [
        (key, language.pick("1 打鍵の処理", "to handle one key"), language.pick("中央値、履歴 100 万件", "median, 1,000,000 records")),
        (app, language.pick("アプリの大きさ", "size of the app"), ""),
        (memory, language.pick("メモリ", "of memory"), language.pick("履歴 10 万件", "with 100,000 records")),
    ]
    for (figure, x) in zip(figures, [0.0, 246, 430]) {
        let ((value, unit), name, note) = figure
        text("\(digits(value, unit))<tspan dx=\"6\" font-size=\"24\">\(unit)</tspan>", x, 50, 60, look.ink, " font-weight=\"600\" letter-spacing=\"-1\"")
        text(name, x, 80, 17, look.ink)
        if !note.isEmpty { text(note, x, 102, 14, look.faint) }
    }

    let top = 140.0, height = 26.0
    let part = max(1, key.value / refresh * width)
    body += "<rect y=\"\(plain(top))\" width=\"\(plain(width))\" height=\"\(plain(height))\" fill=\"\(look.time)\"/>\n"
    body += "<rect y=\"\(plain(top - 8))\" width=\"\(plain(part))\" height=\"\(plain(height + 16))\" fill=\"\(look.key)\"/>\n"
    let base = top + height + 26
    text(language.pick("1 打鍵の処理", "one key"), 0, base, 15, look.ink, " font-weight=\"600\"")
    text(language.pick("60 Hz の画面が 1 回書き換わる時間、\(String(format: "%.1f", refresh)) ms",
                       "one refresh of a 60 Hz screen, \(String(format: "%.1f", refresh)) ms"),
         width, base, 15, look.faint, " text-anchor=\"end\"")
    // GitHub leaves no space between the picture and the table, so it is in the picture.
    let bottom = base + 28
    return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(plain(width)) \(plain(bottom))" width="\(plain(width))" height="\(plain(bottom))" \
        font-family="-apple-system, BlinkMacSystemFont, 'Hiragino Sans', 'Segoe UI', 'Noto Sans CJK JP', 'Noto Sans JP', sans-serif">
        <!-- Made by tools/draw-numbers.swift from docs/numbers.json. -->
        \(body)</svg>

        """
}

/// The picture as it stands in the README. What it shows is told in words, too.
func picture(_ numbers: Numbers, _ language: Language) throws -> String {
    func amount(_ id: String) throws -> String {
        let (value, unit) = try numbers.main(id)
        return digits(value, unit) + " " + unit
    }
    let (key, app, memory) = (try amount("key"), try amount("app"), try amount("memory"))
    let words = language.pick(
        "1 打鍵の処理は、履歴が 100 万件あるときの中央値で \(key)。60 Hz の画面が 1 回書き換わる時間の、ごく一部にあたる。アプリの大きさは \(app)。メモリは、履歴が 10 万件のとき \(memory)。",
        "One key takes \(key) (median, with 1,000,000 records in the history), a sliver of one refresh of a 60 Hz screen. The app is \(app) in size and uses \(memory) of memory with 100,000 records.")
    return """
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="docs/images/numbers-\(language.rawValue)-dark.svg">
          <img src="docs/images/numbers-\(language.rawValue)-light.svg" width="100%" alt="\(words)">
        </picture>
        """
}

// MARK: The table

func table(_ numbers: Numbers, _ language: Language) -> String {
    var lines = [language.pick("| 測ったもの | 結果 |", "| What | Result |"), "| --- | --- |"]
    for row in numbers.groups.flatMap(\.rows) {
        guard let name = row.readme else { continue }
        var results: [String] = []
        if let value = row.median { results.append(language.pick("中央値 ", "median ") + amount(value.result, row.unit)) }
        if let value = row.p99 {
            let text = amount(value.result, row.unit)
            results.append(language.pick("99% が \(text) 以内", "99% within \(text)"))
        }
        if let value = row.single { results.append(amount(value.result, row.unit)) }
        lines.append("| \(language.pick(name)) | \(results.joined(separator: language.pick("、", ", "))) |")
    }
    return lines.joined(separator: "\n")
}

// MARK: The files

/// Puts new text between two marks.
func fill(_ page: inout String, _ start: String, _ end: String, with text: String, in file: String) throws {
    guard let first = page.range(of: start), let last = page.range(of: end, range: first.upperBound..<page.endIndex)
    else { throw Failure(what: "\(file) has no place for \(start)") }
    page.replaceSubrange(first.upperBound..<last.lowerBound, with: text)
}

let numbers = try JSONDecoder().decode(Numbers.self, from: Data(contentsOf: URL(filePath: "docs/numbers.json")))
for language in Language.allCases {
    for look in Look.all {
        try drawing(numbers, language, look)
            .write(toFile: "docs/images/numbers-\(language.rawValue)-\(look.name).svg", atomically: true, encoding: .utf8)
    }
    let file = language.pick("README.md", "README.en.md")
    var page = try String(contentsOfFile: file, encoding: .utf8)
    try fill(&page, "<!-- numbers -->", "<!-- /numbers -->",
             with: "\n\n\(picture(numbers, language))\n\n\(table(numbers, language))\n\n", in: file)
    for id in ["key", "app"] {
        let (value, unit) = try numbers.main(id)
        let name = unit == "ms" ? language.pick("ミリ秒", "ms") : unit
        try fill(&page, "<!-- number:\(id) -->", "<!-- /number -->", with: plain(value) + " " + name, in: file)
    }
    try page.write(toFile: file, atomically: true, encoding: .utf8)
}
