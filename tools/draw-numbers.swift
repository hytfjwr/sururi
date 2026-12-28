// Draws docs/numbers.json: `swift tools/draw-numbers.swift`, from the root of the repository.
//
// It writes docs/numbers/numbers-<language>-<look>.svg, a bar for each row that has a "chart", and the
// tables in README.md and README.en.md, between the lines <!-- numbers:<group> --> and
// <!-- /numbers:<group> -->. So the numbers stand in one place only.
//
// Of the results of a row, "median" is the middle one, 99% are within "p99", and "single" is the only
// one. The goal is an upper limit unless "atLeast" is set.
import Foundation

struct Numbers: Decodable {
    struct Text: Decodable { var ja: String, en: String }
    struct Value: Decodable { var result: Double, goal: Double?, atLeast: Bool? }
    struct Row: Decodable {
        var ja: String, en: String, unit: String
        var median: Value?, p99: Value?, single: Value?
        var chart: String?

        var charted: Value? { chart == "p99" ? p99 : chart == "median" ? median : chart == "single" ? single : nil }
    }
    struct Group: Decodable { var id: String, ja: String, en: String, rows: [Row] }
    var date: String, commit: String, machine: Text, groups: [Group]
}

enum Language: String, CaseIterable {
    case ja, en
    func pick(_ ja: String, _ en: String) -> String { self == .ja ? ja : en }
}

struct Look {
    var name: String, ink: String, faint: String, line: String, track: String, bar: String

    static let all = [
        Look(name: "light", ink: "#1b222a", faint: "#5a6673", line: "#5a6673", track: "#e9edf1", bar: "#0a66d6"),
        Look(name: "dark", ink: "#eef2f6", faint: "#9aa7b5", line: "#9aa7b5", track: "#1d232b", bar: "#3b8cff"),
    ]
}

