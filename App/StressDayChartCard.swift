#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

/// 仅画实际心率，不把未放行的评估换算成压力档位；大数据量自动保极值抽稀并隐藏密集圆点（ADR-0002）。
struct StressDayChartCard: View {
    @Binding var selectedDate: Date
    let journal: StressJournal
    let entries: [FeelingEntry]
    let openEvidence: (StressAssessment) -> Void
    let openDay: (Date) -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: UUID?

    private struct Reading: Identifiable {
        let sample: StressSample
        let evidence: StressAssessment
        let segment: Int
        var id: UUID { sample.id }
    }

    private var readings: [Reading] {
        let rows = journal.history.filter { calendar.isDate($0.measured, inSameDayAs: selectedDate) }
        var points = [Reading]()
        var segment = 0
        for row in rows.sorted(by: { $0.measured < $1.measured }) {
            for sample in row.samples where sample.metric == .pulse && calendar.isDate(sample.measured, inSameDayAs: selectedDate) {
                if let prior = points.last?.sample,
                   prior.source != sample.source || sample.measured.timeIntervalSince(prior.measured) > StressReplay.seconds {
                    segment += 1
                }
                points.append(Reading(sample: sample, evidence: row, segment: segment))
            }
        }
        return points
    }

    /// 高频采样日（> 28 点）按分桶保极值抽稀绘制平滑曲线，避免锯齿与过度渲染，但交互仍可精确锁定全部原始点。
    private func displayCurvePoints(_ points: [Reading]) -> [Reading] {
        guard points.count > 28 else { return points }
        var result: [Reading] = []
        let grouped = Dictionary(grouping: points, by: \.segment)
        let bucketSize = max(2, points.count / 24)
        for seg in grouped.keys.sorted() {
            guard let slice = grouped[seg], !slice.isEmpty else { continue }
            if slice.count <= 4 {
                result.append(contentsOf: slice)
                continue
            }
            var chosenIDs = Set<UUID>()
            func appendUnique(_ r: Reading) {
                if chosenIDs.insert(r.id).inserted { result.append(r) }
            }
            appendUnique(slice.first!)
            var idx = 0
            while idx < slice.count {
                let end = min(slice.count, idx + bucketSize)
                let bucket = slice[idx..<end]
                if let lo = bucket.min(by: { $0.sample.value < $1.sample.value }),
                   let hi = bucket.max(by: { $0.sample.value < $1.sample.value }) {
                    if lo.sample.measured <= hi.sample.measured {
                        appendUnique(lo)
                        appendUnique(hi)
                    } else {
                        appendUnique(hi)
                        appendUnique(lo)
                    }
                }
                idx = end
            }
            appendUnique(slice.last!)
        }
        return result.sorted { $0.sample.measured < $1.sample.measured }
    }

    private var canStepNextDay: Bool {
        calendar.startOfDay(for: selectedDate) < calendar.startOfDay(for: Date())
    }

