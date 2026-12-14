import Foundation

/// 全应用统一时长格式化，避免直接暴露原始分钟数。
public enum DurationFormat {
    /// 将秒数格式化为「X小时Y分」或「Y分钟」；缺测返回「暂无记录」。
    public static func text(_ duration: TimeInterval?) -> String {
        guard let duration, duration.isFinite, duration >= 0 else { return "暂无记录" }
        let totalMinutes = Int((duration / 60).rounded())
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return "\(hours)小时\(minutes)分"
        }
        return "\(minutes)分钟"
    }

    /// 拆分小时与分钟用于大圆体数字和单位排版。
    public static func components(_ duration: TimeInterval?) -> (hours: Int, minutes: Int)? {
        guard let duration, duration.isFinite, duration >= 0 else { return nil }
        let totalMinutes = Int((duration / 60).rounded())
        return (totalMinutes / 60, totalMinutes % 60)
    }

    /// 格式化正负差值（如「较近 7 日 +24 分」）。
    public static func signedMinutesDelta(_ deltaSeconds: TimeInterval) -> String {
        let mins = Int((deltaSeconds / 60).rounded())
        if mins == 0 { return "持平" }
        let sign = mins > 0 ? "+" : "-"
        let absMin = abs(mins)
        if absMin >= 60 {
            return "\(sign)\(absMin / 60)小时\(absMin % 60)分"
        }
        return "\(sign)\(absMin)分"
    }
}

/// 双轨时间刻度轴的节点归属：严格区分客观测量与主观感受。
public enum TimelineTrack: String, Equatable, Sendable {
    case measurement // Apple Watch、Keep、HealthKit 等客观采集或补记测量
    case feeling     // 本人主动记录的心情、自觉压力或精力
}

/// 折叠后的单晚睡眠分期摘要，用于单日时间线与睡眠阶段图展开。
public struct SleepStageSummary: Equatable, Sendable {
    public let start: Date
    public let end: Date
    public let deep: TimeInterval
    public let core: TimeInterval
    public let rem: TimeInterval
    public let awake: TimeInterval
    public let sources: [String]
    public let samples: [SleepSample]

    /// 供「今天」页和单日时间线展示的紧凑来源说明。
    public var sourceLabel: String {
        sources.isEmpty ? "苹果健康" : sources.joined(separator: " / ")
    }

    /// 是否有细粒度的四段睡眠分期数据。
    public var hasDetailedStages: Bool {
        samples.contains { $0.phase == .deep || $0.phase == .core || $0.phase == .rem }
    }

    public static func build(from day: SleepDay) -> SleepStageSummary? {
        guard let night = day.mainInterval else { return nil }
        let sleeping = day.samples.filter {
            $0.phase != .inBed && $0.start >= night.start && $0.end <= night.end
        }
        guard let first = sleeping.min(by: { $0.start < $1.start }),
              let last = sleeping.max(by: { $0.end < $1.end }) else {
            return nil
        }
        var deep: TimeInterval = 0
        var core: TimeInterval = 0
        var rem: TimeInterval = 0
        var awake: TimeInterval = 0
        var sourceSet: [String] = []

        for sample in sleeping.sorted(by: { $0.start < $1.start }) {
            let span = max(0, sample.end.timeIntervalSince(sample.start))
            switch sample.phase {
            case .deep: deep += span
            case .core: core += span
            case .asleep: break
            case .rem: rem += span
            case .awake: awake += span
            case .inBed: break
            }
            if !sourceSet.contains(sample.source) {
                sourceSet.append(sample.source)
            }
        }
        return SleepStageSummary(
            start: first.start,
            end: last.end,
            deep: deep,
            core: core,
            rem: rem,
            awake: awake,
            sources: sourceSet,
            samples: sleeping.sorted { $0.start < $1.start }
        )
    }
}

/// 单日高频生理指标摘要（避免心率/多条 HRV 刷爆时间线）。
public struct DailyCardiacSummary: Equatable, Sendable {
    public let metric: HealthMetric
    public let average: Double
    public let minValue: Double
    public let maxValue: Double
    public let sampleCount: Int
    public let source: String
    public let samples: [HealthReading]
}