/// As in the file, without zeros that say nothing.
func plain(_ value: Double) -> String {
    let text = String(format: "%.3f", value)
    return text.replacing(#/\.?0+$/#, with: "")
}

func amount(_ value: Double, _ unit: String) -> String {
    // The hundredth of a millisecond counts where there is one.
    let text = unit == "ms" && value < 1 && value * 100 == (value * 100).rounded() ? String(format: "%.2f", value) : plain(value)
    return unit == "%" ? text + "%" : text + " " + unit
}

// MARK: The drawing

func drawing(_ numbers: Numbers, _ language: Language, _ look: Look) -> String {
    let width = 840.0, plot = (x: 330.0, width: 400.0), step = 34.0, thick = 14.0
    var body = ""
    func text(_ string: String, _ x: Double, _ y: Double, _ size: Double, _ color: String, _ more: String = "") {
        let safe = string.replacing("&", with: "&amp;").replacing("<", with: "&lt;")
        body += "<text x=\"\(plain(x))\" y=\"\(plain(y))\" font-size=\"\(plain(size))\" fill=\"\(color)\"\(more)>\(safe)</text>\n"
    }
    let end = " text-anchor=\"end\"", bold = " font-weight=\"600\""

    text(language.pick("目標に対する割合（短いほどよい）", "Share of the goal (shorter is better)"), 0, 22, 18, look.ink, bold)
    let head = 58.0
    text(language.pick("目標", "Goal"), width, head, 14, look.faint, end)
    var y = head + 14
    let top = y
    for group in numbers.groups {
        let rows = group.rows.filter { $0.charted?.goal != nil }
        if rows.isEmpty { continue }
        text(language.pick(group.ja, group.en), 0, y + 20, 14, look.faint, bold)
        y += 30
        for row in rows {
            guard let value = row.charted, let goal = value.goal else { continue }
            let middle = y + step / 2
            let part = value.result / goal * plot.width
            text(language.pick(row.ja, row.en), 0, middle + 5, 15, look.ink)
            body += "<rect x=\"\(plain(plot.x))\" y=\"\(plain(middle - thick / 2))\" width=\"\(plain(plot.width))\" height=\"\(plain(thick))\" fill=\"\(look.track)\"/>\n"
            // Square where it begins, and round where it ends.
            let round = min(4, part / 2)
            body += "<path d=\"M\(plain(plot.x)) \(plain(middle - thick / 2))h\(plain(part - round))a\(plain(round)) \(plain(round)) 0 0 1 \(plain(round)) \(plain(round))v\(plain(thick - round * 2))a\(plain(round)) \(plain(round)) 0 0 1 -\(plain(round)) \(plain(round))h-\(plain(part - round))z\" fill=\"\(look.bar)\"/>\n"
            text(amount(value.result, row.unit), plot.x + part + 8, middle + 5, 15, look.ink, bold)
            text(amount(goal, row.unit), width, middle + 5, 15, look.faint, end)
            y += step
        }
        y += 8
    }
    let goalX = plot.x + plot.width
    body += "<line x1=\"\(plain(goalX))\" y1=\"\(plain(top))\" x2=\"\(plain(goalX))\" y2=\"\(plain(y - 8))\" stroke=\"\(look.line)\" stroke-width=\"1.5\" stroke-dasharray=\"6 4\"/>\n"
    text("100%", goalX, head, 14, look.faint, " text-anchor=\"middle\"")
    y += 14
    text(language.pick("起動のほかの時間は、測った回の 99% が収まった値。", "Times other than the start are those that 99% of the runs stayed within."), 0, y, 13, look.faint)
    text("\(numbers.machine.pick(language))\(language.pick("、", ", "))\(numbers.date)", 0, y + 20, 13, look.faint)
    let height = y + 30
    return """
        <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 \(plain(width)) \(plain(height))" width="\(plain(width))" height="\(plain(height))" \
        font-family="-apple-system, BlinkMacSystemFont, 'Hiragino Sans', 'Segoe UI', 'Noto Sans CJK JP', 'Noto Sans JP', sans-serif">
        <!-- Made by tools/draw-numbers.swift from docs/numbers.json. -->
        \(body)</svg>

        """
}

extension Numbers.Text {
    func pick(_ language: Language) -> String { language.pick(ja, en) }
}

// MARK: The tables

func table(_ group: Numbers.Group, _ language: Language) -> String {
    var lines = [language.pick("| 測ったもの | 目標 | 結果 |", "| What | Goal | Result |"), "| --- | --- | --- |"]
    for row in group.rows {
        var goals: [String] = [], results: [String] = []
        if let value = row.median {
            if let goal = value.goal { goals.append(language.pick("中央値 ", "median ") + amount(goal, row.unit)) }
            results.append(language.pick("中央値 ", "median ") + amount(value.result, row.unit))
        }
        if let value = row.p99 {
            func within(_ text: String) -> String { language.pick("99% が \(text) 以内", "99% within \(text)") }
            if let goal = value.goal { goals.append(within(amount(goal, row.unit))) }
            results.append(within(amount(value.result, row.unit)))
        }
        if let value = row.single {
            if let goal = value.goal {
                let text = amount(goal, row.unit)
                goals.append(goal == 0 ? text : value.atLeast == true
                    ? language.pick("\(text) 以上", "at least \(text)") : language.pick("\(text) 以下", "at most \(text)"))
            }
            results.append(amount(value.result, row.unit))
        }
        let mark = language.pick("、", ", ")
        let goal = goals.isEmpty ? language.pick("なし", "none") : goals.joined(separator: mark)
        lines.append("| \(language.pick(row.ja, row.en)) | \(goal) | \(results.joined(separator: mark)) |")
    }
    return lines.joined(separator: "\n")
}

struct Failure: Error { var what: String }

let numbers = try JSONDecoder().decode(Numbers.self, from: Data(contentsOf: URL(filePath: "docs/numbers.json")))
try FileManager.default.createDirectory(atPath: "docs/numbers", withIntermediateDirectories: true)
for language in Language.allCases {
    for look in Look.all {
        try drawing(numbers, language, look)
            .write(toFile: "docs/numbers/numbers-\(language.rawValue)-\(look.name).svg", atomically: true, encoding: .utf8)
    }
    let file = language.pick("README.md", "README.en.md")
    var page = try String(contentsOfFile: file, encoding: .utf8)
    for group in numbers.groups {
        guard let start = page.range(of: "<!-- numbers:\(group.id) -->\n"),
              let end = page.range(of: "<!-- /numbers:\(group.id) -->"), start.upperBound <= end.lowerBound
        else { throw Failure(what: "\(file) has no place for \(group.id)") }
        page.replaceSubrange(start.upperBound..<end.lowerBound, with: "\n" + table(group, language) + "\n\n")
    }
    try page.write(toFile: file, atomically: true, encoding: .utf8)
}
