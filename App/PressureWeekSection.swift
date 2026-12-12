#if os(iOS)
import SwiftUI
import FeelingJournal

struct PressureWeekSection: View {
    let snapshot: ReviewAnalysis
    let select: (Date) -> Void
    @Environment(\.calendar) private var calendar

    private var review: WeeklyPressureReview { snapshot.weekReview }
    private var rhythmDays: [WeeklyRhythmDay] { snapshot.weeklyRhythm }

    var body: some View {
        let model = WeeklyInsightPresentation.build(from: review)
        let metrics: [ComparisonMetric] = [.sleep, .hrv, .highPressure, .steps]
        FGCard {
            VStack(alignment: .leading, spacing: 14) {
                Text("本周回顾").font(.headline)
                ReportMetricGrid(comparisons: metrics.compactMap { snapshot.report[.week]?[$0] })
                    .font(.caption)
                Text("高压天数来自自觉压力记录，不含自动估算。与今年比较时按高压日占比计算。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        FGCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("睡眠与压力对照").font(.headline)
                Text(model.headline).font(.subheadline.weight(.medium))
                if !model.bars.isEmpty {
                    Text("主睡眠按起床日配对当日 12:00 至 18:00 前最后一次自评，不含午睡。虚线为 7 小时。")
                        .font(.caption).foregroundStyle(.secondary)
                    pairTable(model)
                    if review.comparison != nil {
                        Divider()
                        LabeledContent("睡得较短", value: model.shorterGroupText)
                        LabeledContent("睡得较长", value: model.longerGroupText)
                    }
                }
            }
            .font(.subheadline)
        }
        weeklyRhythmMatrixSection
    }

    private func pairTable(_ model: WeeklyInsightPresentation) -> some View {
        // 四列固定两侧文本宽度，所有日期共用同一条 7 小时参考线。
        let dateWidth: CGFloat = 38
        let durationWidth: CGFloat = 76
        let pressureWidth: CGFloat = 42
        let gap: CGFloat = 6
        return VStack(spacing: 0) {
            ForEach(model.bars) { bar in
                let feeling = bar.pair.entry.feeling
                Button { select(bar.pair.day) } label: {
                    HStack(spacing: gap) {
                        Text(bar.pair.day, format: .dateTime.weekday(.abbreviated))
                            .frame(width: dateWidth, alignment: .leading)
                        GeometryReader { proxy in
                            Capsule().fill(FGTheme.surfaceSubtle)
                            Capsule().fill(FGTheme.brand.opacity(feeling == .pressureHigh ? 0.42 : 0.82))
                                .frame(width: proxy.size.width * bar.normalizedRatio)
                        }
                        .frame(height: 9)
                        Text(bar.durationText).monospacedDigit().frame(width: durationWidth, alignment: .trailing)
                        Text(feeling.descriptor.title)
                            .foregroundStyle(feeling == .pressureHigh ? FGTheme.feelingCoral : Color.secondary)
                            .frame(width: pressureWidth, alignment: .trailing)
                    }
                    .font(.caption.weight(.medium))
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(bar.pair.day.formatted(.dateTime.month().day()))，主睡眠 \(bar.durationText)，下午自觉压力 \(feeling.descriptor.title)")
            }
        }
        .overlay {
            GeometryReader { proxy in
                let width = max(0, proxy.size.width - dateWidth - durationWidth - pressureWidth - gap * 3)
                let x = dateWidth + gap + width * model.sevenHourMarkerRatio
                Path { path in
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: proxy.size.height))
                }
                .stroke(Color.primary.opacity(0.55), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .allowsHitTesting(false)
        }
    }

    private var weeklyRhythmMatrixSection: some View {
        let maxSteps = max(4000, rhythmDays.compactMap(\.steps).max() ?? 8000)
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("本周四维节律")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)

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
                                .accessibilityLabel(feeling.descriptor.title)
                        } else {
                            emptyMatrixDot
                        }
                    }

                    // 行 3：心情
                    matrixRow(label: "心情", tint: FGTheme.feelingGreen) { item in
                        if let feeling = item.mood {
                            FGMoodGlyph(feeling: feeling).frame(width: 18, height: 18)
                                .accessibilityLabel(feeling.descriptor.title)
                        } else {
                            emptyMatrixDot
                        }
                    }

                    // 行 4：活动（步数比例 + 训练标识）
                    matrixRow(label: "活动", tint: FGTheme.feelingGreen) { item in
                        if let steps = item.steps {
                            let ratio = min(1.0, max(0, steps / maxSteps))
                            ZStack(alignment: .topTrailing) {
                                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                    .fill(FGTheme.feelingGreen.opacity(0.82))
                                    .frame(width: 14, height: steps == 0 ? 1 : max(2, 18 * ratio))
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

}
#endif
