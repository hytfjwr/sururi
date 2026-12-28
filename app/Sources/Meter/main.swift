// Measures the parts of Sururi on made-up histories. Build it in release:
//
//   swift build -c release --product Meter
//   Meter make <folder> <records>        writes a history
//   Meter store <folder>                 loads it, then adds, searches and deletes
//   Meter keys <examples> [<folder>]     types the readings of mozc's evaluation.tsv
//   Meter first <reading> [<folder>]     the time from the start of the process to a conversion
//   Meter app <examples> [<folder>]      the whole input method: the start, a key, memory, idling
//   Meter try                            shows what comes of the keys on each line of the input
//
// `--wait` keeps the process for a look from outside, for example with vmmap.
import AppKit
import SururiCore
import SururiStore

// Every line shows at once, also in a pipe.
setvbuf(stdout, nil, _IOLBF, 0)

let waits = CommandLine.arguments.contains("--wait")
let arguments = CommandLine.arguments.dropFirst().filter { $0 != "--wait" }

@MainActor func folder(_ i: Int) -> URL? {
    arguments.indices.contains(i) ? URL(filePath: arguments[i], directoryHint: .isDirectory) : nil
}

func usage() -> Never {
    print("""
        usage: Meter make <folder> <records> | store <folder> | keys <examples> [<folder>] | \
        first <reading> [<folder>] | app <examples> [<folder>] | try
        """)
    exit(2)
}

@MainActor func measure() async throws {
    switch arguments.first {
    case "make":
        guard let folder = folder(1), arguments.count == 3, let records = UInt32(arguments[2]) else { usage() }
        try await makeHistory(folder, Int(records))
    case "store":
        guard let folder = folder(1) else { usage() }
        try await measureStore(folder)
    case "keys":
        guard arguments.count >= 2 else { usage() }
        try await measureKeys(URL(filePath: arguments[1]), folder(2))
    case "first":
        guard arguments.count >= 2 else { usage() }
        try await measureFirst(arguments[1], folder(2))
    case "app":
        guard arguments.count >= 2 else { usage() }
        try await measureApp(URL(filePath: arguments[1]), folder(2))
    case "try":
        try tryTyping()
    default:
        usage()
    }
}

Task {
    do {
        try await measure()
        exit(0)
    } catch {
        print("failed: \(error)")
        exit(1)
    }
}
if arguments.first == "app" { NSApplication.shared.run() } else { RunLoop.main.run() }
