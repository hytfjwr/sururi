// Writes docs/numbers.json into the README: `swift tools/draw-numbers.swift`, from the root of the
// repository. The tables of README.md and README.en.md stand between the lines <!-- numbers:<group> -->
// and <!-- /numbers:<group> -->. So the numbers stand in one place only.
//
// Of the results of a row, "median" is the middle one, 99% are within "p99", and "single" is the only one.
import Foundation

struct Numbers: Decodable {
    struct Text: Decodable { var ja: String, en: String }
    struct Value: Decodable { var result: Double }
    struct Row: Decodable {
        var ja: String, en: String, unit: String
        var median: Value?, p99: Value?, single: Value?
    }
    struct Group: Decodable { var id: String, ja: String, en: String, rows: [Row] }
    var date: String, commit: String, machine: Text, groups: [Group]
}

enum Language: String, CaseIterable {
    case ja, en
    func pick(_ ja: String, _ en: String) -> String { self == .ja ? ja : en }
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

extension Numbers.Text {
    func pick(_ language: Language) -> String { language.pick(ja, en) }
}

// MARK: The tables

func table(_ group: Numbers.Group, _ language: Language) -> String {
    var lines = ["| \(language.pick(group.ja, group.en)) | |", "| --- | --- |"]
    for row in group.rows {
        var results: [String] = []
        if let value = row.median { results.append(language.pick("中央値 ", "median ") + amount(value.result, row.unit)) }
        if let value = row.p99 {
            let text = amount(value.result, row.unit)
            results.append(language.pick("99% が \(text) 以内", "99% within \(text)"))
        }
        if let value = row.single { results.append(amount(value.result, row.unit)) }
        lines.append("| \(language.pick(row.ja, row.en)) | \(results.joined(separator: language.pick("、", ", "))) |")
    }
    return lines.joined(separator: "\n")
}

struct Failure: Error { var what: String }

let numbers = try JSONDecoder().decode(Numbers.self, from: Data(contentsOf: URL(filePath: "docs/numbers.json")))
for language in Language.allCases {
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
