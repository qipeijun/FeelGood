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
        let comparisons = metrics.compactMap { snapshot.report[.week]?[$0] }
        let improvedCount = comparisons.filter { $0.previous.isImprovement == true }.count

        // Card 1: 本周回顾 + 较上周 4 维记分板
        FGCard(padding: 20, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("本周回顾")
                        .font(.system(size: 12, weight: .medium))
                        .tracking(0.2)
                        .foregroundStyle(FGTheme.inkSecondary)
                    Spacer()
                    if improvedCount > 0 {
                        Text("\(improvedCount) 项好于上周")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(FGTheme.feelingGreen)
                    }
                }

                Text(model.headline)
                    .font(.system(size: 20, weight: .bold))
                    .tracking(-0.5)
                    .lineSpacing(3)
                    .foregroundStyle(FGTheme.brand)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 11)

                FGStatFooterGrid(cells: metrics.map { metric in
                    let comp = snapshot.report[.week]?[metric]
                    let valText: String = {
                        guard let comp else { return "暂无" }
                        if comp.previous.difference != nil {
                            return comp.changeText(comp.previous)
                        }
                        return FGCompactFormat.comparisonValue(comp)
                    }()
                    let tint: Color = {
                        guard let comp else { return FGTheme.inkTertiary }
                        if comp.previous.difference != nil { return comp.previous.tint }
                        return comp.current.average == nil ? FGTheme.inkTertiary : FGTheme.brand
                    }()
                    let shortTitle: String = switch metric {
                    case .sleep: "睡眠"
                    case .hrv: "心跳节奏"
                    case .highPressure: "高压天"
                    case .steps: "步数"
                    default: metric.title
                    }
                    return FGStatFooterGrid.Cell(label: shortTitle, value: valText, tint: tint)
                })
                .padding(.top, 16)

                Text("较上周变化 · 高压天仅统计本人自觉压力记录")
                    .font(.system(size: 11))
                    .foregroundStyle(FGTheme.inkTertiary)
                    .padding(.top, 10)
            }
        }

        // Card 2: 睡眠与压力对照（连续 7h 竖向参考线）
        FGCard(padding: 20, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("睡眠与压力对照")
                        .font(.system(size: 12, weight: .medium))
                        .tracking(0.2)
                        .foregroundStyle(FGTheme.inkSecondary)
                    Spacer()
                    Text("虚线为 7 小时")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkTertiary)
                }

                if model.bars.isEmpty {
                    Text("主睡眠与当日下午自评配对满 1 天后，将在此展示睡眠与压力对照。")
                        .font(.footnote)
                        .foregroundStyle(FGTheme.inkSecondary)
                        .padding(.top, 12)
                } else {
                    pairTable(model)
                        .padding(.top, 14)

                    if review.comparison != nil {
                        FGStatFooterGrid(cells: [
                            .init(label: "睡得较短", value: model.shorterGroupText, tint: FGTheme.feelingCoral),
                            .init(label: "睡得较长", value: model.longerGroupText, tint: FGTheme.brand)
                        ])
                        .padding(.top, 14)
                    }
                }
            }
        }

        weeklyRhythmMatrixSection
    }

    private func pairTable(_ model: WeeklyInsightPresentation) -> some View {
        let dateWidth: CGFloat = 34
        let durationWidth: CGFloat = 58
        let pressureWidth: CGFloat = 36
        let gap: CGFloat = 10

        return VStack(spacing: 4) {
            ForEach(model.bars) { bar in
                let feeling = bar.pair.entry.feeling
                let isHigh = feeling == .pressureHigh
                Button { select(bar.pair.day) } label: {
                    HStack(spacing: gap) {
                        Text(bar.pair.day, format: .dateTime.weekday(.abbreviated))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(FGTheme.brand)
                            .frame(width: dateWidth, alignment: .leading)

                        GeometryReader { proxy in
                            ZStack(alignment: .leading) {
                                Capsule().fill(FGTheme.hairline)
                                Capsule()
                                    .fill(isHigh ? FGTheme.barMid : FGTheme.barHigh)
                                    .frame(width: max(6, proxy.size.width * bar.normalizedRatio))
                            }
                        }
                        .frame(height: 6)

                        Text(FGCompactFormat.duration(bar.pair.mainSleep))
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.inkTertiary)
                            .frame(width: durationWidth, alignment: .trailing)

                        Text(feeling.descriptor.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(isHigh ? FGTheme.feelingCoral : FGTheme.inkSecondary)
                            .frame(width: pressureWidth, alignment: .trailing)
                    }
                    .frame(minHeight: 34)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(bar.pair.day.formatted(.dateTime.month().day()))，主睡眠 \(bar.durationText)，下午自觉压力 \(feeling.descriptor.title)")
            }
        }
        .overlay {
            GeometryReader { proxy in
                let trackWidth = max(0, proxy.size.width - dateWidth - durationWidth - pressureWidth - gap * 3)
                let x = dateWidth + gap + trackWidth * model.sevenHourMarkerRatio
                Path { path in
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: proxy.size.height))
                }
                .stroke(FGTheme.hairlineStrong, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
            .allowsHitTesting(false)
        }
    }

    private var weeklyRhythmMatrixSection: some View {
        let maxSteps = max(4000, rhythmDays.compactMap(\.steps).max() ?? 8000)

        return FGCard(padding: 18, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 11) {
                HStack {
                    Text("本周四维节律")
                        .font(.system(size: 12, weight: .medium))
                        .tracking(0.2)
                        .foregroundStyle(FGTheme.inkSecondary)
                    Spacer()
                    Text("点按日期看详情")
                        .font(.system(size: 11))
                        .foregroundStyle(FGTheme.inkTertiary)
                }

                // 表头：周一至周日
                HStack(spacing: 4) {
                    Text("维度")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkTertiary)
                        .frame(width: 32, alignment: .leading)

                    ForEach(rhythmDays) { item in
                        let paired = review.pairs.contains { calendar.isDate($0.day, inSameDayAs: item.day) }
                        let isFuture = calendar.startOfDay(for: item.day) > calendar.startOfDay(for: Date())
                        Button { select(item.day) } label: {
                            VStack(spacing: 3) {
                                Text(item.day, format: .dateTime.weekday(.abbreviated))
                                    .font(.system(size: 10))
                                    .foregroundStyle(FGTheme.inkTertiary)
                                Text("\(calendar.component(.day, from: item.day))")
                                    .font(.system(size: 12.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(isFuture ? FGTheme.inkTertiary : FGTheme.brand)
                                Circle()
                                    .fill(paired ? FGTheme.brand : Color.clear)
                                    .frame(width: 3.5, height: 3.5)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(paired ? FGTheme.pillFill : Color.clear)
                            )
                        }
                        .disabled(isFuture)
                        .buttonStyle(FGPressButtonStyle(scale: 0.94))
                    }
                }

                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)

                // 行 1：睡眠
                matrixRow(label: "睡眠") { item in
                    if let duration = item.sleepDuration {
                        let hours = duration / 3600
                        let ratio = min(1.0, max(0.2, hours / 9.5))
                        VStack(spacing: 2) {
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .fill(hours >= 7 ? FGTheme.barHigh : FGTheme.barMid)
                                .frame(width: 12, height: max(6, 22 * ratio))
                            Text("\(hours.formatted(.number.precision(.fractionLength(1))))")
                                .font(.system(size: 9, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                        .frame(height: 34, alignment: .bottom)
                    } else {
                        emptyMatrixDash.frame(height: 34)
                    }
                }

                // 行 2：自觉压力
                matrixRow(label: "压力") { item in
                    if let feeling = item.pressure {
                        Circle()
                            .fill(FGTheme.color(for: feeling))
                            .frame(width: 9.5, height: 9.5)
                            .accessibilityLabel(feeling.descriptor.title)
                    } else {
                        emptyMatrixDash
                    }
                }

                // 行 3：心情
                matrixRow(label: "心情") { item in
                    if let feeling = item.mood {
                        FGMoodGlyph(feeling: feeling)
                            .frame(width: 17, height: 17)
                            .accessibilityLabel(feeling.descriptor.title)
                    } else {
                        emptyMatrixDash
                    }
                }

                // 行 4：活动
                matrixRow(label: "活动") { item in
                    if let steps = item.steps {
                        let ratio = min(1.0, max(0, steps / maxSteps))
                        ZStack(alignment: .topTrailing) {
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .fill(ratio >= 0.8 ? FGTheme.barHigh : FGTheme.barMid)
                                .frame(width: 12, height: steps == 0 ? 1.5 : max(3, 18 * ratio))
                            if item.hasWorkout {
                                Circle()
                                    .fill(FGTheme.feelingGreen)
                                    .frame(width: 4.5, height: 4.5)
                                    .offset(x: 3, y: -2)
                            }
                        }
                        .frame(height: 20, alignment: .bottom)
                    } else if item.hasWorkout {
                        Circle()
                            .fill(FGTheme.feelingGreen)
                            .frame(width: 7, height: 7)
                            .frame(height: 20)
                    } else {
                        emptyMatrixDash.frame(height: 20)
                    }
                }
            }
        }
    }

    private func matrixRow<Cell: View>(
        label: String,
        @ViewBuilder cell: @escaping (WeeklyRhythmDay) -> Cell
    ) -> some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(FGTheme.inkSecondary)
                .frame(width: 32, alignment: .leading)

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

    private var emptyMatrixDash: some View {
        RoundedRectangle(cornerRadius: 1)
            .fill(FGTheme.inkTertiary.opacity(0.6))
            .frame(width: 7, height: 1.5)
    }
}
#endif
