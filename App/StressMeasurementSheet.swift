#if os(iOS)
import SwiftUI
import FeelingJournal

/// 主动测压弹层：紧凑自适应高度 + 底部安全区主/次操作栏（ADR-0003），完整覆盖 5 种业务状态。
struct StressMeasurementSheet: View {
    let sourceLabel: String
    let supported: Bool
    let onOpenRelaxation: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var measurement: StressMeasurement

    init(
        sourceLabel: String = "Apple Watch",
        supported: Bool = false,
        onOpenRelaxation: @escaping () -> Void
    ) {
        self.sourceLabel = sourceLabel
        self.supported = supported
        self.onOpenRelaxation = onOpenRelaxation
        _measurement = State(initialValue: StressMeasurement(source: sourceLabel, start: Date(), supported: supported))
    }

    var body: some View {
        FGSheetContainer(
            title: "主动测压",
            detentStyle: .compact,
            preventDismiss: measurement.state == .waiting,
            closeLabel: measurement.state == .waiting ? "取消测量" : "关闭",
            onClose: {
                if measurement.state == .waiting {
                    measurement.cancel()
                } else {
                    dismiss()
                }
            }
        ) {
            stateCard
        } footer: {
            footerButtons
        }
    }

    @ViewBuilder
    private var stateCard: some View {
        VStack(spacing: 12) {
            switch measurement.state {
            case .unsupported:
                Image(systemName: "applewatch.slash")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(FGTheme.inkSecondary)
                Text("当前设备暂不支持主动测压")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                    .multilineTextAlignment(.center)
                Text("主动测压需要手表在发起请求后返回可归因的新有效样本，目前仍在设备独立验证中，暂不直接驱动传感器或用旧记录顶替。")
                    .font(.system(size: 12.5))
                    .lineSpacing(3)
                    .foregroundStyle(FGTheme.inkSecondary)
                    .multilineTextAlignment(.center)

            case .waiting:
                ProgressView()
                    .controlSize(.large)
                    .padding(.vertical, 4)
                Text("等待新的有效样本")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                Text("请保持手腕静止，仅接收本次发起后的新样本，不显示虚假进度百分比。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .multilineTextAlignment(.center)

            case .success(let windowID):
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 38))
                    .foregroundStyle(FGTheme.feelingGreen)
                Text("已取得新的有效样本")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                Text("采样窗口 \(windowID.formatted(.dateTime.hour().minute())) 已同步到今日记录。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .multilineTextAlignment(.center)

            case .failed:
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(FGTheme.feelingAmber)
                Text("未取得新的有效样本")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                Text("仅读到旧样本或已超时，保留原有历史记录，未新增本次评估。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .multilineTextAlignment(.center)

            case .cancelled:
                Image(systemName: "xmark.circle")
                    .font(.system(size: 36, weight: .light))
                    .foregroundStyle(FGTheme.inkSecondary)
                Text("已主动取消本次测量")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                Text("未产生新的评估记录，晚到的旧采样也将被忽略。")
                    .font(.system(size: 12.5))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .multilineTextAlignment(.center)
            }
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .background(FGRecess(cornerRadius: 20))
    }

    @ViewBuilder
    private var footerButtons: some View {
        switch measurement.state {
        case .unsupported:
            FGSheetPrimaryButton(title: "直接放松", icon: "wind") {
                onOpenRelaxation()
            }
            FGSheetSecondaryButton(title: "返回") {
                dismiss()
            }
        case .waiting:
            FGSheetSecondaryButton(title: "取消测量", role: .destructive) {
                measurement.cancel()
            }
        case .success:
            FGSheetPrimaryButton(title: "完成") {
                dismiss()
            }
        case .failed:
            FGSheetPrimaryButton(title: "直接放松", icon: "wind") {
                onOpenRelaxation()
            }
            FGSheetSecondaryButton(title: "重试测压") {
                measurement = StressMeasurement(source: sourceLabel, start: Date(), supported: supported)
            }
        case .cancelled:
            FGSheetPrimaryButton(title: "重新测量") {
                measurement = StressMeasurement(source: sourceLabel, start: Date(), supported: supported)
            }
            FGSheetSecondaryButton(title: "返回") {
                dismiss()
            }
        }
    }
}
#endif
