import Foundation

public enum SleepPhase: String, Codable, Sendable {
    case inBed  // 来源记录为卧床，睡着情况未知
    case awake  // 睡眠阶段记录中的清醒时段
    case asleep // 已记录睡着，分期未知
    case core  // 核心睡眠
    case deep  // 深度睡眠
    case rem  // 快速眼动睡眠

    public var title: String {
        switch self {
        case .inBed: "卧床"
        case .awake: "清醒"
        case .asleep: "睡着"
        case .core: "核心睡眠"
        case .deep: "深度睡眠"
        case .rem: "快速眼动睡眠"
        }
    }

    var countsAsSleep: Bool { self != .inBed && self != .awake }
}

public struct SleepSample: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let start: Date
    public let end: Date
    public let phase: SleepPhase
    public let source: String

    public init(id: UUID, start: Date, end: Date, phase: SleepPhase, source: String) {
        self.id = id
        self.start = start
        self.end = end
        self.phase = phase
        self.source = source
    }
}

public enum NapStatus: String, Codable, Sendable {
    case pending   // 候选片段，等待本人确认
    case confirmed // 已确认，可计入全天睡眠
}

public struct Nap: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let start: Date
    public let end: Date
    public let source: String
    public var status: NapStatus

    public init(id: UUID = UUID(), start: Date, end: Date, source: String, status: NapStatus) {
        self.id = id
        self.start = start
        self.end = end
        self.source = source
        self.status = status
    }
}

public struct SleepDay: Equatable, Sendable {
    public let mainDuration: TimeInterval?
    public let observedNapDuration: TimeInterval?
    public let totalDuration: TimeInterval?
    public let samples: [SleepSample]
    public let naps: [Nap]
}

public struct SleepReview: Sendable {
    private let samples: [SleepSample]
    private let sessions: [[DateInterval]]
    private let naps: [Nap]

    public init(samples: [SleepSample], naps: [Nap]) {
        var seen = Set<UUID>()
        self.samples = samples.filter { $0.start < $0.end && seen.insert($0.id).inserted }
        let intervals = Self.union(self.samples.filter { $0.phase.countsAsSleep }
            .map { DateInterval(start: $0.start, end: $0.end) })
        sessions = Self.episodes(intervals)
        let loggedIDs = Set(naps.map(\.id))
        let candidates = self.samples.filter { sample in
            sample.phase == .inBed && !loggedIDs.contains(sample.id) &&
                !intervals.contains { $0.start < sample.end && sample.start < $0.end }
        }.map {
            Nap(id: $0.id, start: $0.start, end: $0.end, source: $0.source + " · 卧床", status: .pending)
        }
        self.naps = naps + candidates
    }

    public static func day(_ date: Date, samples: [SleepSample], naps: [Nap], calendar: Calendar) -> SleepDay {
        SleepReview(samples: samples, naps: naps).day(date, calendar: calendar)
    }

    /// 以起床日期归档，合并各来源重叠的睡着时段。
    public func day(_ date: Date, calendar: Calendar) -> SleepDay {
        let sessions = sessions.filter {
            guard let end = $0.last?.end else { return false }
            return calendar.isDate(end, inSameDayAs: date)
        }
        // 将跨午夜或中午前开始的最长片段作为主睡眠，白天其余片段单列。
        let main = sessions.filter {
            guard let start = $0.first?.start, let end = $0.last?.end else { return false }
            return !calendar.isDate(start, inSameDayAs: end) || calendar.component(.hour, from: start) < 12
        }.max { Self.duration($0) < Self.duration($1) }
        let localNaps = naps.filter { nap in
            guard nap.start < nap.end && calendar.isDate(nap.end, inSameDayAs: date) else { return false }
            return nap.status == .confirmed || (calendar.isDate(nap.start, inSameDayAs: nap.end) &&
                (12..<19).contains(calendar.component(.hour, from: nap.start)))
        }.sorted { $0.start < $1.start }
        let confirmed = localNaps.filter { $0.status == .confirmed }
            .map { DateInterval(start: $0.start, end: $0.end) }
        let total = Self.union(sessions.flatMap { $0 } + confirmed)
        let nonMain = sessions.filter { $0 != main }.flatMap { $0 }
        let napDuration = Self.duration(Self.union(nonMain + confirmed))
        let observed = samples.filter { sample in
            calendar.isDate(sample.end, inSameDayAs: date) || sessions.contains { session in
                guard let start = session.first?.start, let end = session.last?.end else { return false }
                return sample.start < end && start < sample.end
            }
        }.sorted { $0.start < $1.start }
        return SleepDay(
            mainDuration: main.map(Self.duration), observedNapDuration: napDuration > 0 ? napDuration : nil,
            totalDuration: total.isEmpty ? nil : Self.duration(total),
            samples: observed, naps: localNaps
        )
    }

    private static func duration(_ intervals: [DateInterval]) -> TimeInterval {
        intervals.reduce(0) { $0 + $1.duration }
    }

    private static func union(_ intervals: [DateInterval]) -> [DateInterval] {
        var result: [DateInterval] = []
        for interval in intervals.sorted(by: { $0.start < $1.start }) {
            if let last = result.last, interval.start <= last.end {
                result[result.count - 1] = DateInterval(start: last.start, end: max(last.end, interval.end))
            } else {
                result.append(interval)
            }
        }
        return result
    }

    private static func episodes(_ intervals: [DateInterval]) -> [[DateInterval]] {
        var result: [[DateInterval]] = []
        for interval in intervals {
            if let last = result.last?.last, interval.start.timeIntervalSince(last.end) <= 60 * 60 {
                result[result.count - 1].append(interval)
            } else {
                result.append([interval])
            }
        }
        return result
    }
}
