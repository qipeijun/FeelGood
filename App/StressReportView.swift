#if os(iOS)
import SwiftUI
import FeelingJournal

/// 独立「压力报告」专题页（从「洞察」推入）：按有效窗口计次，不折算持续时长，无睡眠时其余项仍完整可看。
struct StressReportView: View {
    let journal: StressJournal
    let data: ReviewData
    let entries: [FeelingEntry]
    let openDay: (Date) -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var colorScheme
    @State private var rangeDays: Int = 14

    private var interval: DateInterval {
        let now = Date()
        let todayStart = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(rangeDays - 1), to: todayStart) ?? todayStart
        let end = calendar.date(byAdding: .day, value: 1, to: todayStart) ?? now
        return DateInterval(start: start, end: end)
    }

    private var rawReport: StressReport {
        var sleepByDay: [Date: TimeInterval] = [:]
        var workoutsByDay: [Date: Int] = [:]
        let startDay = calendar.startOfDay(for: interval.start)
        for offset in 0..<rangeDays {
            guard let day = calendar.date(byAdding: .day, value: offset, to: startDay) else { continue }
            if let mainSleep = data.sleep(on: day, calendar: calendar).mainDuration {
                sleepByDay[day] = mainSleep
            }
            let workouts = data.dayIndex.workouts(on: day, calendar: calendar)
            if !workouts.isEmpty {
                workoutsByDay[day] = workouts.count
            }
        }
        return journal.report(
            interval: interval,
            calendar: calendar,
            entries: entries,
            sleep: sleepByDay,
            workouts: workoutsByDay
        )
    }

    private var presentation: StressReportPresentation {
        StressReportPresentation.build(report: rawReport, calendar: calendar)
    }

    var body: some View {
        let model = presentation
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("观察期", selection: $rangeDays) {
                    Text("近 7 天").tag(7)
                    Text("近 14 天").tag(14)
                    Text("近 28 天").tag(28)
                }
                .pickerStyle(.segmented)

                overviewHeroCard(model)
                tierDistributionCard(model)
                peakHoursAndWorkRestCard(model)
                relaxationFeedbackCard(model)
                dayComparisonList(model)
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 36)
        }
        .background(FGAtmosphereBackdrop(tint: FGTheme.cardiacRose))
        .navigationTitle("压力报告")
        .navigationBarTitleDisplayMode(.large)
    }

    private func overviewHeroCard(_ model: StressReportPresentation) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("近 \(rangeDays) 天日间观察")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(FGTheme.cardiacRose)
                Spacer()
                if let notice = model.revisionNotice {
                    SemanticBadge(text: notice, tint: FGTheme.brand, isEmphasized: true)
                } else {
                    Text("\(model.validDays)/\(model.observedDays) 天有效")
                        .font(.caption.weight(.medium))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }

            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(model.totalValidAssessments)")
                    .font(.system(size: 32, weight: .semibold))
                    .tracking(-0.6)
                    .monospacedDigit()
                Text("次有效日间记录")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }

            Text("按实际有效评估窗口计次，不把离散记录折算为持续高压时长，也绝不用差异暗示因果关系。")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                statTile(title: "有效日期覆盖", value: "\(model.validDays)/\(model.observedDays) 天", tint: FGTheme.brand)
                statTile(title: "完成放松", value: "\(model.completedRelaxations) 次", tint: FGTheme.feelingGreen)
            }
            .padding(.top, 2)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            FGTheme.surface,
                            FGTheme.surface,
                            FGTheme.cardiacRose.opacity(colorScheme == .dark ? 0.12 : 0.05)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    LinearGradient(colors: [FGTheme.cardTopHighlight, FGTheme.cardStroke], startPoint: .top, endPoint: .bottom),
                    lineWidth: 0.75
                )
        )
    }

    private func tierDistributionCard(_ model: StressReportPresentation) -> some View {
        FGCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("四档分布（按有效记录计次）")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    if !model.hasPublishedTiers {
                        SemanticBadge(text: "分档验证中", tint: FGTheme.moodCalm, isEmphasized: true)
                    }
                }

                if !model.hasPublishedTiers {
                    Text("当前阶段仅展示可核实的原始生理记录与覆盖情况；正式四档计数须在独立验证通过后开放，暂不将有效记录数充当四档。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    let maxCount = max(1, model.tierCounts.map(\.count).max() ?? 1)
                    VStack(spacing: 8) {
                        ForEach(model.tierCounts) { item in
                            let tint = FGTheme.color(for: item.tier)
                            HStack(spacing: 10) {
                                Image(systemName: StressBadgeKind.tier(item.tier).symbolName)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(tint)
                                    .frame(width: 16)
                                Text(item.tier.userTitle)
                                    .font(.subheadline.weight(.medium))
                                    .frame(width: 36, alignment: .leading)
                                GeometryReader { proxy in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(FGTheme.surfaceSubtle)
                                        if item.count > 0 {
                                            Capsule()
                                                .fill(tint)
                                                .frame(width: max(8, proxy.size.width * CGFloat(item.count) / CGFloat(maxCount)))
                                        }
                                    }
                                }
                                .frame(height: 8)
                                Text("\(item.count) 次")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .frame(width: 44, alignment: .trailing)
                            }
                        }
                    }
                }
            }
        }
    }

    private func peakHoursAndWorkRestCard(_ model: StressReportPresentation) -> some View {
        FGCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                Text("常见时段与工作日 / 休息日")
                    .font(.subheadline.weight(.semibold))

                if model.peakHours.isEmpty {
                    Text("观察期内暂无有效日间记录，佩戴手表并积累可比参照后将按小时统计记录频次。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("有效记录最常出现的时段（按次数）")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        ForEach(model.peakHours.prefix(3)) { slot in
                            HStack {
                                Text(slot.label)
                                    .font(.subheadline.weight(.medium))
                                    .monospacedDigit()
                                Spacer()
                                Text("\(slot.count) 次")
                                    .font(.caption.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(FGTheme.brand)
                            }
                        }
                    }
                }

                Divider().opacity(0.45)

                HStack(spacing: 10) {
                    statTile(
                        title: "工作日（\(model.weekdayValidDays) 天有效）",
                        value: "\(model.weekdayAssessments) 次",
                        tint: FGTheme.brand
                    )
                    statTile(
                        title: "休息日（\(model.weekendValidDays) 天有效）",
                        value: "\(model.weekendAssessments) 次",
                        tint: FGTheme.moodCalm
                    )
                }

                if !model.canCompareWorkRest {
                    Text("工作日或休息日有效覆盖不足 2 天，暂不进行高低对比排名。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func relaxationFeedbackCard(_ model: StressReportPresentation) -> some View {
        FGCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("放松练习与主观反馈")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    Text("完成 \(model.completedRelaxations) / 共 \(model.totalRelaxations) 次")
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                if model.completedRelaxations == 0 {
                    Text("观察期内暂无完整完成的放松练习；随时可在「今天」页或手表自主开始 1 分钟呼吸或静息波纹。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 8) {
                        ForEach(model.feedbackCounts) { item in
                            VStack(spacing: 3) {
                                Text("\(item.count)")
                                    .font(.headline.weight(.semibold))
                                    .monospacedDigit()
                                Text(item.feedback.userTitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(FGTheme.surfaceSubtle))
                        }
                    }
                    Text("练习后反馈仅记录当下主观体验，不作为客观降压证明，也不改写原始记录。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func dayComparisonList(_ model: StressReportPresentation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("身心与作息对照（点按进入当日时间线）")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("无睡眠不阻断其余项")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 4)

            if model.dayRows.isEmpty {
                FGCard(padding: 18, cornerRadius: 20) {
                    Text("观察期内暂无身心记录，佩戴手表或记录此刻感受后即可在此逐日追溯。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            } else {
                FGCard(padding: 0, cornerRadius: 22) {
                    VStack(spacing: 0) {
                        ForEach(Array(model.dayRows.enumerated()), id: \.element.id) { idx, row in
                            Button { openDay(row.id) } label: {
                                HStack(spacing: 10) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        HStack(spacing: 6) {
                                            Text(row.id, format: .dateTime.month().day().weekday())
                                                .font(.subheadline.weight(.semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(.primary)
                                            if row.weekend {
                                                SemanticBadge(text: "休息日")
                                            }
                                        }
                                        Text(dayRowSubtitle(row))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                    }
                                    Spacer()
                                    if let subjective = row.latestSubjective {
                                        SemanticBadge(
                                            text: "自觉\(subjective.feeling.descriptor.title)",
                                            tint: FGTheme.color(for: subjective.feeling),
                                            isEmphasized: true
                                        )
                                    }
                                    Image(systemName: "chevron.right")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 16)
                                .padding(.vertical, 13)
                            }
                            if idx < model.dayRows.count - 1 {
                                Divider().opacity(0.45).padding(.leading, 16)
                            }
                        }
                    }
                }
            }
        }
    }

    private func dayRowSubtitle(_ row: StressReportPresentation.DayRow) -> String {
        var parts: [String] = []
        if row.validCount > 0 {
            parts.append("有效记录 \(row.validCount) 次")
        } else if row.totalRecords > 0 {
            parts.append("原始记录 \(row.totalRecords) 条")
        }
        if let sleep = row.sleepDuration {
            parts.append("主睡眠 \(DurationFormat.text(sleep))")
        }
        if let workouts = row.workoutCount, workouts > 0 {
            parts.append("训练 \(workouts) 次")
        }
        if row.completedRelaxations > 0 {
            parts.append("放松 \(row.completedRelaxations) 次")
        }
        return parts.isEmpty ? "当日仅有自觉记录" : parts.joined(separator: " · ")
    }

    private func statTile(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(value)
                .font(.headline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(FGTheme.surfaceSubtle))
    }
}
#endif
