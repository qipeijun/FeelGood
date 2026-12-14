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

    /// 旧快照没有来源证据时为 nil，不能靠显示名称猜测设备。
    public let watchMeasurement: Bool?

    public init(id: UUID, start: Date, end: Date, phase: SleepPhase, source: String, watchMeasurement: Bool? = nil) {
        self.watchMeasurement = watchMeasurement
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
    public let mainInterval: DateInterval?
    public let samples: [SleepSample]
    public let naps: [Nap]
}

public struct SleepReview: Sendable {
    public let editedDays: Set<Date>
    public let resolutions: [SleepResolution]
    private let samples: [AttributedSample]
    private let sessions: [[DateInterval]]
    private let napExclusions: [DateInterval]
    private let correctedAwake: [DateInterval]
    private let naps: [Nap]

    public init(samples: [SleepSample], naps: [Nap], calendar: Calendar = .current, preferredSource: String? = nil, edits: SleepEdits = SleepEdits()) {
        var seen = Set<UUID>()
        let valid = samples.filter { $0.start < $0.end && seen.insert($0.id).inserted }
        resolutions = SleepResolution.resolve(valid, preferredSource: preferredSource ?? edits.preferredSource, edits: edits)
        let resolved = resolutions.compactMap(\.selected)
        let intervals = Self.union(resolved.filter { $0.phase.countsAsSleep }
            .map { DateInterval(start: $0.start, end: $0.end) })
        let awake = resolutions.compactMap { row in
            row.reason == .corrected && row.selected?.phase == .awake ? row.interval : nil
        }
        correctedAwake = awake
        // 已确认午睡不能填回本人明确标为清醒的时段。设备原始判定仍可被本人确认覆盖。
        napExclusions = awake.isEmpty ? intervals : Self.union(intervals + awake)
        sessions = Self.episodes(intervals, calendar: calendar, edits: edits)
        self.samples = Self.attribute(resolved + valid.filter { $0.phase == .inBed }, to: sessions)
        let bounds = sessions.compactMap { group -> DateInterval? in
            guard let start = group.first?.start, let end = group.last?.end else { return nil }
            return DateInterval(start: start, end: end)
        }
        editedDays = Set(edits.items.map { edit in
            let match = bounds.last { $0.start < edit.bounds.end && $0.end > edit.bounds.start }
            return calendar.startOfDay(for: match?.end ?? edit.interval.end)
        })
        let loggedIDs = Set(naps.map(\.id))
        let candidates = valid.filter { sample in
            sample.phase == .inBed && !loggedIDs.contains(sample.id) && !edits.dismissed.contains(sample.id) &&
                !intervals.contains { $0.start < sample.end && sample.start < $0.end }
        }.map {
            Nap(id: $0.id, start: $0.start, end: $0.end, source: $0.source + " · 卧床", status: .pending)
        }
        self.naps = naps + candidates
    }

    public static func day(_ date: Date, samples: [SleepSample], naps: [Nap], calendar: Calendar) -> SleepDay {
        SleepReview(samples: samples, naps: naps, calendar: calendar).day(date, calendar: calendar)
    }

