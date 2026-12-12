import Foundation

/// 压力界面层的待定策略占位参数（由产品与独立验证最终定案，UI 不得将其当作正式放行标准）。
public enum StressUIConfig {
    /// 评估有效时限占位值（秒）。超过该时限或跨日后一律呈现为「仅有历史结果」。
    public static let provisionalFreshness: TimeInterval = 3600
    /// 运动恢复期占位值（秒）。策略未定案前不猜测额外排除分钟数。
    public static let provisionalRecovery: TimeInterval = 0
}

/// 面向用户的压力视觉状态编码：严格区分已放行四档与非档位数据状态，支持非颜色图形辨识。
public enum StressBadgeKind: Equatable, Sendable {
    case tier(StressTier)           // 已通过独立验证放行的四档生理估算
    case validating                 // 已有可核实生理记录，但正式分档仍在验证中
    case accumulating               // 当前设备可比历史仍在积累，不套用人群标准
    case unsuitable(StressGap)      // 当前处于运动、恢复、睡眠、练习或背景不明等不适合评估情境
    case historical                 // 已超出有效时限或跨日，仅作为历史记录回看
    case empty                      // 暂未读到可用于估算的记录（不推断未佩戴或拒绝授权）

    /// 主标题（简洁自然中文，不含内部术语）。
    public var title: String {
        switch self {
        case .tier(.relaxed): "放松"
        case .tier(.steady): "平稳"
        case .tier(.elevated): "偏高"
        case .tier(.veryHigh): "很高"
        case .validating: "可核实记录"
        case .accumulating: "个人参照积累中"
        case .unsuitable(let gap): gap.userTitle
        case .historical: "仅有历史结果"
        case .empty: "尚无可读记录"
        }
    }

    /// 供 Apple Watch 与表盘复杂功能使用的短状态名（避免小屏折行）。
    public var shortTitle: String {
        switch self {
        case .tier(.relaxed): "放松"
        case .tier(.steady): "平稳"
        case .tier(.elevated): "偏高"
        case .tier(.veryHigh): "很高"
        case .validating: "可核实"
        case .accumulating: "积累中"
        case .unsuitable(.exercise): "运动中"
        case .unsuitable(.recovery): "恢复期"
        case .unsuitable(.asleep): "睡眠中"
        case .unsuitable(.practice): "练习中"
        case .unsuitable: "暂不评估"
        case .historical: "历史记录"
        case .empty: "无记录"
        }
    }

    /// 非颜色辨识用的 SF Symbols 图标名。
    public var symbolName: String {
        switch self {
        case .tier(.relaxed): "leaf"
        case .tier(.steady): "equal.circle"
        case .tier(.elevated): "exclamationmark.circle"
        case .tier(.veryHigh): "exclamationmark.triangle"
        case .validating: "waveform.path.ecg"
        case .accumulating: "chart.line.uptrend.xyaxis"
        case .unsuitable(.exercise): "figure.walk"
        case .unsuitable(.recovery): "figure.cooldown"
        case .unsuitable(.asleep): "moon.zzz"
        case .unsuitable(.practice): "wind"
        case .unsuitable: "circle.slash"
        case .historical: "clock.arrow.circlepath"
        case .empty: "circle.dashed"
        }
    }

    /// 用户侧平实解释文案。
    public var summary: String {
        switch self {
        case .tier(.relaxed): "最近一次有效估算处于较低负荷。"
        case .tier(.steady): "最近一次有效估算接近个人常态。"
        case .tier(.elevated): "出现值得留意的上升变化，单次不代表持续。"
        case .tier(.veryHigh): "优先确认当下状态与所处情境。"
        case .validating: "已读到可核实的生理记录，正式分档与参考分仍在独立验证中，暂不显示档位。"
        case .accumulating: "当前设备的可比历史仍在积累，不套用通用人群标准；不影响快记与自主放松。"
        case .unsuitable(let gap): gap.userExplanation
        case .historical: "已超出当前有效时限，保留原采样日期与时刻，不作为当下状态。"
        case .empty: "暂未读到可用于估算的新记录，可随时快记感受或直接放松。"
        }
    }

