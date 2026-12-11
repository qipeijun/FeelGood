#if os(iOS)
import SwiftUI
import FeelingJournal

/// 编辑式周报：先给核心观察与双对照数据盒，再以零基比例尺睡眠横条给出可溯源配对日期。
struct PressureWeekSection: View {
    let review: WeeklyPressureReview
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
                    .font(.title2.weight(.bold))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("按起床日夜间主睡眠，配对当日 12:00–18:00 前最后一次自觉压力；午睡单列不改变主睡眠口径。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 9) {
                    compareStatBox(title: "较短睡眠组", value: model.shorterGroupText, tint: FGTheme.feelingCoral)
                    compareStatBox(title: "较长睡眠组", value: model.longerGroupText, tint: FGTheme.brand)
                }
                .padding(.top, 4)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                FGTheme.surface,
                                FGTheme.surface,
                                FGTheme.feelingCoral.opacity(colorScheme == .dark ? 0.11 : 0.055)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(
                        color: colorScheme == .dark ? .clear : Color.black.opacity(0.045),
                        radius: 14, x: 0, y: 5
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(FGTheme.cardStroke, lineWidth: 0.5)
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

            // 3. 当周完整 7 天快速入口（含未成对日期）
            VStack(alignment: .leading, spacing: 8) {
                Text("本周全部日期")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                FGCard(padding: 10, cornerRadius: 18) {
                    HStack(spacing: 4) {
                        ForEach(review.days, id: \.self) { day in
                            let paired = review.pairs.contains { $0.day == day }
                            let isFuture = calendar.startOfDay(for: day) > calendar.startOfDay(for: Date())
                            Button { select(day) } label: {
                                VStack(spacing: 4) {
                                    Text(day, format: .dateTime.weekday(.abbreviated))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("\(calendar.component(.day, from: day))")
                                        .font(.system(size: 14, weight: .bold, design: .rounded))
                                        .foregroundStyle(isFuture ? .tertiary : .primary)
                                    Circle()
                                        .fill(paired ? FGTheme.brand : Color.clear)
                                        .frame(width: 5, height: 5)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 6)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(paired ? FGTheme.brandSoft : Color.clear)
                                )
                            }
                            .disabled(isFuture)
                            .buttonStyle(FGPressButtonStyle())
                        }
                    }
                }
            }
        }
    }

    private func compareStatBox(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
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
