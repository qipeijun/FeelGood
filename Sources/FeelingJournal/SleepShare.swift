import Foundation

public enum SleepShare {
    public enum Kind: String, CaseIterable, Sendable {
        case night = "单晚" // 所选起床日
        case week = "周报" // 当周截至所选日
        case month = "月报" // 当月截至所选日
        case change = "改善记录" // 连续两周对照目标缺口
    }

    public struct Privacy: Equatable, Sendable {
        public var times = false
        public var measurements = false
        public var morning = false
        public init() {}
    }

    /// 只将获准字段交给图片渲染器，改善比较要求同星期、同目标且两侧都有记录。
    public static func lines(_ report: SleepTrend, kind: Kind, privacy: Privacy,
                             body: String? = nil, feeling: String? = nil) -> [String] {
        guard let day = report.days.last else { return [] }
        let end = day.id.formatted(date: .numeric, time: .omitted)
        var lines = [kind.rawValue + " · " + end]
        switch kind {
        case .night:
            guard let night = day.night else { return [] }
            lines.append("睡了 " + DurationFormat.text(night.duration))
            if !night.gaps.isEmpty { lines.append("记录有空缺，仅统计已记录时段") }
            if let gap = day.gap { lines.append(gap == 0 ? "达到时长目标" : "距目标还差 " + DurationFormat.text(gap)) }
            if privacy.times {
                lines.append(night.interval.start.formatted(date: .omitted, time: .shortened) + " – " +
                             night.interval.end.formatted(date: .omitted, time: .shortened))
            }
            if privacy.measurements, let body { lines.append(body) }
            if privacy.morning, let feeling { lines.append(feeling) }
        case .week, .month:
            let durations = report.days.compactMap(\.night).filter { $0.gaps.isEmpty }.map(\.duration)
            guard !durations.isEmpty else { return [] }
            lines.append("平均睡眠 " + DurationFormat.text(durations.reduce(0,+) / Double(durations.count)))
            lines.append("完整记录 \(durations.count) / \(report.days.count) 晚")
            if let gap = report.shortfall {
                lines.append("\(report.days.compactMap(\.gap).count) 晚累计缺口 " + DurationFormat.text(gap))
            }
        case .change:
            guard report.days.count == 14 else { return [] }
            let gains = zip(report.days.prefix(7), report.days.suffix(7)).compactMap { a, b -> Double? in
                guard a.work == b.work, a.goal.duration == b.goal.duration,
                      let old = a.gap, let new = b.gap else { return nil }
                return old - new
            }
            guard gains.count >= 4, gains.reduce(0,+) >= 60 * Double(gains.count) else { return [] }
            lines.append("每晚平均缺口减少 " + DurationFormat.text(gains.reduce(0,+) / Double(gains.count)))
            lines.append("近两周 · \(gains.count) 组同目标、同星期记录")
        }
        return lines
    }
}