    /// 是否属于已放行的正式四档。
    public var isPublishedTier: Bool {
        if case .tier = self { return true }
        return false
    }
}

public extension StressGap {
    /// 面向用户的简短情境标题。
    var userTitle: String {
        switch self {
        case .baseline: "个人参照积累中"
        case .exercise: "运动中暂不评估"
        case .recovery: "运动恢复期暂不评估"
        case .asleep: "睡眠期间不参与日间评估"
        case .practice: "放松练习期间暂不评估"
        case .mixedSources: "多设备重叠暂不评估"
        case .unknown: "当前情境不适合评估"
        }
    }

    /// 面向用户的客观说明（仅在已知原因时解释，不臆测未佩戴或拒权）。
    var userExplanation: String {
        switch self {
        case .baseline: "当前设备近 28 天相近时段有效记录不足 7 天，暂不套用通用人群标准。"
        case .exercise: "采样期间处于运动或明显活动状态，不当作清醒静止样本评估。"
        case .recovery: "采样位于运动结束后恢复窗口内，暂不作为静止压力依据。"
        case .asleep: "该时段属于睡眠记录，不计入日间清醒评估。"
        case .practice: "该时段正在进行呼吸或放松练习，不参与常规评估。"
        case .mixedSources: "同一时间窗内存在多台手表重叠采样，已跳过合并。"
        case .unknown: "缺少可靠的清醒静止背景信息，暂不直接评估。"
        }
    }
}

public extension StressTier {
    /// 四档压力中文名。
    var userTitle: String {
        switch self {
        case .relaxed: "放松"
        case .steady: "平稳"
        case .elevated: "偏高"
        case .veryHigh: "很高"
        }
    }

    /// 供趋势图表纵轴排序使用（从低到高）。
    var axisOrder: Int {
        switch self {
        case .relaxed: 0
        case .steady: 1
        case .elevated: 2
        case .veryHigh: 3
        }
    }
}

public extension Relaxation.Kind {
    /// 放松项目中文名。
    var userTitle: String {
        switch self {
        case .breathing: "1 分钟呼吸"
        case .interaction: "静息波纹"
        }
    }
}

public extension Relaxation.Feedback {
    /// 放松后可选反馈中文名（不等于压力自评或客观降压证明）。
    var userTitle: String {
        switch self {
        case .lighter: "轻松一些"
        case .same: "差不多"
        case .tenser: "更紧张"
        }
    }
}

public extension StressCalibration.Missing {
    /// 校准未配对原因的用户可读中文说明。
    var userTitle: String {
        switch self {
        case .noRecord: "作答时无已到达的生理记录"
        case .outsideWindow: "最近生理记录已超出配对时间窗"
        case .late: "对应时段仅收到延迟补传记录"
        case .unsuitable: "当时处于运动、恢复或个人参照不足"
        case .changed: "原有健康记录已变更或删除"
        }
    }
}