/// 单日时间线统一事件模型：睡眠、高频心率与多条 HRV 自动折叠为清晰摘要节点。
public struct TimelineEvent: Identifiable, Equatable, Sendable {
    public enum Payload: Equatable, Sendable {
        case sleepSummary(duration: TimeInterval, summary: SleepStageSummary)
        case nap(Nap)
        case feeling(FeelingEntry)
        case reading(HealthReading)
        case cardiacSummary(DailyCardiacSummary)
        case workout(WorkoutReading)
        case stressAssessment(StressAssessment, correction: String?)
        case relaxation(Relaxation)
    }

    public let id: String
    public let occurredAt: Date
    public let track: TimelineTrack
    public let payload: Payload

    public static func buildDay(
        _ day: Date,
        sleep: SleepDay,
        health: HealthReview,
        entries: [FeelingEntry],
        calendar: Calendar,
        dayIndex: HealthDayIndex? = nil,
        stressAssessments: [StressAssessment] = [],
        stressCorrections: [Date: String] = [:],
        relaxations: [Relaxation] = []
    ) -> [TimelineEvent] {
        var result: [TimelineEvent] = []
        let dayStart = calendar.startOfDay(for: day)

        if let mainDuration = sleep.mainDuration, let summary = SleepStageSummary.build(from: sleep) {
            result.append(TimelineEvent(
                id: "sleep-summary-\(dayStart.timeIntervalSinceReferenceDate)",
                occurredAt: summary.end,
                track: .measurement,
                payload: .sleepSummary(duration: mainDuration, summary: summary)
            ))
        }

        for nap in sleep.naps {
            result.append(TimelineEvent(
                id: "nap-\(nap.id.uuidString)",
                occurredAt: nap.start,
                track: .measurement,
                payload: .nap(nap)
            ))
        }

        for entry in entries where calendar.isDate(entry.occurredAt, inSameDayAs: day) {
            result.append(TimelineEvent(
                id: "feeling-\(entry.id.uuidString)",
                occurredAt: entry.occurredAt,
                track: .feeling,
                payload: .feeling(entry)
            ))
        }

        let dayReadings = dayIndex?.readings(on: day, calendar: calendar)
            ?? health.readings.filter { calendar.isDate($0.date, inSameDayAs: day) }

        var heartRates: [HealthReading] = []
        var hrvReadings: [HealthReading] = []

        for reading in dayReadings where reading.metric != .steps {
            switch reading.metric {
            case .heartRate:
                heartRates.append(reading)
            case .hrv:
                hrvReadings.append(reading)
            default:
                result.append(TimelineEvent(
                    id: "reading-\(reading.id)",
                    occurredAt: reading.date,
                    track: .measurement,
                    payload: .reading(reading)
                ))
            }
        }

        // 将当日多条心率（或系统日聚合记录）收敛为 1 条心率范围摘要节点。
        if !heartRates.isEmpty {
            let sorted = heartRates.sorted { $0.date < $1.date }
            let avg = sorted.reduce(0) { $0 + $1.value } / Double(sorted.count)
            let minV = sorted.compactMap { $0.minValue ?? $0.value }.min() ?? avg
            let maxV = sorted.compactMap { $0.maxValue ?? $0.value }.max() ?? avg
            let totalSamples = sorted.reduce(0) { $0 + ($1.sampleCount ?? 1) }
            let sources = Array(Set(sorted.map(\.source))).sorted().joined(separator: " / ")
            let summary = DailyCardiacSummary(
                metric: .heartRate,
                average: avg,
                minValue: minV,
                maxValue: maxV,
                sampleCount: totalSamples,
                source: sources,
                samples: sorted
            )
            result.append(TimelineEvent(
                id: "cardiac-hr-\(dayStart.timeIntervalSinceReferenceDate)",
                occurredAt: sorted.last?.date ?? dayStart,
                track: .measurement,
                payload: .cardiacSummary(summary)
            ))
        }

        // 当日有多条 HRV 时折叠为 1 条可展开摘要节点；单条直接展示原记录。
        if hrvReadings.count == 1, let single = hrvReadings.first {
            result.append(TimelineEvent(
                id: "reading-\(single.id)",
                occurredAt: single.date,
                track: .measurement,
                payload: .reading(single)
            ))
        } else if hrvReadings.count > 1 {
            let sorted = hrvReadings.sorted { $0.date < $1.date }
            let avg = sorted.reduce(0) { $0 + $1.value } / Double(sorted.count)
            let minV = sorted.map(\.value).min() ?? avg
            let maxV = sorted.map(\.value).max() ?? avg
            let sources = Array(Set(sorted.map(\.source))).sorted().joined(separator: " / ")
            let summary = DailyCardiacSummary(
                metric: .hrv,
                average: avg,
                minValue: minV,
                maxValue: maxV,
                sampleCount: sorted.count,
                source: sources,
                samples: sorted
            )
            result.append(TimelineEvent(
                id: "cardiac-hrv-\(dayStart.timeIntervalSinceReferenceDate)",
                occurredAt: sorted.last?.date ?? dayStart,
                track: .measurement,
                payload: .cardiacSummary(summary)
            ))
        }

        let dayWorkouts = dayIndex?.workouts(on: day, calendar: calendar)
            ?? health.workouts.filter { calendar.isDate($0.start, inSameDayAs: day) }
        for workout in dayWorkouts {
            result.append(TimelineEvent(
                id: "workout-\(workout.id.uuidString)",
                occurredAt: workout.start,
                track: .measurement,
                payload: .workout(workout)
            ))
        }

        for row in stressAssessments where calendar.isDate(row.measured, inSameDayAs: dayStart) {
            result.append(TimelineEvent(
                id: "stress-\(row.id.timeIntervalSinceReferenceDate)",
                occurredAt: row.measured,
                track: .measurement,
                payload: .stressAssessment(row, correction: stressCorrections[row.id])
            ))
        }

        for item in relaxations where calendar.isDate(item.start, inSameDayAs: dayStart) {
            result.append(TimelineEvent(
                id: "relax-\(item.id.uuidString)",
                occurredAt: item.start,
                track: .feeling,
                payload: .relaxation(item)
            ))
        }

        return result.sorted { lhs, rhs in
            if lhs.occurredAt == rhs.occurredAt {
                return lhs.id < rhs.id
            }
            return lhs.occurredAt < rhs.occurredAt
        }
    }
}

