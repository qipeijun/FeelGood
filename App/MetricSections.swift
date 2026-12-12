#if os(iOS)
import SwiftUI
import FeelingJournal

/// 手工补记体重或体脂率 Sheet（ADR-0003 紧凑自适应高度 + 底部安全区保存栏）。
struct MeasurementEditor: View {
    let date: Date
    let save: (HealthReading) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var metric: HealthMetric = .weight
    @State private var value = ""
    @State private var failed = false

    var body: some View {
        FGSheetContainer(
            title: "补记测量",
            detentStyle: .compact,
            preventDismiss: !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        ) {
            VStack(alignment: .leading, spacing: 14) {
                Picker("指标", selection: $metric) {
                    ForEach([HealthMetric.weight, .bodyFat]) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                FGCard(padding: 0, cornerRadius: 20) {
                    VStack(spacing: 0) {
                        HStack(spacing: 10) {
                            TextField("输入\(metric.title)数值", text: $value)
                                .keyboardType(.decimalPad)
                                .font(.title3.weight(.semibold))
                                .monospacedDigit()
                            Text(metric.unit)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 14)

                        Divider().opacity(0.45).padding(.leading, 16)

                        HStack {
                            Text("归属日期")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text(date, format: .dateTime.year().month().day())
                                .font(.subheadline.weight(.semibold))
                                .monospacedDigit()
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 13)
                    }
                }
            }
        } footer: {
            FGSheetPrimaryButton(
                title: reading == nil ? "输入有效数值后保存" : "保存\(metric.title)",
                isDisabled: reading == nil
            ) {
                guard let reading else { return }
                do { try save(reading); dismiss() } catch { failed = true }
            }
        }
        .alert("测量记录未保存", isPresented: $failed) {
            Button("好", role: .cancel) {}
        }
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