    var body: some View {
        let points = readings
        let selected = points.first { $0.id == selection }
        let low = points.min { $0.sample.value < $1.sample.value }
        let high = points.max { $0.sample.value < $1.sample.value }
        let activeEvidence = selected?.evidence ?? points.last?.evidence
        let pressures = entries.filter {
            $0.feeling.descriptor.kind == .pressure && calendar.isDate($0.occurredAt, inSameDayAs: selectedDate)
        }.sorted { $0.occurredAt < $1.occurredAt }

        FGCard(padding: 20, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(calendar.isDateInToday(selectedDate) ? "今日心率波动" : "当日心率波动")
                        .font(.system(size: 12, weight: .medium))
                        .tracking(0.2)
                        .foregroundStyle(FGTheme.inkSecondary)
                    Spacer(minLength: 4)
                    dayStepper
                    if let activeEvidence {
                        Button { openEvidence(activeEvidence) } label: {
                            HStack(spacing: 2) {
                                Text("说明")
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9.5, weight: .semibold))
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(FGTheme.inkSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }

                if let first = points.first, let last = points.last {
                    heroHeader(selected: selected, low: low, high: high, count: points.count)
                        .padding(.top, 12)

                    detailStrip(selected: selected, low: low, high: high)
                        .padding(.top, 8)

                    pulseChart(points, first: first.sample.measured, last: last.sample.measured, low: low, high: high)
                        .padding(.top, 14)

                    Text("轻点或横拖查看任意时刻心率 · 共 \(points.count) 次测量")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkTertiary)
                        .padding(.top, 10)
                } else {
                    Text("这一天暂无心率记录")
                        .font(.footnote)
                        .foregroundStyle(FGTheme.inkSecondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, 24)
                        .background(FGRecess(cornerRadius: 14))
                        .padding(.top, 14)
                }

                if !pressures.isEmpty {
                    Rectangle()
                        .fill(FGTheme.hairline)
                        .frame(height: 0.5)
                        .padding(.vertical, 12)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            Text("自觉压力")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(FGTheme.inkTertiary)
                            ForEach(pressures) { item in
                                Button { openDay(item.occurredAt) } label: {
                                    HStack(spacing: 4) {
                                        Text(item.occurredAt, format: .dateTime.hour().minute())
                                            .foregroundStyle(FGTheme.inkSecondary)
                                        Text(item.feeling.descriptor.title)
                                            .fontWeight(.semibold)
                                            .foregroundStyle(FGTheme.color(for: item.feeling))
                                    }
                                    .font(.system(size: 11.5))
                                    .monospacedDigit()
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(FGRecess(cornerRadius: 999))
                                }
                                .buttonStyle(FGPressButtonStyle(scale: 0.96))
                            }
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
        .onChange(of: selectedDate) { _, _ in selection = nil }
    }

    private func heroHeader(selected: Reading?, low: Reading?, high: Reading?, count: Int) -> some View {
        let numberText: String = {
            if let selected {
                return "\(Int(selected.sample.value.rounded()))"
            }
            if let low, let high {
                let lo = Int(low.sample.value.rounded())
                let hi = Int(high.sample.value.rounded())
                return lo == hi ? "\(lo)" : "\(lo)–\(hi)"
            }
            return "—"
        }()

        return HStack(alignment: .bottom, spacing: 10) {
            FGHeroNumber(number: numberText, unit: "次/分", size: 32)
            Spacer(minLength: 4)
            if let selected {
                HStack(spacing: 6) {
                    Button { openEvidence(selected.evidence) } label: {
                        FGGlassPillLabel(text: "说明 ›", active: true, compact: true)
                    }
                    .buttonStyle(FGPressButtonStyle(scale: 0.94))

                    Button {
                        withAnimation(reduceMotion ? nil : FGMotion.snappy) { selection = nil }
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(FGTheme.recessFill))
                            .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("清除选点")
                }
            } else {
                VStack(alignment: .trailing, spacing: 3) {
                    Text("\(count) 次记录")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(FGTheme.feelingGreen)
                    Text("横拖探索曲线")
                        .font(.system(size: 11))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
            }
        }
        .frame(height: 54, alignment: .bottom)
    }

    private func detailStrip(selected: Reading?, low: Reading?, high: Reading?) -> some View {
        let items: [FGDeltaItem] = {
            if let selected {
                let note = selected.evidence.publishedTier == nil
                    ? selected.evidence.pulseExplanation
                    : "已记录心率"
                return [
                    FGDeltaItem(label: "", value: selected.sample.measured.formatted(.dateTime.hour().minute()), tint: FGTheme.brand),
                    FGDeltaItem(label: "", value: note, tint: FGTheme.inkSecondary)
                ]
            }
            var list: [FGDeltaItem] = []
            if let low {
                list.append(FGDeltaItem(
                    label: "最低",
                    value: "\(Int(low.sample.value.rounded()))（\(low.sample.measured.formatted(.dateTime.hour().minute()))）",
                    tint: FGTheme.feelingGreen
                ))
            }
            if let high, high.id != low?.id {
                list.append(FGDeltaItem(
                    label: "最高",
                    value: "\(Int(high.sample.value.rounded()))（\(high.sample.measured.formatted(.dateTime.hour().minute()))）",
                    tint: FGTheme.brand
                ))
            }
            return list
        }()

        return FGDeltaStrip(items: items)
            .frame(height: 18, alignment: .leading)
    }

    private func pulseChart(_ points: [Reading], first: Date, last: Date, low: Reading?, high: Reading?) -> some View {
        let curvePoints = displayCurvePoints(points)
        let isDense = points.count > 12
        let bottom = low?.sample.value ?? 0
        let top = high?.sample.value ?? bottom
        let padding = max(6, (top - bottom) * 0.28)
        let pad = max(StressReplay.seconds / 2, last.timeIntervalSince(first) * 0.08)
        let yMin = bottom - padding
        let yMax = top + padding
        let selectedPoint = points.first { $0.id == selection }
        let areaGradient = LinearGradient(
            colors: [FGTheme.brand.opacity(0.14), FGTheme.brand.opacity(0)],
            startPoint: .top,
            endPoint: .bottom
        )

        // 数据密集时仅保留极值点、最新点与当前锁定点，避免满屏密密麻麻圆点。
        let visibleDots: [Reading] = {
            if !isDense { return points }
            var list: [Reading] = []
            var seen = Set<UUID>()
            for candidate in [low, high, points.last, selectedPoint].compactMap({ $0 }) {
                if seen.insert(candidate.id).inserted { list.append(candidate) }
            }
            return list
        }()

        return Chart {
            if let selectedPoint {
                RuleMark(x: .value("选中", selectedPoint.sample.measured))
                    .foregroundStyle(FGTheme.inkTertiary)
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [2, 3]))
            }
            ForEach(curvePoints) { point in
                let sample = point.sample
                AreaMark(
                    x: .value("时间", sample.measured),
                    yStart: .value("底", yMin),
                    yEnd: .value("心率", sample.value),
                    series: .value("连续测量", point.segment)
                )
                .interpolationMethod(.monotone)
                .foregroundStyle(areaGradient)

                LineMark(
                    x: .value("时间", sample.measured),
                    y: .value("心率", sample.value),
                    series: .value("连续测量", point.segment)
                )
                .interpolationMethod(.monotone)
                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                .foregroundStyle(FGTheme.barHigh)
            }
            ForEach(visibleDots) { point in
                let sample = point.sample
                let isSelected = point.id == selection
                let isLatest = point.id == points.last?.id
                let isHigh = point.id == high?.id
                let isLow = point.id == low?.id
                let dotColor = isLatest ? FGTheme.feelingGreen : FGTheme.brand
                let dotSize: CGFloat = isSelected ? 64 : (isLatest || isHigh || isLow ? 28 : 16)
                PointMark(x: .value("时间", sample.measured), y: .value("心率", sample.value))
                    .symbolSize(dotSize)
                    .foregroundStyle(dotColor.opacity(selection == nil || isSelected ? 1 : 0.35))
                    .annotation(position: isHigh ? .top : .bottom, spacing: 3) {
                        if (isHigh || isLow) && selection == nil {
                            Text("\(Int(sample.value.rounded()))")
                                .font(.system(size: 10, weight: .semibold))
                                .monospacedDigit()
                                .foregroundStyle(isLow ? FGTheme.feelingGreen : FGTheme.inkSecondary)
                        }
                    }
            }
        }
        .chartXScale(domain: first.addingTimeInterval(-pad)...last.addingTimeInterval(pad))
        .chartYScale(domain: yMin...yMax)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) {
                AxisValueLabel(format: .dateTime.hour().minute())
                    .font(.system(size: 10))
                    .foregroundStyle(FGTheme.inkTertiary)
            }
        }
        .chartYAxis {
            AxisMarks(position: .trailing, values: .automatic(desiredCount: 3)) {
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 3]))
                    .foregroundStyle(FGTheme.hairline)
                AxisValueLabel()
                    .font(.system(size: 10))
                    .foregroundStyle(FGTheme.inkTertiary)
            }
        }
        .chartPlotStyle { $0.clipped() }
        .chartOverlay { proxy in
            TrendScrubOverlay(selection: $selection) { point, geometry in
                guard let anchor = proxy.plotFrame, geometry[anchor].contains(point),
                      let date: Date = proxy.value(atX: point.x - geometry[anchor].minX) else { return nil }
                return points.min {
                    abs($0.sample.measured.timeIntervalSince(date)) < abs($1.sample.measured.timeIntervalSince(date))
                }?.id
            }
        }
        .frame(height: 138)
    }

    private var dayStepper: some View {
        HStack(spacing: 5) {
            Button {
                if let prev = calendar.date(byAdding: .day, value: -1, to: selectedDate) {
                    withAnimation(reduceMotion ? nil : FGMotion.snappy) { selectedDate = prev }
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(FGTheme.recessFill))
                    .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
            }
            .buttonStyle(FGPressButtonStyle(scale: 0.92))
            .accessibilityLabel("前一天")

            Text(selectedDate, format: .dateTime.month().day())
                .font(.system(size: 11.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(FGTheme.brand)

            Button {
                if let next = calendar.date(byAdding: .day, value: 1, to: selectedDate) {
                    withAnimation(reduceMotion ? nil : FGMotion.snappy) { selectedDate = min(next, Date()) }
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(FGTheme.recessFill))
                    .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
            }
            .buttonStyle(FGPressButtonStyle(scale: 0.92))
            .disabled(!canStepNextDay)
            .opacity(canStepNextDay ? 1 : 0.32)
            .accessibilityLabel("后一天")
        }
    }
}
#endif
