#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

/// Apple Health 风格四段睡眠阶段图（深睡 / 核心 / REM / 清醒）与分期统计。
struct SleepStagesChartView: View {
    let summary: SleepStageSummary

    private var stageRows: [(label: String, duration: TimeInterval, color: Color)] {
        [
            ("深睡", summary.deep, FGTheme.sleepDeep),
            ("核心", summary.core, FGTheme.sleepCore),
            ("REM", summary.rem, FGTheme.sleepREM),
            ("清醒", summary.awake, FGTheme.sleepAwake)
        ]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Chart(summary.samples) { sample in
                RectangleMark(
                    xStart: .value("开始", sample.start),
                    xEnd: .value("结束", sample.end),
                    y: .value("阶段", laneTitle(for: sample.phase)),
                    height: .fixed(14)
                )
                .foregroundStyle(FGTheme.color(for: sample.phase))
                .cornerRadius(4)
                .accessibilityLabel(laneTitle(for: sample.phase))
                .accessibilityValue(
                    "\(sample.start.formatted(.dateTime.hour().minute())) 至 \(sample.end.formatted(.dateTime.hour().minute()))，\(DurationFormat.text(sample.end.timeIntervalSince(sample.start)))"
                )
            }
            .chartYScale(domain: ["清醒", "REM", "核心", "深睡"])
            .chartXScale(domain: summary.start...summary.end)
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

    private func laneTitle(for phase: SleepPhase) -> String {
        switch phase {
        case .awake: "清醒"
        case .rem: "REM"
        case .core, .asleep, .inBed: "核心"
        case .deep: "深睡"
        }
    }
}

/// 手工补记午睡 Sheet。
struct NapEditor: View {
    let save: (Date, Date) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var start: Date
    @State private var end: Date
    @State private var failed = false

    init(date: Date, save: @escaping (Date, Date) throws -> Void) {
        let latest = min(Date(), Calendar.current.startOfDay(for: date).addingTimeInterval(14 * 3600))
        _start = State(initialValue: latest.addingTimeInterval(-20 * 60))
        _end = State(initialValue: latest)
        self.save = save
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("午睡时段") {
                    DatePicker("开始时间", selection: $start, in: ...Date())
                    DatePicker("结束时间", selection: $end, in: ...Date())
                }
                if end > start {
                    Section {
                        LabeledContent("本次计入时长", value: DurationFormat.text(end.timeIntervalSince(start)))
                    }
                }
            }
            .navigationTitle("补记午睡")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        do { try save(start, end); dismiss() } catch { failed = true }
                    }
                    .fontWeight(.semibold)
                    .disabled(start >= end)
                }
            }
            .alert("未能保存午睡", isPresented: $failed) {
                Button("好", role: .cancel) {}
            }
        }
        .presentationDetents([.medium])
        .presentationCornerRadius(28)
    }
}
#endif
