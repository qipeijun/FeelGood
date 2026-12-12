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

public struct SleepDay: Codable, Equatable, Sendable {
    public let mainDuration: TimeInterval?
    public let observedNapDuration: TimeInterval?
    public let totalDuration: TimeInterval?
    public let samples: [SleepSample]
    public let naps: [Nap]
}

public struct SleepReview: Sendable {
    private let samples: [AttributedSample]
    private let sessions: [[DateInterval]]
    private let sleepingIntervals: [DateInterval]
    private let naps: [Nap]

    public init(samples: [SleepSample], naps: [Nap]) {
        var seen = Set<UUID>()
        let valid = samples.filter { $0.start < $0.end && seen.insert($0.id).inserted }
        let intervals = Self.union(valid.filter { $0.phase.countsAsSleep }
            .map { DateInterval(start: $0.start, end: $0.end) })
        sleepingIntervals = intervals
        sessions = Self.episodes(intervals)
        self.samples = Self.attribute(valid, to: sessions)
        let loggedIDs = Set(naps.map(\.id))
        let candidates = valid.filter { sample in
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
        let main = Self.mainSession(in: sessions, calendar: calendar)
        let localNaps = naps.filter { nap in
            guard nap.start < nap.end && calendar.isDate(nap.end, inSameDayAs: date) else { return false }
            return nap.status == .confirmed || (calendar.isDate(nap.start, inSameDayAs: nap.end) &&
                (12..<19).contains(calendar.component(.hour, from: nap.start)))
        }.sorted {
            $0.start == $1.start ? $0.id.uuidString < $1.id.uuidString : $0.start < $1.start
        }
        let confirmed = localNaps.filter { $0.status == .confirmed }
            .flatMap { uncoveredNap(start: $0.start, end: $0.end) }
        let total = Self.union(sessions.flatMap { $0 } + confirmed)
        let mainDuration = main.map(Self.duration)
        let totalDuration = Self.duration(total)
        // 主睡眠优先归类，重叠的补记时段不再重复分配给午睡。
        let napDuration = totalDuration - (mainDuration ?? 0)
        let observed = samples.filter { calendar.isDate($0.wakeTime, inSameDayAs: date) }.map(\.sample)
        return SleepDay(
            mainDuration: mainDuration, observedNapDuration: napDuration > 0 ? napDuration : nil,
            totalDuration: total.isEmpty ? nil : totalDuration,
            samples: observed, naps: localNaps
        )
    }

    // 将跨午夜或中午前开始的最长片段作为主睡眠，白天其余片段单列。
    private static func mainSession(in sessions: [[DateInterval]], calendar: Calendar) -> [DateInterval]? {
        sessions.filter {
            guard let start = $0.first?.start, let end = $0.last?.end else { return false }
            return !calendar.isDate(start, inSameDayAs: end) || calendar.component(.hour, from: start) < 12
        }.max { duration($0) < duration($1) }
    }

    /// 以同一次主睡眠为分母，跨来源同分期重叠区间只算一次。
    func mainStages(on date: Date, calendar: Calendar) -> (duration: TimeInterval, deep: Double?, rem: Double?)? {
        let night = sessions.filter { $0.last.map { calendar.isDate($0.end, inSameDayAs: date) } == true }
        guard let main = Self.mainSession(in: night, calendar: calendar), let end = main.last?.end else { return nil }
        let total = Self.duration(main)
        func ratio(_ phase: SleepPhase) -> Double? {
            let spans = samples.filter { $0.wakeTime == end && $0.sample.phase == phase }
                .map { DateInterval(start: $0.sample.start, end: $0.sample.end) }
            guard !spans.isEmpty else { return nil }
            return Self.duration(Self.union(spans)) / total
        }
        return (total, ratio(.deep), ratio(.rem))
    }

    private func uncoveredNap(start: Date, end: Date) -> [DateInterval] {
        // 起床日可能在次日时，已归档的睡眠仍优先于本人补记。
        var remainingStart = start
        var remaining: [DateInterval] = []
        for interval in sleepingIntervals {
            if interval.end <= remainingStart { continue }
            if interval.start >= end { break }
            if remainingStart < interval.start {
                remaining.append(DateInterval(start: remainingStart, end: interval.start))
            }
            remainingStart = min(interval.end, end)
        }
        if remainingStart < end {
            remaining.append(DateInterval(start: remainingStart, end: end))
        }
        return remaining
    }

    private struct AttributedSample: Sendable {
        let sample: SleepSample
        let wakeTime: Date
    }

    /// 每个原始片段只归入一段睡眠。宽泛的卧床或清醒记录按重叠最长的一段归属。
    private static func attribute(_ samples: [SleepSample], to sessions: [[DateInterval]]) -> [AttributedSample] {
        let bounds = sessions.compactMap { session -> DateInterval? in
            guard let start = session.first?.start, let end = session.last?.end else { return nil }
            return DateInterval(start: start, end: end)
        }
        let ordered = samples.sorted {
            $0.start == $1.start ? $0.id.uuidString < $1.id.uuidString : $0.start < $1.start
        }
        var firstPossible = 0
        return ordered.map { sample in
            while firstPossible < bounds.count && bounds[firstPossible].end <= sample.start {
                firstPossible += 1
            }
            var duration: TimeInterval = 0
            var wakeTime = sample.end
            for bound in bounds.dropFirst(firstPossible).prefix(while: { $0.start < sample.end }) {
                let overlap = min(bound.end, sample.end).timeIntervalSince(max(bound.start, sample.start))
                if overlap > duration {
                    duration = overlap
                    wakeTime = bound.end
                }
            }
            return AttributedSample(sample: sample, wakeTime: wakeTime)
        }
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
