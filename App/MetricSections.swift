#if os(iOS)
import SwiftUI
import FeelingJournal

/// 手工补记体重或体脂率 Sheet。
struct MeasurementEditor: View {
    let date: Date
    let save: (HealthReading) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var metric: HealthMetric = .weight
    @State private var value = ""
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section("指标与数值") {
                    Picker("指标", selection: $metric) {
                        ForEach([HealthMetric.weight, .bodyFat]) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        TextField("输入数值", text: $value)
                            .keyboardType(.decimalPad)
                        Text(metric.unit)
                            .foregroundStyle(.secondary)
                    }
                }
                Section("记录日期") {
                    LabeledContent("归属日期") {
                        Text(date, format: .dateTime.year().month().day())
                    }
                }
            }
            .navigationTitle("补记测量")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let reading else { return }
                        do { try save(reading); dismiss() } catch { failed = true }
                    }
                    .fontWeight(.semibold)
                    .disabled(reading == nil)
                }
            }
            .alert("测量记录未保存", isPresented: $failed) {
                Button("好", role: .cancel) {}
            }
        }
        .presentationDetents([.medium])
        .presentationCornerRadius(28)
    }

    private var reading: HealthReading? {
        guard let amount = try? Double(value, format: .number) else { return nil }
        let result = HealthReading(
            id: UUID().uuidString,
            metric: metric,
            date: date,
            value: amount,
            source: "本人记录",
            sourceKey: "feelgood-manual",
            isManual: true
        )
        return result.isValid ? result : nil
    }
}
#endif
