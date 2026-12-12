#if os(iOS)
import SwiftUI
import FeelingJournal

struct StressSettingsSheet: View {
    let data: ReviewData
    let introducing: Bool
    let journal: StressJournal
    let authorize: () async -> Void
    let refresh: () async -> Void
    let onOpenCalibration: () -> Void

    @Environment(PhoneSetupService.self) private var phone
    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @State private var section: Section?
    @State private var failed = false
    @State private var saving = false

    private enum Section: String, Identifiable {
        case health = "苹果健康" // 只读连接、来源和数据质量
        case reminders = "通知与关怀" // 授权、测试与个人偏好
        var id: Self { self }
    }

    var body: some View {
        FGSheetContainer(title: introducing ? "开始使用好状态" : "设置",
                         preventDismiss: introducing, onClose: { finish() }) {
            VStack(alignment: .leading, spacing: 14) {
                if introducing {
                    Text("只用 iPhone 就能快记、回顾和放松。Apple Watch 可以提供健康数据，不必安装手表应用。")
                        .font(.subheadline)
                    Text("以下设置都可跳过，稍后可从今天页右上角继续。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                FGCard(padding: 0) {
                    VStack(spacing: 0) {
                        row("苹果健康", icon: "heart.text.square", detail: healthSummary) {
                            section = .health
                        }
                        Divider().padding(.leading, 56)
                        row("通知与关怀", icon: "bell", detail: notificationSummary) {
                            section = .reminders
                        }
                        Divider().padding(.leading, 56)
                        row("习惯校准计划", icon: "calendar.badge.clock", detail: calibrationSummary) {
                            finish(calibrate: true)
                        }
                    }
                }
                if !introducing {
                    observationStatus
                    Text("版本更新").font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
                    UpdateSettingsSection()
                }
                if failed {
                    Text("未能保存首次设置。可暂时关闭，下次再试。").font(.footnote)
                    Button("暂时关闭") { dismiss() }
                }
            }
        } footer: {
            FGSheetPrimaryButton(title: introducing ? "先去记录" : "完成", isDisabled: saving) { finish() }
        }
        .sheet(item: $section) { destination in
            switch destination {
            case .health:
                FGSheetContainer(title: destination.rawValue) {
                    HealthAccessSection(data: data, authorize: authorize, refresh: refresh)
                }
            case .reminders:
                ReminderSettingsSection()
            }
        }
    }

    private func row(_ title: String, icon: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 28).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .multilineTextAlignment(.leading)
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private var healthSummary: String {
        if !data.canReadHealth { return "此设备暂不可用" }
        if data.authorizationFailed { return "上次连接失败，可重试" }
        if data.healthFailed || !data.quality.failed.isEmpty { return "部分数据未更新，查看读取情况" }
        if data.hasLocalSnapshot { return "查看来源、记录时间和覆盖天数" }
        return "选择可读取的睡眠、活动与身体记录"
    }

    private var notificationSummary: String {
        switch phone.permission {
        case .unknown: "尚未读到系统权限"
        case .undetermined: "选用提醒时再授权，可试发一次"
        case .quiet: "通知受限，检查系统提示方式"
        case .denied: "系统通知已关闭"
        case .allowed: "系统允许通知，管理类别和安静时段"
        }
    }

    private var calibrationSummary: String {
        guard let plan = journal.calibration else { return "自愿参加 14 天，在手机上回答当时的感受" }
        return CalibrationPresentation.build(calibration: plan, now: Date(), calendar: calendar).shortStatusSubtitle
    }

    private var observationStatus: some View {
        FGCard {
            VStack(alignment: .leading, spacing: 8) {
                Text("压力观察").font(.headline)
                if let study = journal.observation {
                    Text("本机静默观察 · \(study.policy.version)")
                    if let last = study.lastRun {
                        Text("上次判断 \(last.formatted(.dateTime.month().day().hour().minute()))")
                    } else {
                        Text("尚未进行判断")
                    }
                } else {
                    Text("尚未开启静默观察")
                }
                Text("压力估算和主动关怀仍在验证，不会发送高压提醒。本人自评和放松练习不受影响。")
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline)
        }
    }

    private func finish(calibrate: Bool = false) {
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            if introducing, var value = phone.setup {
                value.introductionDismissed = true
                do {
                    try await phone.save(value)
                } catch {
                    failed = true
                    return
                }
            }
            dismiss()
            if calibrate { onOpenCalibration() }
        }
    }
}
#endif
