#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

/// Apple Health 风格四段睡眠阶段图（深睡 / 核心 / REM / 清醒），支持轻点/横划查看具体时段。
struct SleepStagesChartView: View {
    let summary: SleepStageSummary
    @State private var selectedSampleID: UUID?

    private var stageRows: [(label: String, duration: TimeInterval, color: Color)] {
        [
            ("深睡", summary.deep, FGTheme.sleepDeep),
            ("核心", summary.core, FGTheme.sleepCore),
            ("REM", summary.rem, FGTheme.sleepREM),
            ("清醒", summary.awake, FGTheme.sleepAwake)
        ]
    }

    private var selectedSample: SleepSample? {
        guard let selectedSampleID else { return nil }
        return summary.samples.first { $0.id == selectedSampleID }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if let sample = selectedSample {
                    Circle()
                        .fill(FGTheme.color(for: sample.phase))
                        .frame(width: 7, height: 7)
                    Text("\(laneTitle(for: sample.phase)) · \(sample.start.formatted(.dateTime.hour().minute()))–\(sample.end.formatted(.dateTime.hour().minute()))")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(DurationFormat.text(sample.end.timeIntervalSince(sample.start)))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(FGTheme.color(for: sample.phase))
                    Spacer()
                    Button { selectedSampleID = nil } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 14))
                            .foregroundStyle(.tertiary)
                    }
                    .accessibilityLabel("清除选中的睡眠时段")
                } else {
                    Text("轻点或横划查看分期时段")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Spacer()
                }
            }
            .frame(height: 20)

            Chart(summary.samples) { sample in
                let isSelected = selectedSampleID == sample.id
                let dimmed = selectedSampleID != nil && !isSelected
                RectangleMark(
                    xStart: .value("开始", sample.start),
                    xEnd: .value("结束", sample.end),
                    y: .value("阶段", laneTitle(for: sample.phase)),
                    height: .fixed(isSelected ? 17 : 14)
                )
                .foregroundStyle(FGTheme.color(for: sample.phase))
                .opacity(dimmed ? 0.30 : 1.0)
                .cornerRadius(4)
                .accessibilityLabel(laneTitle(for: sample.phase))
                .accessibilityValue(
                    "\(sample.start.formatted(.dateTime.hour().minute())) 至 \(sample.end.formatted(.dateTime.hour().minute()))，\(DurationFormat.text(sample.end.timeIntervalSince(sample.start)))"
                )
            }
            .chartYScale(domain: ["清醒", "REM", "核心", "深睡"])
            .chartXScale(domain: summary.start...summary.end)
            .chartPlotStyle { $0.clipped() }
            .chartOverlay { proxy in
                GeometryReader { geometry in
                    Color.clear
                        .contentShape(Rectangle())
                        .gesture(
                            SpatialTapGesture()
                                .onEnded { value in
                                    guard let match = resolveSample(at: value.location, proxy: proxy, geometry: geometry) else {
                                        selectedSampleID = nil
                                        return
                                    }
                                    selectedSampleID = (selectedSampleID == match.id) ? nil : match.id
                                }
                        )
                        .simultaneousGesture(
                            DragGesture(minimumDistance: 12)
                                .onChanged { value in
                                    guard abs(value.translation.width) > abs(value.translation.height) * 1.3 else { return }
                                    if let match = resolveSample(at: value.location, proxy: proxy, geometry: geometry) {
                                        selectedSampleID = match.id
                                    }
                                }
                        )
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                    AxisValueLabel(format: .dateTime.hour().minute())
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading) { _ in
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2, 2]))
                    AxisValueLabel()
                }
            }
            .frame(height: 118)
            .sensoryFeedback(.selection, trigger: selectedSampleID)

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 6) {
                ForEach(stageRows, id: \.label) { row in
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                            .fill(row.color)
                            .frame(width: 8, height: 8)
                        Text(row.label)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(DurationFormat.text(row.duration))
                            .font(.caption.weight(.semibold))
                            .monospacedDigit()
                    }
                }
            }
        }
    }

    private func resolveSample(at location: CGPoint, proxy: ChartProxy, geometry: GeometryProxy) -> SleepSample? {
        guard !summary.samples.isEmpty, let plotFrame = proxy.plotFrame else { return nil }
        let frame = geometry[plotFrame]
        guard frame.width > 0 else { return nil }
        let relX = min(max(0, location.x - frame.origin.x), frame.width)
        guard let date: Date = proxy.value(atX: relX) else { return nil }
        if let containing = summary.samples.first(where: { $0.start <= date && date <= $0.end }) {
            return containing
        }
        return summary.samples.min { lhs, rhs in
            let lMid = lhs.start.addingTimeInterval(lhs.end.timeIntervalSince(lhs.start) / 2)
            let rMid = rhs.start.addingTimeInterval(rhs.end.timeIntervalSince(rhs.start) / 2)
            return abs(lMid.timeIntervalSince(date)) < abs(rMid.timeIntervalSince(date))
        }
    }

    private func laneTitle(for phase: SleepPhase) -> String {
        switch phase {
        case .awake: return "清醒"
        case .rem: return "REM"
        case .core, .asleep, .inBed: return "核心"
        case .deep: return "深睡"
        }
    }
}

/// 手工补记午睡 Sheet（ADR-0003 紧凑自适应高度 + 底部安全区保存栏）。
struct NapEditor: View {
    let save: (Date, Date) throws -> Void
    @Environment(\.dismiss) private var dismiss
    private let initialStart: Date
    private let initialEnd: Date
    @State private var start: Date
    @State private var end: Date
    @State private var failed = false

    init(date: Date, save: @escaping (Date, Date) throws -> Void) {
        let latest = min(Date(), Calendar.current.startOfDay(for: date).addingTimeInterval(14 * 3600))
        let defaultStart = latest.addingTimeInterval(-20 * 60)
        self.initialStart = defaultStart
        self.initialEnd = latest
        _start = State(initialValue: defaultStart)
        _end = State(initialValue: latest)
        self.save = save
    }

    private var hasUnsavedChanges: Bool {
        abs(start.timeIntervalSince(initialStart)) >= 60 || abs(end.timeIntervalSince(initialEnd)) >= 60
    }

    var body: some View {
        FGSheetContainer(title: "补记午睡", detentStyle: .compact, preventDismiss: hasUnsavedChanges) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(spacing: 0) {
                    DatePicker("开始时间", selection: $start, in: ...Date())
                        .font(.system(size: 14, weight: .medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                    Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 16)
                    DatePicker("结束时间", selection: $end, in: ...Date())
                        .font(.system(size: 14, weight: .medium))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                }
                .background(FGRecess(cornerRadius: 16))

                HStack {
                    Text("本次计入全天睡眠")
                        .font(.system(size: 13.5))
                        .foregroundStyle(FGTheme.inkSecondary)
                    Spacer()
                    if end > start {
                        Text(DurationFormat.text(end.timeIntervalSince(start)))
                            .font(.system(size: 14, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.brand)
                    } else {
                        Text("结束须晚于开始")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(FGTheme.feelingAmber)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
                .background(FGRecess(cornerRadius: 14))
            }
        } footer: {
            FGSheetPrimaryButton(title: "保存午睡", isDisabled: start >= end) {
                do { try save(start, end); dismiss() } catch { failed = true }
            }
        }
        .alert("未能保存午睡", isPresented: $failed) {
            Button("好", role: .cancel) {}
        }
    }
}
#endif
