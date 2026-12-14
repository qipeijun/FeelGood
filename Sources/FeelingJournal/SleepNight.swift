import Foundation

public extension SleepDay {
    var night: SleepNight? { SleepNight(self) }
}

/// 同一次主睡眠的实际记录。所有时间窗均含起点、不含终点，时长使用秒。
public struct SleepNight: Equatable, Sendable {
    public let interval: DateInterval
    public let summary: SleepStageSummary
    public let duration: TimeInterval
    public let gaps: [DateInterval]
    public let bed: DateInterval?
    public let longestSleep: DateInterval

    init?(_ day: SleepDay) {
        guard let interval = day.mainInterval, let duration = day.mainDuration,
              let summary = SleepStageSummary.build(from: day) else { return nil }
        self.interval = interval
        self.duration = duration
        self.summary = summary
        let beds = Set(day.samples.filter {
            $0.phase == .inBed && $0.start <= interval.start && $0.end >= interval.end
        }.map { DateInterval(start: $0.start, end: $0.end) })
        bed = beds.count == 1 ? beds.first : nil

        var gaps: [DateInterval] = []
        var cursor = interval.start
        for sample in summary.samples {
            if cursor < sample.start { gaps.append(DateInterval(start: cursor, end: sample.start)) }
            cursor = sample.end
        }
        self.gaps = gaps
        guard let longest = Self.join(summary.samples.filter { $0.phase.countsAsSleep })
            .max(by: { $0.duration < $1.duration }) else { return nil }
        longestSleep = longest
    }

    /// 首次入睡到最后醒来的墙钟区间中点，不扣中途清醒。
    /// 跨夜时长均值只使用无空缺的夜晚。单晚查看仍使用实际记录的 duration。
    public var durationForAverage: TimeInterval? { gaps.isEmpty ? duration : nil }

    public var midpoint: Date { interval.start.addingTimeInterval(interval.duration / 2) }
    public var latency: TimeInterval? { bed.map { interval.start.timeIntervalSince($0.start) } }
    public var efficiency: Double? {
        guard let bed, gaps.isEmpty else { return nil }
        return duration / bed.duration
    }

    /// 只合并首尾相接的片段，缺测和明确清醒都会中断连续睡眠。
    private static func join(_ samples: [SleepSample]) -> [DateInterval] {
        var runs: [DateInterval] = []
        for sample in samples {
            if let last = runs.last, last.end == sample.start {
                runs[runs.count - 1] = DateInterval(start: last.start, end: sample.end)
            } else {
                runs.append(DateInterval(start: sample.start, end: sample.end))
            }
        }
        return runs
    }

    public func runs(for phase: SleepPhase) -> [DateInterval] {
        Self.join(summary.samples.filter { $0.phase == phase })
    }

    /// 比例只用于有记录的实睡阶段，清醒另列。未分期也在分母中。
    public func share(of phase: SleepPhase) -> Double? {
        let spans = runs(for: phase)
        guard phase.countsAsSleep, !spans.isEmpty else { return nil }
        return spans.reduce(0) { $0 + $1.duration } / duration
    }

    public struct Highlight: Equatable, Sendable {
        public enum Kind: Sendable {
            case onset // 首次入睡
            case firstDeep // 首段深睡
            case longestDeep // 最长深睡
            case longestAwake // 最长清醒
            case longestREM // 最长快速眼动
            case wake // 最终醒来
        }
        public let kind: Kind
        public let interval: DateInterval
        public let sampleIDs: [UUID]
    }

    public var highlights: [Highlight] {
        var result: [Highlight] = []
        func add(_ kind: Highlight.Kind, _ span: DateInterval?) {
            guard let span else { return }
            let ids = summary.samples.filter { $0.start < span.end && $0.end > span.start }.map(\.id)
            result.append(Highlight(kind: kind, interval: span, sampleIDs: ids))
        }
        let deep = runs(for: .deep)
        let longest = deep.max { $0.duration < $1.duration }
        add(.onset, summary.samples.first.map { DateInterval(start: $0.start, end: $0.end) })
        if deep.first != longest { add(.firstDeep, deep.first) }
        add(.longestDeep, longest)
        add(.longestAwake, runs(for: .awake).max { $0.duration < $1.duration })
        add(.longestREM, runs(for: .rem).max { $0.duration < $1.duration })
        add(.wake, summary.samples.last.map { DateInterval(start: $0.start, end: $0.end) })
        return result.sorted { $0.interval.start < $1.interval.start }
    }
}

public extension SleepNight {
    enum Alignment: Sendable {
        case onset // 从各自入睡时刻起算实际经过秒数
        case clock // 起床日当地午夜为零点，前一天为负数
    }

    func offset(of date: Date, alignment: Alignment, calendar: Calendar) -> TimeInterval {
        switch alignment {
        case .onset: return date.timeIntervalSince(interval.start)
        case .clock:
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: interval.end),
                                               to: calendar.startOfDay(for: date)).day ?? 0
            let h = calendar.component(.hour, from: date)
            let m = calendar.component(.minute, from: date)
            return Double(((days * 24 + h) * 60 + m) * 60 + calendar.component(.second, from: date))
        }
    }
}