/// 「今天」首屏焦点观察与五维摘要组装模型。
public struct TodayObservation: Equatable, Sendable {
    public enum Tone: Equatable, Sendable {
        case feelingAlert   // 近期记录了压力偏高或情绪低落
        case calm           // 正常可回溯观察
        case empty          // 当天暂无记录
    }

    public let headline: String
    public let subtitle: String
    public let footer: String
    public let tone: Tone
}

public struct TodaySnapshot: Equatable, Sendable {
    public let observation: TodayObservation
    public let sleep: SleepDay
    public let sleepSummary: SleepStageSummary?
    public let sleepDeltaFromSevenDayMean: TimeInterval?
    public let pendingNap: Nap?
    public let latestWeight: HealthReading?
    public let latestWeightAverage: Double?
    public let weightDeltaFromAverage: Double?
    public let todaySteps: Double?
    public let sevenDayStepAverage: Double?
    public let todayWorkoutMinutes: Int
    public let latestPressure: FeelingEntry?
    public let latestHRV: HealthReading?
    public let hrvBaselineGauge: BaselineGauge?
    public let latestMood: FeelingEntry?
    public let recentMoodStrip: [Feeling?] // 近 6 天主心情，nil 表示当天未填

    public static func build(
        today: Date,
        sleep: SleepDay,
        health: HealthReview,
        entries: [FeelingEntry],
        calendar: Calendar,
        dayIndex: HealthDayIndex? = nil,
        sleepIndex: SleepReview? = nil
    ) -> TodaySnapshot {
        let dayStart = calendar.startOfDay(for: today)
        let todayEntries = entries
            .filter { calendar.isDate($0.occurredAt, inSameDayAs: dayStart) }
            .sorted { $0.occurredAt < $1.occurredAt }

        let latestPressure = todayEntries.last { $0.feeling.descriptor.kind == .pressure }
        let latestMood = todayEntries.last { $0.feeling.descriptor.kind == .mood }
        let latestFeeling = todayEntries.last

        let weightPool = dayIndex?.readings(for: .weight) ?? health.readings.filter { $0.metric == .weight }
        let latestWeight = weightPool.filter { $0.date <= today }.max { $0.date < $1.date }
        let latestWeightAverage = latestWeight.flatMap {
            health.weightAverage(endingOn: today, sourceKey: $0.sourceKey, calendar: calendar)?.average
        }
        let weightDelta = (latestWeight != nil && latestWeightAverage != nil)
            ? (latestWeight!.value - latestWeightAverage!) : nil

        let todaySteps: Double?
        if let dayIndex {
            todaySteps = dayIndex.steps(on: dayStart, calendar: calendar)
        } else {
            let stepReadings = health.readings.filter {
                $0.metric == .steps && calendar.isDate($0.date, inSameDayAs: dayStart)
            }
            todaySteps = stepReadings.isEmpty ? nil : stepReadings.reduce(0) { $0 + $1.value }
        }

        // 近 7 日（不含今日）步数与睡眠均值，用于首页卡片直观对比。
        var pastSteps: [Double] = []
        var pastSleeps: [TimeInterval] = []
        for offset in 1...7 {
            guard let pastDay = calendar.date(byAdding: .day, value: -offset, to: dayStart) else { continue }
            if let s = dayIndex?.steps(on: pastDay, calendar: calendar) {
                pastSteps.append(s)
            }
            if let sleepIndex, let dur = sleepIndex.day(pastDay, calendar: calendar).totalDuration {
                pastSleeps.append(dur)
            }
        }
        let sevenDayStepAverage = pastSteps.isEmpty ? nil : pastSteps.reduce(0, +) / Double(pastSteps.count)
        let sleepDelta: TimeInterval? = {
            guard let currentTotal = sleep.totalDuration, !pastSleeps.isEmpty else { return nil }
            let mean = pastSleeps.reduce(0, +) / Double(pastSleeps.count)
            return currentTotal - mean
        }()

        let todayWorkouts = dayIndex?.workouts(on: dayStart, calendar: calendar)
            ?? health.workouts.filter { calendar.isDate($0.start, inSameDayAs: dayStart) }
        let todayWorkoutMinutes = Int(todayWorkouts.reduce(0) { $0 + $1.duration } / 60)

        let hrvPool = dayIndex?.readings(for: .hrv) ?? health.readings.filter { $0.metric == .hrv }
        let latestHRV = hrvPool
            .filter { calendar.isDate($0.date, inSameDayAs: dayStart) }
            .max { $0.date < $1.date }
        let hrvGauge: BaselineGauge? = latestHRV.flatMap { reading in
            guard let band = CardiacRangeBand.build(metric: .hrv, endingOn: today, readings: hrvPool, calendar: calendar) else {
                return nil
            }
            return BaselineGauge.build(value: reading.value, band: band)
        }

        let recentMoodStrip: [Feeling?] = (0..<6).reversed().compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: dayStart) else { return nil }
            return entries
                .filter { $0.feeling.descriptor.kind == .mood && calendar.isDate($0.occurredAt, inSameDayAs: day) }
                .max { $0.occurredAt < $1.occurredAt }?.feeling
        }

        let sleepSummary = SleepStageSummary.build(from: sleep)
        let pendingNap = sleep.naps.first { $0.status == .pending }

        let observation = buildObservation(
            latestFeeling: latestFeeling,
            sleep: sleep,
            todaySteps: todaySteps
        )

        return TodaySnapshot(
            observation: observation,
            sleep: sleep,
            sleepSummary: sleepSummary,
            sleepDeltaFromSevenDayMean: sleepDelta,
            pendingNap: pendingNap,
            latestWeight: latestWeight,
            latestWeightAverage: latestWeightAverage,
            weightDeltaFromAverage: weightDelta,
            todaySteps: todaySteps,
            sevenDayStepAverage: sevenDayStepAverage,
            todayWorkoutMinutes: todayWorkoutMinutes,
            latestPressure: latestPressure,
            latestHRV: latestHRV,
            hrvBaselineGauge: hrvGauge,
            latestMood: latestMood,
            recentMoodStrip: recentMoodStrip
        )
    }

    private static func buildObservation(
        latestFeeling: FeelingEntry?,
        sleep: SleepDay,
        todaySteps: Double?
    ) -> TodayObservation {
        var footerParts: [String] = []
        if let total = sleep.totalDuration {
            footerParts.append("睡眠 \(DurationFormat.text(total))")
        }
        if let todaySteps {
            footerParts.append("步行 \(Int(todaySteps).formatted()) 步")
        }
        let footer = footerParts.isEmpty ? "零健康数据时仍可完整记录感受" : footerParts.joined(separator: " · ")

        if let entry = latestFeeling {
            let desc = entry.feeling.descriptor
            let kindTitle = entry.allDay == true ? "全天心情" : desc.kind.title
            let headline = "今天记下了\(kindTitle)\(desc.title)"
            let trimmedNote = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
            let subtitle = trimmedNote.isEmpty
                ? "\(entry.source.title) · 点按查看当日时间线"
                : "\(entry.source.title) · “\(trimmedNote)”"
            let isAlert = entry.feeling == .pressureHigh || entry.feeling == .veryLowMood || entry.feeling == .tired
            return TodayObservation(
                headline: headline,
                subtitle: subtitle,
                footer: footer,
                tone: isAlert ? .feelingAlert : .calm
            )
        }

        if let main = sleep.mainDuration {
            return TodayObservation(
                headline: "昨夜主睡眠 \(DurationFormat.text(main))",
                subtitle: "可在下方随时留下一句此刻感受，与身体记录放在同一天回看。",
                footer: footer,
                tone: .calm
            )
        }

        return TodayObservation(
            headline: "今天还没有记录",
            subtitle: "点下方快记条或右上角 +，用 3 秒记下此刻的心情、压力或精力。",
            footer: footer,
            tone: .empty
        )
    }
}

