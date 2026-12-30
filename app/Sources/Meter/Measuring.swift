import Darwin
import Foundation
import SururiEngine

/// The dictionary that tools/build-dictionary.sh makes.
func openDictionary() throws -> DictionaryFile {
    let url = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../build/sururi.dic")
    return try DictionaryFile(url.standardizedFileURL)
}

/// What Activity Monitor shows as the memory of the process, in megabytes.
func footprint() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1e6 : 0
}

/// How long the process has been there.
func age() -> Double {
    var info = proc_bsdinfo()
    let size = Int32(MemoryLayout<proc_bsdinfo>.size)
    guard proc_pidinfo(getpid(), PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
    let started = Double(info.pbi_start_tvsec) + Double(info.pbi_start_tvusec) / 1e6
    return (Date().timeIntervalSince1970 - started) * 1000
}

extension Duration {
    var milliseconds: Double { Double(components.seconds) * 1000 + Double(components.attoseconds) / 1e15 }
}

func say(_ format: String, _ values: CVarArg...) { print(String(format: format, arguments: values)) }

/// There is nothing that could be measured.
struct Unmeasured: Error, CustomStringConvertible { var description: String }

/// The middle, the 99th of 100 and the worst of some times in milliseconds.
func spread(_ times: [Double]) -> String {
    guard !times.isEmpty else { return "nothing was measured" }
    let sorted = times.sorted()
    return String(
        format: "median %.3f ms, 99%% %.3f ms, worst %.3f ms (%d)", sorted[sorted.count / 2],
        sorted[(sorted.count * 99) / 100], sorted[sorted.count - 1], sorted.count)
}

func waitIfAsked() async throws {
    guard waits else { return }
    print("process \(getpid()) waits")
    try await Task.sleep(for: .seconds(3600))
}
