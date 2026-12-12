#if os(iOS)
import SwiftUI
import UIKit
import UserNotifications
import FeelingJournal

struct StressSettingsSheet: View {
    let calibration: StressCalibration?
    let onOpenCalibration: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @State private var notificationStatus: UNAuthorizationStatus?

    private var calibrationPresentation: CalibrationPresentation {
        CalibrationPresentation.build(calibration: calibration, now: Date(), calendar: calendar)
    }

    var body: some View {
        FGSheetContainer(title: "设置", detentStyle: .comfortable) {
            VStack(alignment: .leading, spacing: 14) {
                sectionHeader("版本更新")
                UpdateSettingsSection()
                sectionHeader("压力与提醒")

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
                            if notificationStatus != nil {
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
                                SemanticBadge(text: "暂未开放", tint: FGTheme.moodCalm, isEmphasized: true)
                            }
                            Text("暂不推送高压通知，仍可查看记录、快记或练习放松。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(16)
                    }
                }

                sectionHeader("个人习惯")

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
                                Text("习惯校准计划")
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

                Text("计划持续 14 天，完全自愿，独立于日常压力报告与既有周报，可随时提前退出。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        } footer: {
            FGSheetPrimaryButton(title: "完成") {
                dismiss()
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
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
        guard let notificationStatus else { return "正在读取权限" }
        return switch notificationStatus {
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
