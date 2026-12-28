import Foundation
import SururiCore
import Testing

@Suite struct TimingTests {
    /// Run with SURURI_TIMING=1 swift test -c release --filter TimingTests.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["SURURI_TIMING"] != nil))
    func timePerKey() {
        let keys = Typist.parse("kyouhaiitenkidesunode,sanponiikimasennka.<space><enter>")
        let t = Typist()
        var times: [Duration] = []
        let clock = ContinuousClock()
        for round in 0..<220 {
            for key in keys {
                let time = clock.measure { _ = t.session.handle(key) }
                if round >= 20 { times.append(time) }
            }
        }
        times.sort()
        let total = times.reduce(.zero, +)
        print("per key: mean \(total / times.count), median \(times[times.count / 2]),",
              "99% \(times[times.count * 99 / 100]), max \(times[times.count - 1])")
    }
}
