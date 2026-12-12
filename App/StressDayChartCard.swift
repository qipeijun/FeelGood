#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

/// 仅画实际心率，不把未放行的评估换算成压力档位。
struct StressDayChartCard: View {
    @Binding var selectedDate: Date
    let journal: StressJournal
    let entries: [FeelingEntry]
    let openEvidence: (StressAssessment) -> Void
    let openDay: (Date) -> Void

    @Environment(\.calendar) private var calendar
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

    private var canStepNextDay: Bool {
        calendar.startOfDay(for: selectedDate) < calendar.startOfDay(for: Date())
    }

    var body: some View {
        let points = readings
        let selected = points.first { $0.id == selection }
        let pressures = entries.filter {
            $0.feeling.descriptor.kind == .pressure && calendar.isDate($0.occurredAt, inSameDayAs: selectedDate)
        }.sorted { $0.occurredAt < $1.occurredAt }
        FGCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(calendar.isDateInToday(selectedDate) ? "今日心率波动" : "当日心率波动")
                        .font(.subheadline.weight(.semibold))
                    Spacer()
                    dayStepper
                }
                if let first = points.first, let last = points.last {
                    TrendReadout(
                        title: selected.map { $0.sample.measured.formatted(.dateTime.hour().minute().second()) }
                            ?? "\(points.count) 次记录",
                        value: selected.map { "\(Int($0.sample.value.rounded())) 次/分" }
                            ?? (points.count == 1 ? "仅一次测量" : "心率 · 次/分"),
                        date: selected?.sample.measured, openDay: openDay
                    ) { selection = nil }
                    pulseChart(points, first: first.sample.measured, last: last.sample.measured)
                    let record = selected?.evidence ?? last.evidence
                    Button { openEvidence(record) } label: {
                        HStack {
                            Text(selected == nil ? "最近一次心率记录说明" : "心率记录说明")
                            Spacer()
                            Text("详情 ›")
                        }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
                    }
                    Text(record.publishedTier == nil ? record.pulseExplanation : "查看心率记录说明")
                        .font(.caption).foregroundStyle(.secondary)
                        .lineLimit(2, reservesSpace: true)
                } else {
                    Text("这一天暂无心率记录").font(.footnote).foregroundStyle(.secondary)
                }
                if !pressures.isEmpty {
                    Divider()
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            Text("自觉压力")
                            ForEach(pressures) { item in
                                Button { openDay(item.occurredAt) } label: {
                                    Text("\(item.occurredAt.formatted(.dateTime.hour().minute())) \(item.feeling.descriptor.title)")
                                }
                            }
                        }.font(.caption)
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selection)
        .onChange(of: selectedDate) { _, _ in selection = nil }
    }

    private func pulseChart(_ points: [Reading], first: Date, last: Date) -> some View {
        let low = points.min { $0.sample.value < $1.sample.value }
        let high = points.max { $0.sample.value < $1.sample.value }
        let bottom = low?.sample.value ?? 0
        let top = high?.sample.value ?? bottom
        let padding = max(5, (top - bottom) * 0.3)
        let pad = max(StressReplay.seconds / 2, last.timeIntervalSince(first) * 0.08)
        return Chart(points) { point in
            let sample = point.sample
            LineMark(x: .value("时间", sample.measured), y: .value("心率", sample.value),
                     series: .value("连续测量", point.segment))
                .interpolationMethod(.monotone).foregroundStyle(FGTheme.brand.opacity(0.6))
            PointMark(x: .value("时间", sample.measured), y: .value("心率", sample.value))
                .symbolSize(point.id == selection ? 72 : 24)
                .foregroundStyle(FGTheme.brand.opacity(selection == nil || selection == point.id ? 1 : 0.35))
                .annotation(position: point.id == high?.id ? .top : .bottom, spacing: 2) {
                    if point.id == high?.id || point.id == low?.id {
                        let label = top == bottom ? "心率" : point.id == high?.id ? "最高" : "最低"
                        Text("\(label) \(Int(sample.value.rounded()))").font(.caption2.weight(.semibold))
                    }
                }
        }
        .chartXScale(domain: first.addingTimeInterval(-pad)...last.addingTimeInterval(pad))
        .chartYScale(domain: (bottom - padding)...(top + padding))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4)) {
                AxisValueLabel(format: .dateTime.hour().minute())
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
        .frame(height: 156)
    }

    private var dayStepper: some View {
        HStack(spacing: 6) {
            Button {
                if let prev = calendar.date(byAdding: .day, value: -1, to: selectedDate) {
                    selectedDate = prev
                }
            } label: {
                Image(systemName: "chevron.left")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(FGTheme.surfaceSubtle))
            }
            .accessibilityLabel("前一天")

            Text(selectedDate, format: .dateTime.month().day())
                .font(.caption.weight(.semibold))
                .monospacedDigit()

            Button {
                if let next = calendar.date(byAdding: .day, value: 1, to: selectedDate) {
                    selectedDate = min(next, Date())
                }
            } label: {
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(FGTheme.surfaceSubtle))
            }
            .disabled(!canStepNextDay)
            .opacity(canStepNextDay ? 1 : 0.3)
            .accessibilityLabel("后一天")
        }
    }
}
#endif
