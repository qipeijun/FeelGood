#if os(iOS)
import SwiftUI
import FeelingJournal

/// 月报 / 周期五维对比网格：有效天数与上期变化清晰可读。
struct PeriodOverviewGrid: View {
    let current: PeriodReview
    let previous: PeriodReview?
    let select: (Date) -> Void

    private var sleepMean: TimeInterval? {
        let durations = current.sleepDurations()
        guard !durations.isEmpty else { return nil }
        return durations.reduce(0, +) / Double(durations.count)
    }

    private var previousSleepMean: TimeInterval? {
        guard let previous else { return nil }
        let durations = previous.sleepDurations()
        guard !durations.isEmpty else { return nil }
        return durations.reduce(0, +) / Double(durations.count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 11), GridItem(.flexible(), spacing: 11)], spacing: 11) {
                metricCard(
                    title: "全天睡眠",
                    tint: FGTheme.sleepCore,
                    value: DurationFormat.text(sleepMean),
                    detail: sleepDetail
                )

                metricCard(
                    title: "步数均值",
                    tint: FGTheme.feelingGreen,
                    value: current.dailyMean(.steps).map { "\(Int($0.mean.rounded()).formatted()) 步" } ?? "暂无记录",
                    detail: numericDetail(for: .steps, unit: "步", precision: 0)
                )

                metricCard(
                    title: "自觉压力",
                    tint: FGTheme.feelingCoral,
                    value: "\(current.feedbackDates(.pressure).count)/\(current.days.count) 天",
                    detail: pressureDetail
                )

                metricCard(
                    title: "训练时长",
                    tint: FGTheme.brand,
                    value: current.workoutDates().isEmpty ? "暂无记录" : DurationFormat.text(current.workoutMinutes() * 60),
                    detail: workoutDetail
                )

                metricCard(
                    title: "HRV · SDNN",
                    tint: FGTheme.cardiacRose,
                    value: current.dailyMean(.hrv).map { "\($0.mean.formatted(.number.precision(.fractionLength(0...1)))) ms" } ?? "暂无记录",
                    detail: numericDetail(for: .hrv, unit: "ms", precision: 1)
                )

                metricCard(
                    title: "静息心率",
                    tint: FGTheme.cardiacRose,
                    value: current.dailyMean(.restingHeartRate).map { "\($0.mean.formatted(.number.precision(.fractionLength(0...1)))) 次/分" } ?? "暂无记录",
                    detail: numericDetail(for: .restingHeartRate, unit: "次/分", precision: 1)
                )
            }

            weightBySourceCard
            moodSummaryCard
        }
    }

    private func metricCard(title: String, tint: Color, value: String, detail: String) -> some View {
        FGCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(value)
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.8)
                    .lineLimit(1)
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }
            .frame(minHeight: 84, alignment: .topLeading)
        }
    }

    private var sleepDetail: String {
        let count = current.sleepDurations().count
        guard count > 0 else { return "暂无睡眠样本" }
        var text = "有效 \(count) 天"
        if let cur = sleepMean, let prev = previousSleepMean {
            let diffMin = Int(((cur - prev) / 60).rounded())
            if diffMin != 0 {
                text += " · 较上期 \(diffMin > 0 ? "+" : "")\(diffMin)分"
            }
        }
        return text
    }

    private var pressureDetail: String {
        let high = current.reportedDates(.pressureHigh).count
        let prev = previous?.feedbackDates(.pressure).count
        var parts = ["偏高 \(high) 天"]
        if let prev { parts.append("上期覆盖 \(prev) 天") }
        return parts.joined(separator: " · ")
    }

    private var workoutDetail: String {
        let days = current.workoutDates().count
        guard days > 0 else { return "无训练记录" }
        var text = "\(days) 天有训练"
        if let previous, !previous.workoutDates().isEmpty {
            let diff = Int((current.workoutMinutes() - previous.workoutMinutes()).rounded())
            text += " · 较上期 \(diff >= 0 ? "+" : "")\(diff)分"
        }
        return text
    }

    private func numericDetail(for metric: HealthMetric, unit: String, precision: Int) -> String {
        guard let cur = current.dailyMean(metric) else { return "暂无可读样本" }
        var text = "有效 \(cur.count) 天"
        if let prev = previous?.dailyMean(metric) {
            let diff = cur.mean - prev.mean
            let formatted = diff.formatted(.number.precision(.fractionLength(precision)))
            text += " · 较上期 \(diff >= 0 ? "+" : "")\(formatted) \(unit)"
        }
        return text
    }

    @ViewBuilder
    private var weightBySourceCard: some View {
        let weightGrouped = Dictionary(grouping: current.readings(.weight), by: \.sourceKey)
        let fatGrouped = Dictionary(grouping: current.readings(.bodyFat), by: \.sourceKey)
        if !weightGrouped.isEmpty || !fatGrouped.isEmpty {
            FGCard(padding: 14, cornerRadius: 18) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("体重与体脂（分来源对比）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    ForEach(weightGrouped.keys.sorted(), id: \.self) { key in
                        if let source = weightGrouped[key]?.first?.source,
                           let mean = current.dailyMean(.weight, sourceKey: key) {
                            sourceCompareRow(
                                title: "体重 · \(source)",
                                current: "\(mean.mean.formatted(.number.precision(.fractionLength(1)))) kg · \(mean.count) 天",
                                previous: previous?.dailyMean(.weight, sourceKey: key).map {
                                    "上期 \($0.mean.formatted(.number.precision(.fractionLength(1)))) kg · \($0.count) 天"
                                }
                            )
                        }
                    }

                    ForEach(fatGrouped.keys.sorted(), id: \.self) { key in
                        if let source = fatGrouped[key]?.first?.source,
                           let mean = current.dailyMean(.bodyFat, sourceKey: key) {
                            sourceCompareRow(
                                title: "体脂率 · \(source)",
                                current: "\(mean.mean.formatted(.number.precision(.fractionLength(1)))) % · \(mean.count) 天",
                                previous: previous?.dailyMean(.bodyFat, sourceKey: key).map {
                                    "上期 \($0.mean.formatted(.number.precision(.fractionLength(1)))) % · \($0.count) 天"
                                }
                            )
                        }
                    }
                }
            }
        }
    }

    private func sourceCompareRow(title: String, current: String, previous: String?) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(current)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if let previous {
                Text(previous)
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var moodSummaryCard: some View {
        let instantCount = current.feedbackDates(.mood, allDay: false).count
        let allDayCount = current.feedbackDates(.mood, allDay: true).count
        let activeDates = Array(Set(current.feedbackDates(.mood, allDay: false) + current.feedbackDates(.mood, allDay: true))).sorted(by: >)

        return FGCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("心情记录覆盖")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("即时 \(instantCount) 天 · 全天 \(allDayCount) 天")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if activeDates.isEmpty {
                    Text("本周期暂无心情记录。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(activeDates.prefix(10), id: \.self) { day in
                                Button { select(day) } label: {
                                    Text(day, format: .dateTime.month().day())
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(FGTheme.brand)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(FGTheme.brandSoft))
                                }
                                .buttonStyle(FGPressButtonStyle())
                            }
                        }
                    }
                }
            }
        }
    }
}

/// 报告底部低调的版本、首次生成与重算信息脚注。
struct ReportRevisionView: View {
    let metadata: ReportRevision?

    var body: some View {
        if let metadata {
            VStack(alignment: .leading, spacing: 4) {
                Text("规则版本 v\(metadata.version) · 首次生成 \(metadata.firstGeneratedAt.formatted(.dateTime.month().day().hour().minute()))（规则 v\(metadata.firstVersion ?? metadata.version)）")
                if metadata.wasRecomputed {
                    Text("数据变更后已重算 · 最近更新 \(metadata.generatedAt.formatted(.dateTime.month().day().hour().minute()))")
                        .foregroundStyle(FGTheme.brand)
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
            .padding(.top, 4)
        }
    }
}
#endif
