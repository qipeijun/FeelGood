#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

/// 「趋势 → 压力与心脏」中的日内压力时间轴卡片：
/// 严格遵守 ADR-0002 顶部固定读数槽（零跳动），未放行记录隔离于底部中性原始区，绝不画上四档纵轴。
struct StressDayChartCard: View {
    @Binding var selectedDate: Date
    let journal: StressJournal
    let entries: [FeelingEntry]
    let openEvidence: (StressAssessment) -> Void
    let openDay: (Date) -> Void

    @Environment(\.calendar) private var calendar
    @State private var selectedPointID: Date?

    private var presentation: StressDayTimelinePresentation {
        StressDayTimelinePresentation.build(
            day: selectedDate,
            journal: journal,
            entries: entries,
            calendar: calendar
        )
    }

    private var selectedPoint: StressDayTimelinePresentation.Point? {
        guard let selectedPointID else { return nil }
        return presentation.allPoints.first { $0.id == selectedPointID }
    }

    private var selectedAssessment: StressAssessment? {
        guard let selectedPointID else { return nil }
        return journal.history.first { $0.id == selectedPointID }
    }

    private var canStepNextDay: Bool {
        calendar.startOfDay(for: selectedDate) < calendar.startOfDay(for: Date())
    }

    private var dayDomain: ClosedRange<Date> {
        let start = calendar.startOfDay(for: selectedDate)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86400)
        return start...end
    }

    var body: some View {
        let model = presentation
        FGCard(padding: 18, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 12) {
                // 1. 固定高度顶部日期与状态槽（ADR-0002，零跳动）
                HStack(spacing: 8) {
                    if let point = selectedPoint {
                        Image(systemName: point.badge.symbolName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FGTheme.color(for: point.badge))
                        Text("\(point.measuredAt.formatted(.dateTime.hour().minute())) · \(point.badge.title)")
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        if let row = selectedAssessment {
                            Button {
                                openEvidence(row)
                            } label: {
                                Text("看依据 ›")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(FGTheme.brand)
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 3.5)
                                    .background(Capsule().fill(FGTheme.brandSoft))
                            }
                            .buttonStyle(FGPressButtonStyle())
                        }
                        Button { selectedPointID = nil } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 16))
                                .foregroundStyle(.tertiary)
                        }
                        .accessibilityLabel("清除选中的时间点")
                    } else {
                        Text("日内压力时间轴")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        dayStepper
                    }
                }
                .frame(height: 26)

                // 2. 固定高度读数行
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let point = selectedPoint {
                        if let bpm = point.pulseBPM {
                            Text("\(Int(bpm.rounded()))")
                                .font(.system(size: 26, weight: .semibold))
                                .monospacedDigit()
                            Text("次/分")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.secondary)
                        } else {
                            Text(point.badge.title)
                                .font(.headline)
                        }
                        if let hrv = point.hrvMS {
                            Text("· HRV \(Int(hrv.rounded())) ms")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        } else {
                            Text("· HRV 未采集")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("\(model.validAssessmentCount)")
                            .font(.system(size: 26, weight: .semibold))
                            .monospacedDigit()
                        Text("次有效日间记录")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("单日时间线 ›") { openDay(selectedDate) }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FGTheme.brand)
                    }
                }
                .frame(height: 32)

                // 3. 四档纵轴图表（仅绘制 publishedTier != nil 的已放行记录；缺测留白断开不插值，支持轻点锁定选点）
                if !model.publishedPoints.isEmpty {
                    Chart(model.publishedPoints) { point in
                        let isSelected = selectedPointID == point.id
                        let dimmed = selectedPointID != nil && !isSelected
                        if let tier = point.publishedTier {
                            PointMark(
                                x: .value("时间", point.measuredAt),
                                y: .value("档位", tier.userTitle)
                            )
                            .foregroundStyle(FGTheme.color(for: tier))
                            .opacity(dimmed ? 0.3 : 1.0)
                            .symbolSize(isSelected ? 88 : 48)
                        }
                    }
                    .chartXScale(domain: dayDomain)
                    .chartYScale(domain: ["很高", "偏高", "平稳", "放松"])
                    .chartPlotStyle { $0.clipped() }
                    .chartOverlay { proxy in
                        GeometryReader { geometry in
                            Color.clear
                                .contentShape(Rectangle())
                                .gesture(
                                    SpatialTapGesture()
                                        .onEnded { value in
                                            guard let match = nearestPublishedPoint(
                                                at: value.location,
                                                proxy: proxy,
                                                geometry: geometry,
                                                points: model.publishedPoints
                                            ) else {
                                                selectedPointID = nil
                                                return
                                            }
                                            selectedPointID = (selectedPointID == match.id) ? nil : match.id
                                        }
                                )
                                .simultaneousGesture(
                                    DragGesture(minimumDistance: 12)
                                        .onChanged { value in
                                            guard abs(value.translation.width) > abs(value.translation.height) * 1.3 else { return }
                                            if let match = nearestPublishedPoint(
                                                at: value.location,
                                                proxy: proxy,
                                                geometry: geometry,
                                                points: model.publishedPoints
                                            ) {
                                                selectedPointID = match.id
                                            }
                                        }
                                )
                        }
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing) { _ in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2.5, 2.5]))
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 132)
                }

                // 4. 未放行 / 仅原始记录隔离区（绝不画上四档纵轴）
                if !model.rawOnlyPoints.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("仅原始记录（暂不出档，轻点核对依据）")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("\(model.rawOnlyPoints.count) 条")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.tertiary)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                ForEach(model.rawOnlyPoints) { point in
                                    let isSelected = selectedPointID == point.id
                                    Button {
                                        selectedPointID = (selectedPointID == point.id) ? nil : point.id
                                    } label: {
                                        HStack(spacing: 6) {
                                            Image(systemName: point.badge.symbolName)
                                                .font(.caption2.weight(.semibold))
                                                .foregroundStyle(isSelected ? FGTheme.brand : FGTheme.moodCalm)
                                            VStack(alignment: .leading, spacing: 1) {
                                                Text(point.measuredAt, format: .dateTime.hour().minute())
                                                    .font(.caption2.weight(.semibold))
                                                    .monospacedDigit()
                                                    .foregroundStyle(.primary)
                                                Text(point.pulseBPM.map { "\(Int($0.rounded())) 次/分" } ?? point.badge.shortTitle)
                                                    .font(.caption2)
                                                    .monospacedDigit()
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .fill(isSelected ? FGTheme.brandSoft : FGTheme.surfaceSubtle)
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 12, style: .continuous)
                                                .strokeBorder(isSelected ? FGTheme.brand : Color.clear, lineWidth: 1)
                                        )
                                    }
                                    .buttonStyle(FGPressButtonStyle())
                                }
                            }
                        }
                    }
                } else if model.publishedPoints.isEmpty {
                    Text("这一天暂无可读的日间生理记录；缺测与未佩戴时段保持空白，不自动判为放松。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                // 5. 当日独立本人自觉压力对照行
                if !model.subjectivePressures.isEmpty {
                    Divider().opacity(0.45)
                    HStack(spacing: 8) {
                        Text("当日自觉压力")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(model.subjectivePressures) { item in
                                    HStack(spacing: 4) {
                                        Circle()
                                            .fill(FGTheme.color(for: item.feeling))
                                            .frame(width: 6.5, height: 6.5)
                                        Text("\(item.occurredAt.formatted(.dateTime.hour().minute())) \(item.feeling.descriptor.title)")
                                            .font(.caption2.weight(.medium))
                                            .monospacedDigit()
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(FGTheme.surfaceSubtle))
                                }
                            }
                        }
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selectedPointID)
        .onChange(of: selectedDate) { _, _ in selectedPointID = nil }
    }

    private func nearestPublishedPoint(
        at location: CGPoint,
        proxy: ChartProxy,
        geometry: GeometryProxy,
        points: [StressDayTimelinePresentation.Point]
    ) -> StressDayTimelinePresentation.Point? {
        guard !points.isEmpty, let plotFrame = proxy.plotFrame else { return nil }
        let frame = geometry[plotFrame]
        guard frame.width > 0 else { return nil }
        let relX = min(max(0, location.x - frame.origin.x), frame.width)
        guard let date: Date = proxy.value(atX: relX) else { return nil }
        return points.min { abs($0.measuredAt.timeIntervalSince(date)) < abs($1.measuredAt.timeIntervalSince(date)) }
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