    /// 无法确定主睡眠时，按连续冲突的结束日提供原始依据，不把冲突计作睡着。
    public func sourceRows(on date: Date, calendar: Calendar) -> [SleepResolution] {
        let main = day(date, calendar: calendar).mainInterval
        var result = [SleepResolution]()
        var conflictEnd: Date?
        var nextStart: Date?
        for row in resolutions.reversed() {
            if row.reason == .uncertain {
                if conflictEnd == nil || nextStart != row.interval.end { conflictEnd = row.interval.end }
            } else {
                conflictEnd = nil
            }
            let overlaps = main.map { row.interval.start < $0.end && row.interval.end > $0.start } ?? false
            if overlaps || conflictEnd.map({ calendar.isDate($0, inSameDayAs: date) }) == true {
                result.append(row)
            }
            nextStart = row.interval.start
        }
        return result.reversed()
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
            mainInterval: main.flatMap { parts in
                guard let start = parts.first?.start, let end = parts.last?.end else { return nil }
                return DateInterval(start: start, end: end)
            },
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

    /// 保留原始午睡及其标识供改时、删除和撤销，只显示扣除本人清醒修正后的实睡。
    public func confirmedDuration(of nap: Nap) -> TimeInterval {
        guard nap.status == .confirmed, nap.start < nap.end else { return 0 }
        let span = DateInterval(start: nap.start, end: nap.end)
        return span.duration - correctedAwake.reduce(0) { $0 + ($1.intersection(with: span)?.duration ?? 0) }
    }

    private func uncoveredNap(start: Date, end: Date) -> [DateInterval] {
        // 起床日可能在次日时，已归档的睡眠仍优先于本人补记。
        var remainingStart = start
        var remaining: [DateInterval] = []
        for interval in napExclusions {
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

    fileprivate static func union(_ intervals: [DateInterval]) -> [DateInterval] {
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

    /// 以最近完整夜晚的起床时刻中位数辅助辨认凌晨续睡，历史不足时只认清晨。
    private static func episodes(_ intervals: [DateInterval], calendar: Calendar, edits: SleepEdits) -> [[DateInterval]] {
        var result: [[DateInterval]] = []
        var wakeHours: [Int] = []
        for interval in intervals {
            guard let last = result.last?.last else {
                result.append([interval])
                continue
            }
            let gap = interval.start.timeIntervalSince(last.end)
            let hour = calendar.component(.hour, from: interval.start)
            let wake = wakeHours.count >= 3 ? wakeHours.sorted()[wakeHours.count / 2] : 7
            let morningLimit = min(12, wake + 1)
            let sameDay = calendar.isDate(last.end, inSameDayAs: interval.start)
            let evening = calendar.component(.hour, from: last.end) >= 18
            let overnight = hour < morningLimit && (sameDay || evening)
            let samePeriod = sameDay && (calendar.component(.hour, from: last.end) < 12) == (hour < 12)
            let override = edits.items.last { edit in
                (edit.action == .merge || edit.action == .split)
                    && edit.interval.start <= last.end && edit.interval.end >= interval.start
            }
            let automatic = (overnight && gap <= 3 * 3600) || (samePeriod && gap <= 3600)
            if override.map({ $0.action == .merge }) ?? automatic {
                result[result.count - 1].append(interval)
            } else {
                let endHour = calendar.component(.hour, from: last.end)
                if endHour < 12, let session = result.last, duration(session) >= 3 * 3600 {
                    wakeHours.append(endHour)
                    if wakeHours.count > 28 { wakeHours.removeFirst() }
                }
                result.append([interval])
            }
        }
        return result
    }
}

public extension SleepReview {
    struct Change: Sendable {
        public let previous: SleepDay?
        public let current: SleepDay?

        public init(previous: SleepDay?, current: SleepDay?) {
            self.previous = previous
            self.current = current
        }

        public var summary: String {
            var parts: [String] = []
            if previous?.mainDuration != current?.mainDuration {
                parts.append("主睡眠从" + DurationFormat.text(previous?.mainDuration) + "更新为" + DurationFormat.text(current?.mainDuration))
            }
            if previous?.observedNapDuration != current?.observedNapDuration {
                parts.append("午睡从" + DurationFormat.text(previous?.observedNapDuration) + "更新为" + DurationFormat.text(current?.observedNapDuration))
            }
            return parts.isEmpty ? "睡眠时段或来源已更新" : parts.joined(separator: "，")
        }
    }

    /// 先比较归档后的原始片段，只为变化日期重算摘要，跨日起床日更正时两侧都更新。
    func changes(from old: SleepReview, calendar: Calendar) -> [Date: Change] {
        func buckets(_ review: SleepReview) -> [Date: [SleepSample]] {
            Dictionary(grouping: review.samples, by: { calendar.startOfDay(for: $0.wakeTime) })
                .mapValues { $0.map(\.sample) }
        }
        let before = buckets(old)
        let after = buckets(self)
        let napDates = old.naps == naps ? [] : (old.naps + naps).map { calendar.startOfDay(for: $0.end) }
        var dates = Set(napDates)
        for date in Set(before.keys).union(after.keys) where before[date] != after[date] {
            dates.insert(date)
        }
        // 拆分已有空缺或合并两段时，原始样本和起床日期都可能不变。
        if sessions != old.sessions {
            let previous = Set(old.sessions)
            for group in previous.symmetricDifference(sessions) {
                if let end = group.last?.end { dates.insert(calendar.startOfDay(for: end)) }
            }
        }
        var result: [Date: Change] = [:]
        for date in dates {
            let previous = old.day(date, calendar: calendar)
            let current = day(date, calendar: calendar)
            if previous != current {
                result[date] = Change(previous: previous, current: current)
            }
        }
        return result
    }
}

extension SleepDay {
    public var automaticNaps: [DateInterval] {
        SleepReview.union(samples.compactMap { sample in
            guard sample.phase.countsAsSleep else { return nil }
            let range = DateInterval(start: sample.start, end: sample.end)
            return mainInterval?.intersection(with: range).map { $0.duration > 0 } == true ? nil : range
        })
    }
}