/// 情绪月历每日单元格状态：明确区分「未填」与本人填写的「平静」。
public struct MoodCalendarDay: Identifiable, Equatable, Sendable {
    public let date: Date
    public let dayNumber: Int
    public let feeling: Feeling? // nil 表示当天未填，非 nil 表示本人已填
    public let entryCount: Int

    public var id: Date { date }

    public static func buildMonth(
        containing referenceDate: Date,
        entries: [FeelingEntry],
        calendar: Calendar
    ) -> [MoodCalendarDay] {
        guard let interval = calendar.dateInterval(of: .month, for: referenceDate) else { return [] }
        let count = calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 0
        let moodEntries = entries.filter { $0.feeling.descriptor.kind == .mood }

        return (0..<count).compactMap { offset in
            guard let date = calendar.date(byAdding: .day, value: offset, to: interval.start) else { return nil }
            let dayEntries = moodEntries
                .filter { calendar.isDate($0.occurredAt, inSameDayAs: date) }
                .sorted { $0.occurredAt < $1.occurredAt }
            // 全天心情优先代表当日主情绪，否则取当日最后一次即时情绪。
            let primary = dayEntries.last(where: { $0.allDay == true })?.feeling ?? dayEntries.last?.feeling
            return MoodCalendarDay(
                date: date,
                dayNumber: calendar.component(.day, from: date),
                feeling: primary,
                entryCount: dayEntries.count
            )
        }
    }
}