/// 将原始设备来源标识转换为克制易读的展示名称，不暴露内部 bundle id。
public func formatStressSourceName(_ raw: String) -> String {
    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else { return "Apple Watch" }
    if let colon = trimmed.lastIndex(of: ":") {
        let model = String(trimmed[trimmed.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
        if !model.isEmpty {
            return model.hasPrefix("Watch") ? "Apple Watch · \(model)" : model
        }
    }
    return trimmed
}

/// 首页主卡与手表第 1 页共用的只读压力摘要投影。
public struct StressSummaryPresentation: Equatable, Sendable {
    public let badge: StressBadgeKind
    public let assessmentID: Date?
    public let measuredAt: Date?
    public let isHistorical: Bool
    public let isLate: Bool
    public let pulseBPM: Double?
    public let hrvMS: Double?
    public let sourceDisplayName: String?
    public let correctionText: String?

    /// iPhone 端基于唯一评估历史构建摘要（绝不读取研究候选档位）。
    public static func build(
        journal: StressJournal,
        now: Date,
        freshness: TimeInterval = StressUIConfig.provisionalFreshness,
        calendar: Calendar
    ) -> StressSummaryPresentation {
        let snapshot = journal.snapshot(at: now)
        let state = snapshot.state(at: now, freshness: freshness, calendar: calendar)
        guard let latest = journal.history.last else {
            return StressSummaryPresentation(
                badge: .empty,
                assessmentID: nil,
                measuredAt: nil,
                isHistorical: false,
                isLate: false,
                pulseBPM: nil,
                hrvMS: nil,
                sourceDisplayName: nil,
                correctionText: nil
            )
        }

        let badge = mapState(state)
        let pulseValues = latest.samples.filter { $0.metric == .pulse }.map(\.value)
        let hrvValues = latest.samples.filter { $0.metric == .sdnn }.map(\.value)

        return StressSummaryPresentation(
            badge: badge,
            assessmentID: latest.id,
            measuredAt: latest.measured,
            isHistorical: state == .historical,
            isLate: latest.late,
            pulseBPM: medianOrNil(pulseValues),
            hrvMS: medianOrNil(hrvValues),
            sourceDisplayName: formatStressSourceName(latest.source),
            correctionText: journal.corrections[latest.id]
        )
    }

    /// Apple Watch 端基于下发的轻摘要构建展示状态（不含原始值、备注或候选档）。
    public static func build(
        snapshot: WatchStressSnapshot?,
        now: Date,
        freshness: TimeInterval = StressUIConfig.provisionalFreshness,
        calendar: Calendar
    ) -> StressSummaryPresentation {
        guard let snapshot else {
            return StressSummaryPresentation(
                badge: .empty,
                assessmentID: nil,
                measuredAt: nil,
                isHistorical: false,
                isLate: false,
                pulseBPM: nil,
                hrvMS: nil,
                sourceDisplayName: nil,
                correctionText: nil
            )
        }
        let state = snapshot.state(at: now, freshness: freshness, calendar: calendar)
        let latest = snapshot.points.last
        return StressSummaryPresentation(
            badge: mapState(state),
            assessmentID: latest?.id,
            measuredAt: latest?.measured,
            isHistorical: state == .historical,
            isLate: false,
            pulseBPM: nil,
            hrvMS: nil,
            sourceDisplayName: nil,
            correctionText: nil
        )
    }

    private static func mapState(_ state: WatchStressSnapshot.State) -> StressBadgeKind {
        switch state {
        case .empty: .empty
        case .accumulating: .accumulating
        case .unsuitable(let gap): .unsuitable(gap)
        case .historical: .historical
        case .validating: .validating
        case .available(let tier): .tier(tier)
        }
    }
}

/// 单条记录的「判断依据详情」投影，严格绑定唯一窗口 ID（assessment.id）。
public struct StressEvidencePresentation: Identifiable, Equatable, Sendable {
    public let id: Date
    public let badge: StressBadgeKind
    public let measuredAt: Date
    public let receivedAt: Date
    public let isLate: Bool
    public let isHistorical: Bool
    public let methodDescription: String
    public let pulseValueText: String
    public let hrvValueText: String
    public let pulseReferenceText: String?
    public let sdnnReferenceText: String?
    public let sourceLabel: String
    public let limitationNote: String
    public let correctionText: String?

    public static func build(
        assessment: StressAssessment,
        correction: String?,
        now: Date,
        freshness: TimeInterval = StressUIConfig.provisionalFreshness,
        calendar: Calendar
    ) -> StressEvidencePresentation {
        let isExpired = now < assessment.measured
            || !calendar.isDate(now, inSameDayAs: assessment.measured)
            || now.timeIntervalSince(assessment.measured) > freshness

        let badge = assessment.displayBadge

        let pulseValues = assessment.samples.filter { $0.metric == .pulse }.map(\.value)
        let hrvValues = assessment.samples.filter { $0.metric == .sdnn }.map(\.value)

        let pulseText = medianOrNil(pulseValues).map { "\(Int($0.rounded())) 次/分" } ?? "未采集"
        let hrvText = medianOrNil(hrvValues).map { "\(Int($0.rounded())) ms" } ?? "未采集"

        let pulseRef = assessment.pulseReference.map {
            "近 28 天相近时段中位数 \(Int($0.median.rounded())) 次/分（\($0.days) 天有效）"
        }
        let sdnnRef = assessment.sdnnReference.map {
            "近 28 天相近时段中位数 \(Int($0.median.rounded())) ms（\($0.days) 天有效）"
        }

        let method: String
        switch assessment.model {
        case .combined:
            method = assessment.publishedTier == nil
                ? "基于心率与 HRV 综合对照（分档验证中，暂不出档）"
                : "基于心率与 HRV 综合估算"
        case .pulseOnly:
            method = assessment.publishedTier == nil
                ? "基于静止心率对照（未采集同窗 HRV，分档验证中）"
                : "基于静止心率估算（未采集同窗 HRV）"
        case nil:
            method = "仅记录原始生理测量"
        }

        let limitation: String
        if let gap = assessment.unavailable {
            limitation = gap.userExplanation
        } else if assessment.late {
            limitation = "该记录为延迟同步补传，保留原采样时间，不作为即时提醒依据。"
        } else if assessment.publishedTier == nil {
            limitation = "当前仅展示可核实的原始读数与个人历史参照；正式四档与参考分数须通过分设备独立验证后才开放。"
        } else if assessment.sdnnReference == nil {
            limitation = "本时间窗未采集到 HRV（SDNN），缺测保持留空，未用 0 替代。"
        } else {
            limitation = "仅反映该时刻相对个人近 28 天相近时段的生理变化，不构成心理或医疗诊断。"
        }

        return StressEvidencePresentation(
            id: assessment.id,
            badge: badge,
            measuredAt: assessment.measured,
            receivedAt: assessment.received,
            isLate: assessment.late,
            isHistorical: isExpired,
            methodDescription: method,
            pulseValueText: pulseText,
            hrvValueText: hrvText,
            pulseReferenceText: pulseRef,
            sdnnReferenceText: sdnnRef,
            sourceLabel: formatStressSourceName(assessment.source),
            limitationNote: limitation,
            correctionText: correction
        )
    }
}

/// 「趋势 → 压力与心脏」内的单日日内时间轴呈现模型：严格隔离未放行记录与已放行四档纵轴。
public struct StressDayTimelinePresentation: Equatable, Sendable {
    public struct Point: Identifiable, Equatable, Sendable {
        public let id: Date
        public let measuredAt: Date
        public let badge: StressBadgeKind
        public let publishedTier: StressTier?
        public let pulseBPM: Double?
        public let hrvMS: Double?
        public let isLate: Bool
        public let correctionText: String?
    }

    public let day: Date
    /// 仅包含已放行四档（publishedTier != nil）的评估点，用于绘制在四档纵轴。
    public let publishedPoints: [Point]
    /// 尚未放行或仅记录原始测量/情境排除的点位，隔离展示在底部中性区，绝不绘制在四档纵轴。
    public let rawOnlyPoints: [Point]
    /// 当日有效评估窗口次数（不折算成虚假持续时长）。
    public let validAssessmentCount: Int
    /// 当日本人的自觉压力记录（独立对照，互不覆盖）。
    public let subjectivePressures: [FeelingEntry]
    /// 当日放松记录。
    public let relaxations: [Relaxation]

    public var allPoints: [Point] {
        (publishedPoints + rawOnlyPoints).sorted { $0.measuredAt < $1.measuredAt }
    }

    public static func build(
        day: Date,
        journal: StressJournal,
        entries: [FeelingEntry],
        calendar: Calendar
    ) -> StressDayTimelinePresentation {
        let dayStart = calendar.startOfDay(for: day)
        let dayAssessments = journal.history
            .filter { calendar.isDate($0.measured, inSameDayAs: dayStart) }
            .sorted { $0.measured < $1.measured }

        var published: [Point] = []
        var rawOnly: [Point] = []
        var validCount = 0

        for row in dayAssessments {
            if row.model != nil { validCount += 1 }
            let pulse = medianOrNil(row.samples.filter { $0.metric == .pulse }.map(\.value))
            let hrv = medianOrNil(row.samples.filter { $0.metric == .sdnn }.map(\.value))
            let badge = row.displayBadge
            let point = Point(
                id: row.id,
                measuredAt: row.measured,
                badge: badge,
                publishedTier: row.publishedTier,
                pulseBPM: pulse,
                hrvMS: hrv,
                isLate: row.late,
                correctionText: journal.corrections[row.id]
            )
            if row.publishedTier != nil {
                published.append(point)
            } else {
                rawOnly.append(point)
            }
        }

        let subjective = entries
            .filter { $0.feeling.descriptor.kind == .pressure && calendar.isDate($0.occurredAt, inSameDayAs: dayStart) }
            .sorted { $0.occurredAt < $1.occurredAt }

        let relaxations = journal.relaxations.values
            .filter { calendar.isDate($0.start, inSameDayAs: dayStart) }
            .sorted { $0.start < $1.start }

        return StressDayTimelinePresentation(
            day: dayStart,
            publishedPoints: published,
            rawOnlyPoints: rawOnly,
            validAssessmentCount: validCount,
            subjectivePressures: subjective,
            relaxations: relaxations
        )
    }
}

/// 独立「压力报告」专题页呈现模型（按有效窗口计次，不折算持续时长，覆盖不足不强行排名）。
public struct StressReportPresentation: Equatable, Sendable {
    public struct TierCount: Identifiable, Equatable, Sendable {
        public let tier: StressTier
        public let count: Int
        public var id: StressTier { tier }
    }

    public struct HourSlot: Identifiable, Equatable, Sendable {
        public let hour: Int
        public let count: Int
        public var id: Int { hour }

        public var label: String {
            String(format: "%02d:00–%02d:00", hour, (hour + 1) % 24)
        }
    }

    public struct FeedbackCount: Identifiable, Equatable, Sendable {
        public let feedback: Relaxation.Feedback
        public let count: Int
        public var id: Relaxation.Feedback { feedback }
    }

    public struct DayRow: Identifiable, Equatable, Sendable {
        public let id: Date
        public let weekend: Bool
        public let totalRecords: Int
        public let validCount: Int
        public let latestSubjective: FeelingEntry?
        public let sleepDuration: TimeInterval?
        public let workoutCount: Int?
        public let completedRelaxations: Int
    }

    public let observedDays: Int
    public let validDays: Int
    public let totalValidAssessments: Int
    public let hasPublishedTiers: Bool
    public let tierCounts: [TierCount]
    public let peakHours: [HourSlot]
    public let weekdayValidDays: Int
    public let weekendValidDays: Int
    public let weekdayAssessments: Int
    public let weekendAssessments: Int
    public let canCompareWorkRest: Bool
    public let completedRelaxations: Int
    public let totalRelaxations: Int
    public let feedbackCounts: [FeedbackCount]
    public let revisionNotice: String?
    public let dayRows: [DayRow]

    public static func build(report: StressReport, calendar: Calendar) -> StressReportPresentation {
        let orderedTiers: [StressTier] = [.relaxed, .steady, .elevated, .veryHigh]
        let tierCounts = orderedTiers.map { TierCount(tier: $0, count: report.tiers[$0] ?? 0) }
        let hasPublished = tierCounts.contains { $0.count > 0 }

        let peakHours = report.hourly
            .map { HourSlot(hour: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count == rhs.count { return lhs.hour < rhs.hour }
                return lhs.count > rhs.count
            }

        var weekdayValidDays = 0
        var weekendValidDays = 0
        var weekdayAssessments = 0
        var weekendAssessments = 0
        var totalRelaxations = 0

        let dayRows: [DayRow] = report.days.reversed().map { day in
            let validInDay = day.timeline.filter { $0.model != nil }.count
            if validInDay > 0 {
                if day.weekend {
                    weekendValidDays += 1
                    weekendAssessments += validInDay
                } else {
                    weekdayValidDays += 1
                    weekdayAssessments += validInDay
                }
            }
            totalRelaxations += day.relaxation.count
            return DayRow(
                id: day.id,
                weekend: day.weekend,
                totalRecords: day.timeline.count,
                validCount: validInDay,
                latestSubjective: day.pressure.max { $0.occurredAt < $1.occurredAt },
                sleepDuration: day.sleep,
                workoutCount: day.workouts,
                completedRelaxations: day.relaxation.filter(\.completed).count
            )
        }

        let orderedFeedback: [Relaxation.Feedback] = [.lighter, .same, .tenser]
        let feedbackCounts = orderedFeedback.map {
            FeedbackCount(feedback: $0, count: report.feedback[$0] ?? 0)
        }

        let revisionNotice: String? = {
            guard report.revision > 0, let change = report.change else { return nil }
            switch change {
            case .readings: return "已随最新健康记录重算"
            case .context: return "已随情境更正更新"
            case .relaxation: return "已随放松记录更新"
            }
        }()

        return StressReportPresentation(
            observedDays: report.observedDays,
            validDays: report.validDays,
            totalValidAssessments: report.total,
            hasPublishedTiers: hasPublished,
            tierCounts: tierCounts,
            peakHours: peakHours,
            weekdayValidDays: weekdayValidDays,
            weekendValidDays: weekendValidDays,
            weekdayAssessments: weekdayAssessments,
            weekendAssessments: weekendAssessments,
            canCompareWorkRest: weekdayValidDays >= 2 && weekendValidDays >= 2,
            completedRelaxations: report.completed,
            totalRelaxations: totalRelaxations,
            feedbackCounts: feedbackCounts,
            revisionNotice: revisionNotice,
            dayRows: dayRows
        )
    }
}

/// 独立「两周校准」专题页呈现模型（四态清晰、独立计次、样本不足绝不自动延长）。
public struct CalibrationPresentation: Equatable, Sendable {
    public enum Phase: Equatable, Sendable {
        case notStarted                     // 尚未自愿开启
        case active(dayIndex: Int, totalDays: Int) // 进行中（第 N / 14 天）
        case exited(Date)                   // 已提前退出
        case completed                      // 已满 14 天期满
    }

    public let phase: Phase
    public let start: Date?
    public let end: Date?
    public let planned: Int
    public let delivered: Int
    public let undelivered: Int
    public let pending: Int
    public let answered: Int
    public let skipped: Int
    public let ignored: Int
    public let paired: Int
    public let unpaired: Int
    public let silentCandidates: Int
    public let reportedUnsuitable: Int
    public let combinedCoverage: Int
    public let pulseOnlyCoverage: Int
    public let reasons: [StressCalibration.Missing: Int]
    public let combinedDistribution: [Feeling: Int]
    public let pulseOnlyDistribution: [Feeling: Int]
    public let sampleSufficiencyNote: String

    /// 供「洞察」与「设置」入口复用的简短状态副标题。
    public var shortStatusSubtitle: String {
        switch phase {
        case .notStarted:
            return "未开始 · 自愿参与工作日随机盲答"
        case .active(let day, let total):
            return "进行中 · 第 \(day)/\(total) 天 · 已作答 \(answered) 次"
        case .exited:
            return "已提前退出 · 可查看汇总或重新开始"
        case .completed:
            return "已满 14 天 · 查看初步汇总报告"
        }
    }

    public static func build(
        calibration: StressCalibration?,
        now: Date,
        calendar: Calendar
    ) -> CalibrationPresentation {
        guard let calibration else {
            return CalibrationPresentation(
                phase: .notStarted,
                start: nil,
                end: nil,
                planned: 0,
                delivered: 0,
                undelivered: 0,
                pending: 0,
                answered: 0,
                skipped: 0,
                ignored: 0,
                paired: 0,
                unpaired: 0,
                silentCandidates: 0,
                reportedUnsuitable: 0,
                combinedCoverage: 0,
                pulseOnlyCoverage: 0,
                reasons: [:],
                combinedDistribution: [:],
                pulseOnlyDistribution: [:],
                sampleSufficiencyNote: "两周校准完全自愿，仅在您明确同意后启动，不自动开启或延长。"
            )
        }

        let report = calibration.report(at: now)
        let phase: Phase
        if let exited = calibration.exited {
            phase = .exited(exited)
        } else if now >= calibration.end {
            phase = .completed
        } else {
            let startDay = calendar.startOfDay(for: calibration.start)
            let today = calendar.startOfDay(for: now)
            let elapsedDays = max(0, calendar.dateComponents([.day], from: startDay, to: today).day ?? 0)
            phase = .active(dayIndex: min(14, elapsedDays + 1), totalDays: 14)
        }

        let sufficiencyNote: String
        if report.paired == 0 {
            sufficiencyNote = "当前有效配对为 0 次，暂不足以观察个人对照规律；期满后不会自动延长周期。"
        } else {
            sufficiencyNote = "当前已累计 \(report.paired) 次有效配对，仅提供描述性汇总，不以三档自评直接证明四档准确，期满后不会自动延长。"
        }

        return CalibrationPresentation(
            phase: phase,
            start: calibration.start,
            end: calibration.end,
            planned: report.planned,
            delivered: report.delivered,
            undelivered: report.undelivered,
            pending: report.pending,
            answered: report.answered,
            skipped: report.skipped,
            ignored: report.ignored,
            paired: report.paired,
            unpaired: report.unpaired,
            silentCandidates: report.silentCandidates,
            reportedUnsuitable: report.reportedUnsuitable,
            combinedCoverage: report.coverage[.combined] ?? 0,
            pulseOnlyCoverage: report.coverage[.pulseOnly] ?? 0,
            reasons: report.reasons,
            combinedDistribution: report.distribution[.combined] ?? [:],
            pulseOnlyDistribution: report.distribution[.pulseOnly] ?? [:],
            sampleSufficiencyNote: sufficiencyNote
        )
    }
}

/// 60 秒呼吸引导纯状态机（吸气 4 秒 → 停顿 2 秒 → 呼气 6 秒，共 5 轮 60 秒），双端共用。
public enum BreathingSessionState {
    public static let totalSeconds = 60
    public static let cycleSeconds = 12
    public static let totalCycles = 5

    public enum Phase: Equatable, Sendable {
        case inhale // 缓缓吸气（4 秒）
        case hold   // 静音停顿（2 秒）
        case exhale // 慢慢呼气（6 秒）

        public var title: String {
            switch self {
            case .inhale: "缓缓吸气"
            case .hold: "轻停片刻"
            case .exhale: "慢慢呼气"
            }
        }

        public var hapticHint: String {
            switch self {
            case .inhale: "轻振 · 缓缓吸气"
            case .hold: "静音停顿"
            case .exhale: "双振 · 慢慢呼气"
            }
        }
    }

    public struct Snapshot: Equatable, Sendable {
        public let phase: Phase
        public let phaseRemainingSeconds: Int
        public let remainingTotalSeconds: Int
        public let cycle: Int
        public let progress: Double
        public let ringScale: Double
        public let isCompleted: Bool
    }

    public static func progress(elapsedSeconds: Int) -> Snapshot {
        let clamped = min(max(0, elapsedSeconds), totalSeconds)
        let completed = clamped >= totalSeconds
        let remainingTotal = totalSeconds - clamped
        if completed {
            return Snapshot(
                phase: .exhale,
                phaseRemainingSeconds: 0,
                remainingTotalSeconds: 0,
                cycle: totalCycles,
                progress: 1.0,
                ringScale: 0.72,
                isCompleted: true
            )
        }
        let cycle = (clamped / cycleSeconds) + 1
        let offset = clamped % cycleSeconds
        let phase: Phase
        let phaseRemaining: Int
        let scale: Double
        if offset < 4 {
            phase = .inhale
            phaseRemaining = 4 - offset
            scale = 0.72 + (Double(offset + 1) / 4.0) * 0.28
        } else if offset < 6 {
            phase = .hold
            phaseRemaining = 6 - offset
            scale = 1.0
        } else {
            phase = .exhale
            phaseRemaining = 12 - offset
            scale = 1.0 - (Double(offset - 5) / 6.0) * 0.28
        }
        return Snapshot(
            phase: phase,
            phaseRemainingSeconds: phaseRemaining,
            remainingTotalSeconds: remainingTotal,
            cycle: cycle,
            progress: Double(clamped) / Double(totalSeconds),
            ringScale: scale,
            isCompleted: false
        )
    }

    /// 严格区分中途退出与正常完成：未满 60 秒一律 completed = false 且 feedback = nil。
    public static func makeRelaxation(
        id: UUID,
        start: Date,
        end: Date,
        elapsedSeconds: Int,
        feedback: Relaxation.Feedback?
    ) -> Relaxation {
        let fullDone = elapsedSeconds >= totalSeconds
        let safeEnd = max(end, start.addingTimeInterval(TimeInterval(max(1, elapsedSeconds))))
        return Relaxation(
            id: id,
            kind: .breathing,
            start: start,
            end: safeEnd,
            completed: fullDone,
            feedback: fullDone ? feedback : nil
        )
    }
}

/// 面向未来 Watch 表盘复杂功能（WidgetKit）的纯视图模型投影。
public struct StressComplicationPresentation: Equatable, Sendable {
    public let symbolName: String
    public let circularText: String
    public let timeText: String?
    public let isStale: Bool
    public let rectangularEyebrow: String
    public let rectangularTitle: String
    public let rectangularSubtitle: String

    public static func build(
        snapshot: WatchStressSnapshot?,
        latestPressure: Feeling?,
        now: Date,
        freshness: TimeInterval = StressUIConfig.provisionalFreshness,
        calendar: Calendar
    ) -> StressComplicationPresentation {
        let summary = StressSummaryPresentation.build(
            snapshot: snapshot,
            now: now,
            freshness: freshness,
            calendar: calendar
        )
        let timeStr = summary.measuredAt.map { $0.formatted(.dateTime.hour().minute()) }
        let stale = summary.isHistorical
        let eyebrow: String
        if stale {
            eyebrow = timeStr.map { "历史记录 · \($0) · 旧" } ?? "历史记录 · 旧"
        } else if summary.badge.isPublishedTier {
            eyebrow = timeStr.map { "生理估算 · \($0)" } ?? "生理估算"
        } else {
            eyebrow = timeStr.map { "日间状态 · \($0)" } ?? "日间状态"
        }

        let subtitle: String
        if let latestPressure, latestPressure.descriptor.kind == .pressure {
            subtitle = "本人自觉：\(latestPressure.descriptor.title)"
        } else {
            subtitle = "抬腕可快记或 1 分钟放松"
        }

        return StressComplicationPresentation(
            symbolName: summary.badge.symbolName,
            circularText: summary.badge.shortTitle,
            timeText: stale ? timeStr.map { "旧 \($0)" } : timeStr,
            isStale: stale,
            rectangularEyebrow: eyebrow,
            rectangularTitle: summary.badge.title,
            rectangularSubtitle: subtitle
        )
    }
}

public extension StressAssessment {
    /// 统一将单条记录映射为非档位状态或已放行四档（绝不读取研究候选字段）。
    var displayBadge: StressBadgeKind {
        if let gap = unavailable {
            return gap == .baseline ? .accumulating : .unsuitable(gap)
        }
        if let published = publishedTier {
            return .tier(published)
        }
        return .validating
    }
}

private func medianOrNil(_ values: [Double]) -> Double? {
    guard !values.isEmpty else { return nil }
    let sorted = values.sorted()
    let mid = sorted.count / 2
    return sorted.count.isMultiple(of: 2)
        ? (sorted[mid - 1] + sorted[mid]) / 2
        : sorted[mid]
}
