#if os(iOS)
import SwiftUI
import FeelingJournal

/// 手工补记午睡 Sheet（ADR-0003 紧凑自适应高度 + 底部安全区保存栏）。
struct NapEditor: View {
    let save: (Date, Date) throws -> Void
    @Environment(\.dismiss) private var dismiss
    private let initialStart: Date
    private let initialEnd: Date
    @State private var start: Date
    @State private var end: Date
    @State private var failed = false

    init(date: Date, initial: Nap? = nil, save: @escaping (Date, Date) throws -> Void) {
        let latest = initial?.end ?? min(Date(), Calendar.current.startOfDay(for: date).addingTimeInterval(14 * 3600))
        let defaultStart = initial?.start ?? latest.addingTimeInterval(-20 * 60)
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