/// 心脏指标 28 天个人参考区间带（有效记录至少 7 天时才展示）。
public struct CardiacRangeBand: Equatable, Sendable {
    public let lower: Double
    public let upper: Double
    public let median: Double
    public let dayCount: Int

    /// 描述与个人范围的差异，不把单次读数解释为恢复好坏。
    public func heartbeatSummary(for value: Double) -> String {
        if value > upper { return "比平时起伏大" }
        if value < lower { return "比平时起伏小" }
        return "和平时差不多"
    }

    public static func build(
        metric: HealthMetric,
        endingOn date: Date,
        readings: [HealthReading],
        calendar: Calendar
    ) -> CardiacRangeBand? {
        guard metric == .hrv || metric == .restingHeartRate else { return nil }
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: date)) ?? date
        guard let start = calendar.date(byAdding: .day, value: -28, to: end) else { return nil }
        let windowed = readings.filter { $0.metric == metric && $0.date >= start && $0.date < end }
        let byDay = Dictionary(grouping: windowed) { calendar.startOfDay(for: $0.date) }
        guard byDay.count >= 7 else { return nil }
        let dailyMedians = byDay.values.map { values -> Double in
            let sorted = values.map(\.value).sorted()
            let mid = sorted.count / 2
            return sorted.count.isMultiple(of: 2) ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
        }.sorted()

        let lowerIdx = max(0, Int(Double(dailyMedians.count - 1) * 0.25))
        let upperIdx = min(dailyMedians.count - 1, Int(Double(dailyMedians.count - 1) * 0.75))
        let midIdx = dailyMedians.count / 2
        let median = dailyMedians.count.isMultiple(of: 2)
            ? (dailyMedians[midIdx - 1] + dailyMedians[midIdx]) / 2
            : dailyMedians[midIdx]

        return CardiacRangeBand(
            lower: dailyMedians[lowerIdx],
            upper: dailyMedians[upperIdx],
            median: median,
            dayCount: dailyMedians.count
        )
    }
}

