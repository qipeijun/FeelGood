#if os(iOS)
import SwiftUI
import FeelingJournal

/// 编辑式周报：先给核心观察与双对照数据盒，再以零基比例尺睡眠横条给出可溯源配对日期。
struct PressureWeekSection: View {
    let review: WeeklyPressureReview
    let rhythmDays: [WeeklyRhythmDay]
    let revision: ReportRevision?
    let select: (Date) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.calendar) private var calendar

    private var presentation: WeeklyInsightPresentation {
        WeeklyInsightPresentation.build(from: review)
    }

    private var weekRangeTitle: String {
        guard let first = review.days.first, let last = review.days.last else { return "本周回顾" }
        return "本周回顾 · \(first.formatted(.dateTime.month().day()))–\(last.formatted(.dateTime.month().day()))"
    }

    var body: some View {
        let model = presentation
        VStack(alignment: .leading, spacing: 14) {
            // 1. 编辑级洞察主卡
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(weekRangeTitle)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FGTheme.brand)
                    Spacer()
                    if revision?.wasRecomputed == true {
                        SemanticBadge(text: "已随更正重算", tint: FGTheme.brand, isEmphasized: true)
                    } else {
                        Text("\(review.pairs.count)/\(review.days.count) 天配对")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                Text(model.headline)
                    .font(.system(size: 21, weight: .semibold))
                    .tracking(-0.3)
                    .foregroundStyle(.primary)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)

                Text("按起床日夜间主睡眠，配对当日 12:00–18:00 前最后一次自觉压力；午睡单列不改变主睡眠口径。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 10) {
                    compareStatBox(title: "较短睡眠组", value: model.shorterGroupText, tint: FGTheme.feelingCoral)
                    compareStatBox(title: "较长睡眠组", value: model.longerGroupText, tint: FGTheme.brand)
                }
                .padding(.top, 4)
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
                                FGTheme.feelingCoral.opacity(colorScheme == .dark ? 0.12 : 0.055)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(
                        color: colorScheme == .dark ? .clear : Color.black.opacity(0.038),
                        radius: 14, x: 0, y: 6
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [FGTheme.cardTopHighlight, FGTheme.cardStroke],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.75
                    )
            )

            // 2. 零基比例尺配对依据清单
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("配对依据（点按查看当日原话）")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("参考竖线 7h")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 4)

                FGCard(padding: 0, cornerRadius: 20) {
                    if model.bars.isEmpty {
                        VStack(spacing: 6) {
                            Text("本周缺少同时含主睡眠与下午压力的日期")
                                .font(.subheadline.weight(.medium))
                            Text("仍可点下方日期直接翻查单日时间线。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity)
                    } else {
                        VStack(spacing: 0) {
                            ForEach(Array(model.bars.enumerated()), id: \.element.id) { idx, bar in
                                pairBarRow(bar, markerRatio: model.sevenHourMarkerRatio)
                                if idx < model.bars.count - 1 {
                                    Divider().padding(.leading, 14)
                                }
                            }
                        }
                    }
                }
            }

            // 3. 本周 7 天四维节律矩阵（睡眠 / 压力 / 心情 / 活动，点按任意列看当日时间线）
            weeklyRhythmMatrixSection
        }
    }

    private var weeklyRhythmMatrixSection: some View {
        let maxSteps = max(4000, rhythmDays.compactMap(\.steps).max() ?? 8000)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("本周四维节律")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("点按日期看单日")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 4)

            FGCard(padding: 12, cornerRadius: 20) {
                VStack(spacing: 10) {
                    // 表头：周一至周日 + 配对指示点
                    HStack(spacing: 4) {
                        Text("维度")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .frame(width: 34, alignment: .leading)

                        ForEach(rhythmDays) { item in
                            let paired = review.pairs.contains { calendar.isDate($0.day, inSameDayAs: item.day) }
                            let isFuture = calendar.startOfDay(for: item.day) > calendar.startOfDay(for: Date())
                            Button { select(item.day) } label: {
                                VStack(spacing: 3) {
                                    Text(item.day, format: .dateTime.weekday(.abbreviated))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("\(calendar.component(.day, from: item.day))")
                                        .font(.system(size: 13, weight: .semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(isFuture ? Color.secondary.opacity(0.4) : Color.primary)
                                    Circle()
                                        .fill(paired ? FGTheme.brand : Color.clear)
                                        .frame(width: 4, height: 4)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(paired ? FGTheme.brandSoft : Color.clear)
                                )
                            }
                            .disabled(isFuture)
                            .buttonStyle(FGPressButtonStyle())
                        }
                    }

                    Divider().opacity(0.5)

                    // 行 1：睡眠
                    matrixRow(label: "睡眠", tint: FGTheme.sleepCore) { item in
                        if let duration = item.sleepDuration {
                            let hours = duration / 3600
                            let ratio = min(1.0, max(0.2, hours / 9.5))
                            VStack(spacing: 2) {
                                RoundedRectangle(cornerRadius: 4, style: .continuous)
                                    .fill(FGTheme.sleepCore.opacity(0.85))
                                    .frame(width: 14, height: max(6, 22 * ratio))
                                Text("\(hours.formatted(.number.precision(.fractionLength(1))))")
                                    .font(.system(size: 9, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            .frame(height: 34, alignment: .bottom)
                        } else {
                            emptyMatrixDot
                                .frame(height: 34)
                        }
                    }

                    // 行 2：自觉压力
                    matrixRow(label: "压力", tint: FGTheme.feelingCoral) { item in
                        if let feeling = item.pressure {
                            Circle()
                                .fill(FGTheme.color(for: feeling))
                                .frame(width: 11, height: 11)
                        } else {
                            emptyMatrixDot
                        }
                    }

                    // 行 3：心情
                    matrixRow(label: "心情", tint: FGTheme.feelingGreen) { item in
                        if let feeling = item.mood {
                            Circle()
                                .fill(FGTheme.color(for: feeling))
                                .frame(width: 11, height: 11)
                        } else {
                            emptyMatrixDot
                        }
                    }

                    // 行 4：活动（步数比例 + 训练标识）
                    matrixRow(label: "活动", tint: FGTheme.feelingGreen) { item in
                        if let steps = item.steps {
                            let ratio = min(1.0, max(0.22, steps / maxSteps))
                            ZStack(alignment: .topTrailing) {
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .fill(FGTheme.feelingGreen.opacity(0.82))
                                    .frame(width: 14, height: max(5, 18 * ratio))
                                if item.hasWorkout {
                                    Circle()
                                        .fill(FGTheme.brand)
                                        .frame(width: 5, height: 5)
                                        .offset(x: 3, y: -2)
                                }
                            }
                            .frame(height: 20, alignment: .bottom)
                        } else if item.hasWorkout {
                            Circle()
                                .fill(FGTheme.brand)
                                .frame(width: 8, height: 8)
                                .frame(height: 20)
                        } else {
                            emptyMatrixDot
                                .frame(height: 20)
                        }
                    }
                }
            }
        }
    }

    private func matrixRow<Cell: View>(
        label: String,
        tint: Color,
        @ViewBuilder cell: @escaping (WeeklyRhythmDay) -> Cell
    ) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 34, alignment: .leading)

            ForEach(rhythmDays) { item in
                let isFuture = calendar.startOfDay(for: item.day) > calendar.startOfDay(for: Date())
                Button { select(item.day) } label: {
                    cell(item)
                        .frame(maxWidth: .infinity)
                }
                .disabled(isFuture)
                .buttonStyle(.plain)
            }
        }
    }

    private var emptyMatrixDot: some View {
        Circle()
            .strokeBorder(Color.secondary.opacity(0.32), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
            .frame(width: 9, height: 9)
    }

    private func compareStatBox(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 19, weight: .semibold))
                .tracking(-0.4)
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(FGTheme.surfaceSubtle))
    }

    private func pairBarRow(_ bar: WeeklyInsightPresentation.PairBar, markerRatio: Double) -> some View {
        let feeling = bar.pair.entry.feeling
        let tint = FGTheme.color(for: feeling)
        return Button { select(bar.pair.day) } label: {
            HStack(spacing: 10) {
                Text(bar.pair.day, format: .dateTime.weekday(.abbreviated))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .frame(width: 38, alignment: .leading)

                GeometryReader { proxy in
                    let width = proxy.size.width
                    ZStack(alignment: .leading) {
                        Capsule().fill(FGTheme.surfaceSubtle)
                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [FGTheme.brand, FGTheme.brand.opacity(0.75)],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(8, width * bar.normalizedRatio))
                        Rectangle()
                            .fill(Color.secondary.opacity(0.4))
                            .frame(width: 1)
                            .offset(x: width * markerRatio)
                    }
                }
                .frame(height: 9)

                Text(bar.durationText)
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.primary)
                    .frame(width: 68, alignment: .trailing)

                SemanticBadge(text: feeling.descriptor.title, tint: tint, isEmphasized: true)
                    .frame(width: 48)

                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 13)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(bar.pair.day.formatted(.dateTime.month().day().weekday()))，主睡眠 \(bar.durationText)，下午自觉压力 \(feeling.descriptor.title)")
    }
}
#endif
