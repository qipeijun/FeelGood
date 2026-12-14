import Foundation
import Testing
import FeelingJournal

/// 仅复算研究文档中的冻结样例，不随应用发布，也不访问用户历史。
struct SleepCandidateReplayTests {
    private func score(_ minutes: Double, awake: Double = 0, interruptions: Int = 0,
                       onset: Int = 0, wake: Int = 0, history: Int = 28, complete: Bool = true) -> [Int] {
        guard complete, history >= 14 else { return [] }
        let duration = min(1, minutes / 420)
        let continuity = max(0, 1 - (awake + 5 * Double(max(0, interruptions - 1))) / 90)
        let regularity = max(0, 1 - Double(abs(onset) + abs(wake)) / 240)
        return [Int((45 * duration + 30 * continuity + 25 * regularity).rounded()),
                Int((50 * duration + 20 * continuity + 30 * regularity).rounded())]
    }

    @Test func qualityFrozenPairs() {
        for hour in [2, 23] {
            let offset = SleepSchedule.clockDifference(hour * 60, hour * 60)
            #expect(score(480, onset: offset, wake: offset) == [100, 100])
        }
        #expect(score(600, onset: -60, wake: 60) == [88, 85])
        #expect(score(420, awake: 35, interruptions: 3) == [85, 90])
        #expect(score(350, awake: 18, interruptions: 1, onset: 30, wake: -30) == [80, 80])
        #expect(score(420, complete: false).isEmpty)
        #expect(score(420, history: 13).isEmpty)
        #expect(score(420, history: 14) == [100, 100])
    }

    private func median(_ values: [Double]) -> Double {
        let ordered = values.sorted()
        return (ordered[(ordered.count - 1) / 2] + ordered[ordered.count / 2]) / 2
    }

    private func standardized(_ current: Double, earlier: [Double]) -> Double? {
        guard earlier.count == 28 else { return nil }
        let center = median(earlier)
        let scale = 1.4826 * median(earlier.map { abs($0 - center) })
        return scale > 0 ? (current - center) / scale : nil
    }

    /// 每组三个数组分别是仅保留同源实测、去重后，按累计睡眠三等分的各段样本。
    private func representative(_ thirds: [[Double]], minimum: Int) -> Double? {
        guard thirds.count == 3, thirds.allSatisfy({ !$0.isEmpty }),
              thirds.flatMap({ $0 }).count >= minimum else { return nil }
        return median(thirds.map(median))
    }

    private func recovery(_ h: Double, _ v: Double, previous: (Double, Double)? = nil) -> String? {
        if let (priorH, priorV) = previous {
            if max(h, priorH) <= -1 && min(v, priorV) >= 1 { return "恢复良好" }
            if min(h, priorH) >= 1 && max(v, priorV) <= -1 { return "恢复较弱" }
        }
        if h <= -0.5 && v >= 0.5 { return "恢复较好" }
        if h >= 0.5 && v <= -0.5 { return "恢复偏弱" }
        if abs(h) < 0.5 && abs(v) < 0.5 { return "接近平时" }
        return nil
    }

    @Test func recoverySamplingAndDispersion() {
        #expect(representative([[40, 42, 45], [], []], minimum: 3) == nil)
        #expect(representative([[40], [42], [45]], minimum: 3) == 42)
        #expect(representative([[60], [62], [65]], minimum: 12) == nil)
        let heart = Array(repeating: [58.0, 60, 60, 62], count: 3)
        #expect(representative(heart, minimum: 12) == 60)
        for count in [6, 7, 13, 14, 27, 28, 89, 90] {
            let values = (0..<count).map { $0.isMultiple(of: 2) ? 58.0 : 62.0 }
            let z = standardized(63, earlier: Array(values.suffix(28)))
            #expect((z != nil) == (count >= 28))
        }
        #expect(standardized(63, earlier: Array(repeating: 60, count: 28)) == nil)
    }

    @Test func recoveryFrozenBands() {
        #expect(recovery(-1, 1, previous: (-1, 1)) == "恢复良好")
        #expect(recovery(1, -1, previous: (1, -1)) == "恢复较弱")
        #expect(recovery(-1, 1) == "恢复较好")
        #expect(recovery(-0.5, 0.5) == "恢复较好")
        #expect(recovery(0.5, -0.5) == "恢复偏弱")
        #expect(recovery(0.49, -0.49) == "接近平时")
        #expect(recovery(1, 1) == nil)
        #expect(recovery(0, 1) == nil)
    }
}
