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
        VStack(alignment: .leading, spacing: 14) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                metricCard(
                    title: "全天睡眠",
                    tint: FGTheme.sleepCore,
                    value: DurationFormat.text(sleepMean),
                    delta: sleepDeltaBadge,
                    detail: sleepCoverageDetail
                )

                metricCard(
                    title: "步数均值",
                    tint: FGTheme.feelingGreen,
                    value: current.dailyMean(.steps).map { "\(Int($0.mean.rounded()).formatted()) 步" } ?? "暂无记录",
                    delta: numericDeltaBadge(for: .steps, unit: "步", precision: 0),
                    detail: coverageDetail(for: .steps)
                )

                metricCard(
                    title: "自觉压力",
                    tint: FGTheme.feelingCoral,
                    value: "\(current.feedbackDates(.pressure).count)/\(current.days.count) 天",
                    delta: nil,
                    detail: pressureDetail
                )

                metricCard(
                    title: "训练时长",
                    tint: FGTheme.brand,
                    value: current.workoutDates().isEmpty ? "暂无记录" : DurationFormat.text(current.workoutMinutes() * 60),
                    delta: workoutDeltaBadge,
                    detail: workoutCoverageDetail
                )

                metricCard(
                    title: "HRV · SDNN",
                    tint: FGTheme.cardiacRose,
                    value: current.dailyMean(.hrv).map { "\($0.mean.formatted(.number.precision(.fractionLength(0...1)))) ms" } ?? "暂无记录",
                    delta: numericDeltaBadge(for: .hrv, unit: "ms", precision: 1),
                    detail: coverageDetail(for: .hrv)
                )

                metricCard(
                    title: "静息心率",
                    tint: FGTheme.cardiacRose,
                    value: current.dailyMean(.restingHeartRate).map { "\($0.mean.formatted(.number.precision(.fractionLength(0...1)))) 次/分" } ?? "暂无记录",
                    delta: numericDeltaBadge(for: .restingHeartRate, unit: "次/分", precision: 1),
                    detail: coverageDetail(for: .restingHeartRate)
                )
            }

            weightBySourceCard
            moodSummaryCard
        }
    }

    private func metricCard(
        title: String,
        tint: Color,
        value: String,
        delta: (text: String, positive: Bool)?,
        detail: String
    ) -> some View {
        FGCard(padding: 16, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 7) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(value)
                    .font(.system(size: 21, weight: .semibold))
                    .tracking(-0.4)
                    .monospacedDigit()
                    .minimumScaleFactor(0.78)
                    .lineLimit(1)
                if let delta {
                    SemanticBadge(
                        text: delta.text,
                        tint: delta.positive ? FGTheme.feelingGreen : FGTheme.feelingAmber,
                        isEmphasized: true
                    )
                }
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            .frame(minHeight: 92, alignment: .topLeading)
        }
    }

    private var sleepCoverageDetail: String {
        let count = current.sleepDurations().count
        return count > 0 ? "有效 \(count) 天" : "暂无睡眠样本"
    }

    private var sleepDeltaBadge: (text: String, positive: Bool)? {
        guard let cur = sleepMean, let prev = previousSleepMean else { return nil }
        let diffMin = Int(((cur - prev) / 60).rounded())
        guard diffMin != 0 else { return ("较上期持平", true) }
        return ("较上期 \(diffMin > 0 ? "+" : "")\(diffMin)分", diffMin > 0)
    }

    private var pressureDetail: String {
        let high = current.reportedDates(.pressureHigh).count
        let prev = previous?.feedbackDates(.pressure).count
        var parts = ["偏高 \(high) 天"]
        if let prev { parts.append("上期 \(prev) 天") }
        return parts.joined(separator: " · ")
    }

    private var workoutCoverageDetail: String {
        let days = current.workoutDates().count
        return days > 0 ? "\(days) 天有训练" : "无训练记录"
    }

    private var workoutDeltaBadge: (text: String, positive: Bool)? {
        guard !current.workoutDates().isEmpty, let previous, !previous.workoutDates().isEmpty else { return nil }
        let diff = Int((current.workoutMinutes() - previous.workoutMinutes()).rounded())
        return ("较上期 \(diff >= 0 ? "+" : "")\(diff)分", diff >= 0)
    }

    private func coverageDetail(for metric: HealthMetric) -> String {
        guard let cur = current.dailyMean(metric) else { return "暂无可读样本" }
        return "有效 \(cur.count) 天"
    }

    private func numericDeltaBadge(for metric: HealthMetric, unit: String, precision: Int) -> (text: String, positive: Bool)? {
        guard let cur = current.dailyMean(metric), let prev = previous?.dailyMean(metric) else { return nil }
        let diff = cur.mean - prev.mean
        let formatted = diff.formatted(.number.precision(.fractionLength(precision)))
        let positive = metric == .restingHeartRate ? diff <= 0 : diff >= 0
        return ("较上期 \(diff >= 0 ? "+" : "")\(formatted) \(unit)", positive)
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

/// 报告底部极简可展开修订胶囊：常态静谧收起为一行微标，点按展开完整规则版本与重算时间。
struct ReportRevisionView: View {
    let metadata: ReportRevision?
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if let metadata {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                        expanded.toggle()
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: metadata.wasRecomputed ? "arrow.triangle.2.circlepath" : "checkmark.seal")
                            .font(.caption2)
                            .foregroundStyle(metadata.wasRecomputed ? FGTheme.brand : Color.secondary)
                        Text(metadata.wasRecomputed
                             ? "数据更新后已重算 · \(metadata.generatedAt.formatted(.dateTime.month().day().hour().minute()))"
                             : "报告规则 v\(metadata.version) · \(metadata.firstGeneratedAt.formatted(.dateTime.month().day().hour().minute()))")
                            .font(.caption2)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.tertiary)
                            .rotationEffect(.degrees(expanded ? 180 : 0))
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(FGTheme.surfaceSubtle))
                }
                .buttonStyle(.plain)

                if expanded {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("首次生成：\(metadata.firstGeneratedAt.formatted(.dateTime.year().month().day().hour().minute()))（规则 v\(metadata.firstVersion ?? metadata.version)）")
                        if metadata.wasRecomputed {
                            Text("最近重算：\(metadata.generatedAt.formatted(.dateTime.year().month().day().hour().minute()))（规则 v\(metadata.version)）")
                        }
                    }
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.top, 2)
                    .transition(.opacity)
                }
            }
            .padding(.top, 6)
        }
    }
}
#endif
