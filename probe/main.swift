import Foundation
import CProbe
var small = [UInt8](repeating: 3, count: 32)
var out = [UInt8](repeating: 0, count: 8)
let n = 5_000_000
let c = ContinuousClock()
var acc: Int64 = 0
let t = c.measure { for _ in 0..<n { acc += Int64(probe_sum(small, 32, &out, 8)) } }
print("sum 32B per call", t / n, acc)
print("trap ->", probe_trap(small, 32, 99), "code", probe_last_trap_code())
print("after trap ->", probe_trap(small, 32, 1), "code", probe_last_trap_code())
let text = Array("今日は良い天気ですね。会議の資料を確認してください。".utf8)
let dict = Array("本日の会議の資料を確認してください。よろしくお願いします。今日は良い天気です。".utf8)
print("zstd", text.count, "->", probe_zstd(text, text.count, dict, dict.count))
let t2 = c.measure { for _ in 0..<10000 { _ = probe_zstd(text, text.count, dict, dict.count) } }
print("zstd roundtrip", t2 / 10000)
