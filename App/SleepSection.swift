import SwiftUI
import FeelingJournal

struct SleepSection: View {
    let day: SleepDay
    let confirm: (Nap) -> Void
    let addNap: () -> Void

    var body: some View {
        Section("睡眠") {
            LabeledContent("主睡眠", value: display(day.mainDuration))
            LabeledContent("全天已确认时长", value: display(day.totalDuration))
            if let total = day.observedNapDuration { LabeledContent("午睡计入时长", value: display(total)) }
            ForEach(day.samples) { sample in
                VStack(alignment: .leading, spacing: 4) {
                    Text(sample.phase.title)
                    HStack {
                        Text(sample.start, format: .dateTime.month().day().hour().minute())
                        Text("至")
                        Text(sample.end, format: .dateTime.month().day().hour().minute())
                    }
                    .font(.caption)
                    Text(sample.source).font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
            ForEach(day.naps) { nap in
                VStack(alignment: .leading, spacing: 4) {
                    Text("午睡 · \(display(nap.end.timeIntervalSince(nap.start)))")
                    Text(nap.source + (nap.status == .pending ? " · 待确认" : " · 已确认"))
                        .font(.caption)
                    if nap.status == .pending {
                        Button("确认这次午睡") { confirm(nap) }
                    }
                }
            }
            Button("补记午睡", action: addNap)
        }
    }

    private func display(_ duration: TimeInterval?) -> String {
        guard let duration else { return "暂无记录" }
        let minutes = Int(duration / 60)
        return "\(minutes / 60) 小时 \(minutes % 60) 分"
    }
}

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
                DatePicker("开始", selection: $start, in: ...Date())
                DatePicker("结束", selection: $end, in: ...Date())
            }
            .navigationTitle("补记午睡")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        do { try save(start, end); dismiss() } catch { failed = true }
                    }
                    .disabled(start >= end)
                }
            }
            .alert("未能保存午睡", isPresented: $failed) {
                Button("好", role: .cancel) {}
            }
        }
    }
}