/// 周报编辑式呈现模型：提供零基统一比例尺与自然语言主观察标题。
public struct WeeklyInsightPresentation: Equatable, Sendable {
    public struct PairBar: Identifiable, Equatable, Sendable {
        public let pair: PressurePair
        public let normalizedRatio: Double // 0.0...1.0，零基共享比例尺
        public let durationText: String
        public var id: Date { pair.day }
    }

    public let headline: String
    public let coverageText: String
    public let shorterGroupText: String
    public let longerGroupText: String
    public let referenceScaleDuration: TimeInterval // 统一零基满刻度（至少 8 小时）
    public let sevenHourMarkerRatio: Double         // 7 小时参考线所在比例
    public let bars: [PairBar]

    public static func build(from review: WeeklyPressureReview) -> WeeklyInsightPresentation {
        let scaleMax = max(8 * 3600, review.pairs.map(\.mainSleep).max() ?? 8 * 3600)
        let bars = review.pairs.map { pair in
            PairBar(
                pair: pair,
                normalizedRatio: min(1.0, max(0.0, pair.mainSleep / scaleMax)),
                durationText: DurationFormat.text(pair.mainSleep)
            )
        }

        let headline: String
        let shorterText: String
        let longerText: String

        if let comparison = review.comparison {
            if comparison.shorterHigh == comparison.shorter.count && comparison.shorterHigh > 0 {
                headline = "睡得较短的 \(comparison.shorter.count) 天，你都记了压力偏高。"
            } else if comparison.shorterHigh > 0 {
                headline = "睡得较短的 \(comparison.shorter.count) 天中，有 \(comparison.shorterHigh) 天记了压力偏高。"
            } else {
                headline = "本周睡得较短的 \(comparison.shorter.count) 天，下午压力均未偏高。"
            }
            shorterText = "\(comparison.shorterHigh)/\(comparison.shorter.count) 天偏高"
            longerText = "\(comparison.longerHigh)/\(comparison.longer.count) 天偏高"
        } else if review.pairs.isEmpty {
            headline = "本周暂无同时包含主睡眠与下午压力的记录。"
            shorterText = "—"
            longerText = "—"
        } else {
            headline = "本周有 \(review.pairs.count) 天成对记录，暂不足以分组比较。"
            shorterText = "待积累"
            longerText = "待积累"
        }

        return WeeklyInsightPresentation(
            headline: headline,
            coverageText: "\(review.pairs.count)/\(review.days.count) 天配对 · 下午最后一次自评",
            shorterGroupText: shorterText,
            longerGroupText: longerText,
            referenceScaleDuration: scaleMax,
            sevenHourMarkerRatio: min(1.0, (7 * 3600) / scaleMax),
            bars: bars
        )
    }
}
