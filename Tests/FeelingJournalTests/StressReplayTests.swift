import Foundation
import Testing
@testable import FeelingJournal

enum StressFixture {
    static let calendar: Calendar = {
        var result = Calendar(identifier: .gregorian)
        result.timeZone = TimeZone(secondsFromGMT: 0)!
        return result
    }()
    static let start = Date(timeIntervalSince1970: 1_728_000_000).addingTimeInterval(10 * 3600)
    static func at(_ minutes: Int) -> Date { start.addingTimeInterval(Double(minutes * 60)) }
    static func sample(_ min: Int, _ hr: Double, _ metric: StressMetric = .pulse,
                       device: String = "S5", context: StressContext = .still,
                       delay: Int = 0) -> StressSample {
        StressSample(id: UUID(), source: device, metric: metric, value: hr,
                     measured: at(min), received: at(min + delay), context: context)
    }
    static var history: [StressSample] {
        (1...10).flatMap { i in
            [sample(-i * 1440, Double(60 + i)), sample(-i * 1440, Double(30 + i), .sdnn)]
        }
    }
    static func replay(_ samples: [StressSample], end: Int = 60) -> StressReplay {
        StressReplay(samples: history + samples, interval: DateInterval(start: start, end: at(end)),
                     asOf: at(end), calendar: calendar)
    }
}

private typealias F = StressFixture
struct StressReplayTests {
    @Test func independentSignalsAndTimeBoundaries() throws {
        let hr = F.sample(1, 85)
        let report = F.replay([hr, hr, F.sample(2, 18, .sdnn, device: "S10"),
                               F.sample(16, 88), F.sample(17, 18, .sdnn),
                               F.sample(31, 91, delay: 20)])
        #expect(report.slots == 4)
        #expect(report.records.count == 3)
        #expect(report.records[0].model == .pulseOnly)
        #expect(report.records[0].sampleIDs == [hr.id])
        #expect(report.records[1].model == .combined)
        #expect(report.records[1].pulseReference?.days == 10)
        #expect(report.records[1].pulseReference?.median == 65.5)
        #expect(report.records[1].candidate == .veryHigh)
        #expect(report.records[1].publishedTier == nil)
        #expect(report.records[2].late)
        #expect(report.onTimeCombined == 1)
        #expect(report.onTimePulseOnly == 1)
    }

    @Test func rejectsContaminatedWindowsAndNewSource() {
        let result = F.replay([F.sample(0, 89, context: .unknown), F.sample(15, 76),
                               F.sample(19, 110, context: .exercise), F.sample(30, 76, context: .recovery),
                               F.sample(45, 66, device: "S10")])
        #expect(result.records.map(\.unavailable) == [.unknown, .exercise, .recovery, .baseline])
        #expect(result.records.allSatisfy { $0.candidate == nil })
    }
}
