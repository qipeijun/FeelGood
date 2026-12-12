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
                FGSegmentedControl(
                    items: [HealthMetric.weight, .bodyFat],
                    selection: $metric,
                    title: \.title
                )

                VStack(spacing: 0) {
                    VStack(spacing: 10) {
                        Text("手工补记一条\(metric.title)（不会覆盖其他来源记录）")
                            .font(.system(size: 11.5))
                            .foregroundStyle(FGTheme.inkTertiary)
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            TextField("0.0", text: $value)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.center)
                                .font(.system(size: 34, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(FGTheme.brand)
                                .frame(width: 112)
                                .padding(.bottom, 4)
                                .overlay(alignment: .bottom) {
                                    Rectangle().fill(FGTheme.inkSecondary).frame(height: 1)
                                }
                            Text(metric.unit)
                                .font(.system(size: 14, weight: .medium))
                                .foregroundStyle(FGTheme.inkSecondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 18)

                    Rectangle().fill(FGTheme.hairline).frame(height: 0.5).padding(.leading, 16)

                    HStack {
                        Text("归属日期")
                            .font(.system(size: 13.5))
                            .foregroundStyle(FGTheme.inkSecondary)
                        Spacer()
                        Text(date, format: .dateTime.year().month().day())
                            .font(.system(size: 13.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.brand)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 13)
                }
                .background(FGRecess(cornerRadius: 16))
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
