#if os(iOS)
import SwiftUI
import UIKit
import UserNotifications
import FeelingJournal

/// 提醒与两周校准设置弹层（ADR-0003 温润卡片风 + 底部安全区栏）：如实反映系统通知权限与高压提醒观察状态。
struct StressSettingsSheet: View {
    let calibration: StressCalibration?
    let onOpenCalibration: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined

    private var calibrationPresentation: CalibrationPresentation {
        CalibrationPresentation.build(calibration: calibration, now: Date(), calendar: calendar)
    }

    var body: some View {
        FGSheetContainer(title: "压力与提醒设置", detentStyle: .comfortable) {
            VStack(alignment: .leading, spacing: 14) {
                sectionHeader("通知与提醒")

                FGCard(padding: 0, cornerRadius: 22) {
                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            Image(systemName: notificationAuthorized ? "bell.badge.fill" : "bell.slash.fill")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(notificationAuthorized ? FGTheme.feelingGreen : FGTheme.feelingAmber)
                                .frame(width: 34, height: 34)
                                .background(
                                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                                        .fill((notificationAuthorized ? FGTheme.feelingGreen : FGTheme.feelingAmber).opacity(0.13))
                                )

                            VStack(alignment: .leading, spacing: 2) {
                                Text("系统通知权限")
                                    .font(.subheadline.weight(.semibold))
                                Text(notificationStatusText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if !notificationAuthorized {
                                Button("前往设置") {
                                    if let url = URL(string: UIApplication.openSettingsURLString) {
                                        UIApplication.shared.open(url)
                                    }
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FGTheme.brand)
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(FGTheme.brandSoft))
                            }
                        }
                        .padding(16)

                        Divider().opacity(0.45).padding(.leading, 16)

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text("高压自动提醒")
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                SemanticBadge(text: "观察中 · 暂未开放", tint: FGTheme.moodCalm, isEmphasized: true)
                            }
                            Text("正式高压提醒须在分设备独立验证延迟、误打扰与耗电后才开放；目前系统不会推送高压通知，但不影响查看记录、快记与随时放松。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(16)
                    }
                }

                sectionHeader("自愿校准实验")

                Button {
                    dismiss()
                    onOpenCalibration()
                } label: {
                    FGCard(padding: 16, cornerRadius: 22) {
                        HStack(spacing: 12) {
                            Image(systemName: "slider.horizontal.3")
                                .font(.system(size: 16, weight: .semibold))
                                .foregroundStyle(FGTheme.brand)
                                .frame(width: 34, height: 34)
                                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(FGTheme.brandSoft))

                            VStack(alignment: .leading, spacing: 3) {
                                Text("两周校准")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(calibrationSummaryText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
                .buttonStyle(FGPressButtonStyle())

                Text("两周校准完全自愿，独立于日常压力报告与既有周报，可随时提前退出。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        } footer: {
            FGSheetPrimaryButton(title: "完成") {
                dismiss()
            }
        }
        .task {
            notificationStatus = await withCheckedContinuation { continuation in
                UNUserNotificationCenter.current().getNotificationSettings { settings in
                    continuation.resume(returning: settings.authorizationStatus)
                }
            }
        }
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 4)
    }

    private var notificationAuthorized: Bool {
        notificationStatus == .authorized || notificationStatus == .provisional || notificationStatus == .ephemeral
    }

    private var notificationStatusText: String {
        switch notificationStatus {
        case .authorized: "已授权通知"
        case .provisional: "临时静默通知已开启"
        case .denied: "未开启系统通知（不影响记录查看与自主放松）"
        case .notDetermined: "尚未请求系统通知权限"
        case .ephemeral: "临时通知已授权"
        @unknown default: "权限状态未知"
        }
    }

    private var calibrationSummaryText: String {
        calibrationPresentation.shortStatusSubtitle
    }
}
#endif
