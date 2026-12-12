import Foundation

/// 首页近期状态，所有指标使用同一份快照和截止时刻。
public struct RecentSummary: Equatable, Sendable {
    public struct LastNight: Equatable, Sendable {
        public let duration: TimeInterval
        public let deepPercent: Int?
        public let remPercent: Int?
    }

    public let lastNight: LastNight?
    public struct Evidence: Equatable, Sendable {
        public let comparison: PeriodComparison
        public let title: String
        public let text: String
        fileprivate let statement: String?

        fileprivate init(_ comparison: PeriodComparison, title: String, value: Double?, unit: String,
                         more: String, less: String) {
            self.comparison = comparison
            self.title = title
            guard let value, value.isFinite else {
                text = "暂无对比"
                statement = nil
                return
            }
            let rounded = value.rounded()
            if rounded == 0 {
                text = "基本持平"
                statement = title + text
            } else {
                let magnitude = String(format: "%.0f", abs(rounded))
                text = (rounded > 0 ? "↑ " : "↓ ") + magnitude + unit
                statement = rounded > 0 ? more : less
            }
        }
    }

    public let headline: String
    public let evidence: [Evidence]
    public let latestWeight: HealthReading?
    public let checkIns: [FeelingKind: FeelingEntry]

    public init(index: PeriodComparisonIndex, health: HealthReview, entries: [FeelingEntry]) {
        let now = index.now
        let sleepReview = SleepReview(samples: health.sleep.filter { $0.end <= now }, naps: [])
        lastNight = sleepReview.mainStages(on: now, calendar: index.calendar).map { night in
            LastNight(duration: night.duration,
                      deepPercent: night.deep.map { Int(($0 * 100).rounded()) },
                      remPercent: night.rem.map { Int(($0 * 100).rounded()) })
        }
        checkIns = Self.checkIns(entries, now: now, calendar: index.calendar)
        latestWeight = health.readings.lazy.filter { $0.metric == .weight && $0.date <= now }
            .max { $0.date < $1.date }
        let sleep = index.comparison(.sleep, period: .month, containing: now)
        let hrv = index.comparison(.hrv, period: .month, containing: now)
        let steps = index.comparison(.steps, period: .month, containing: now)
        evidence = [
            Evidence(sleep, title: "睡眠", value: sleep.previous.difference.map { $0 / 60 },
                     unit: "分", more: "睡得更久", less: "睡得更短"),
            Evidence(hrv, title: "恢复力", value: hrv.previous.difference,
                     unit: " ms", more: "HRV 升高", less: "HRV 降低"),
            Evidence(steps, title: "步数", value: steps.previous.percent,
                     unit: "%", more: "日均步数更多", less: "日均步数更少")
        ]
        let statements = evidence.compactMap(\.statement)
        headline = statements.isEmpty ? "记录还不够，暂时无法比较" : "本月" + statements.joined(separator: "，")
    }

    /// 本地日历下各维度的最后一次本人记录；缺项保留为空。
    public static func checkIns(
        _ entries: [FeelingEntry], now: Date, calendar: Calendar
    ) -> [FeelingKind: FeelingEntry] {
        let start = calendar.startOfDay(for: now)
        var latest: [FeelingKind: FeelingEntry] = [:]
        for entry in entries where (start...now).contains(entry.occurredAt) && entry.recordedAt <= now {
            let kind = entry.feeling.descriptor.kind
            if let old = latest[kind],
               (old.occurredAt, old.recordedAt) >= (entry.occurredAt, entry.recordedAt) { continue }
            latest[kind] = entry
        }
        return latest
    }
}
