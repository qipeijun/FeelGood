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
    @State private var studying = false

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
                    Text("未能保存首次设置。可暂时关闭，下次再试。")
                        .font(.footnote)
                        .foregroundStyle(FGTheme.feelingAmber)
                    Button("暂时关闭") { dismiss() }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(FGTheme.inkSecondary)
                }
            }
        } footer: {
            FGSheetPrimaryButton(title: introducing ? "先去记录" : "完成", isDisabled: saving) { finish() }
        }
        .sheet(isPresented: $studying) {
            ObservationSheet(journal: journal)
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
        if data.requestingHealthAccess { return "正在连接" }
        if data.authorizationError != nil { return "授权请求失败，点此重试" }
        if data.needsHealthAuthorization { return "选择允许读取的健康项目" }
        if data.canRequestHealthAccess { return "检查读取权限与数据来源" }
        if data.healthFailed || !data.quality.failed.isEmpty { return "部分数据未更新，查看读取情况" }
        if data.hasLocalSnapshot { return "查看来源、记录时间和覆盖天数" }
        return "暂无可读记录，查看如何调整权限"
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
                    .font(.caption)
                    .foregroundStyle(FGTheme.inkSecondary)
                Button { studying = true } label: {
                    FGGlassPillLabel(text: "管理本机观察", active: true, compact: true)
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.95))
                .padding(.top, 2)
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

private struct ObservationSheet: View {
    let journal: StressJournal
    @Environment(PhoneSetupService.self) private var phone
    @State private var version = ""
    @State private var freshness = ""
    @State private var cooldown = ""
    @State private var consecutive = ""
    @State private var recovery = ""
    @State private var consent = false
    @State private var working = false
    @State private var confirm = false
    @State private var message: String?

    private var policy: StressStudyPolicy? {
        guard let age = Int(freshness), let pause = Int(cooldown),
              let windows = Int(consecutive), let rest = Int(recovery) else { return nil }
        return StressStudyPolicy(version: version, freshness: Double(age) * 60, cooldown: Double(pause) * 60,
                                 consecutive: windows, recovery: Double(rest) * 60)
    }

    private var hasDraft: Bool {
        journal.observation == nil && (consent || !version.isEmpty || !freshness.isEmpty ||
            !cooldown.isEmpty || !consecutive.isEmpty || !recovery.isEmpty)
    }

    private func clearDraft() {
        version = ""
        freshness = ""
        cooldown = ""
        consecutive = ""
        recovery = ""
        consent = false
    }

    var body: some View {
        FGSheetContainer(title: "本机静默观察", preventDismiss: working || hasDraft) {
            VStack(alignment: .leading, spacing: 14) {
                if let study = journal.observation {
                    Text("方案 \(study.policy.version) · \(study.modelVersion)").font(.headline)
                    if let last = study.lastRun {
                        Text("上次判断 \(last.formatted())")
                    } else {
                        Text("尚未进行判断")
                    }
                    if study.observedSources.isEmpty { Text("暂无可核对的测量窗口") }
                    ForEach(study.observedSources, id: \.self) { source in
                        FGCard {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(source).font(.headline)
                                model("心率与 HRV", study.summary(source: source, model: .combined, calibration: journal.calibration))
                                model("仅静坐心率", study.summary(source: source, model: .pulseOnly, calibration: journal.calibration))
                                let gaps = study.summary(source: source, model: .combined).excluded
                                ForEach(gaps.keys.sorted { $0.rawValue < $1.rawValue }, id: \.self) { reason in
                                    Text("\(label(reason)) · \(gaps[reason] ?? 0) 次").font(.caption)
                                }
                            }
                        }
                    }
                    Text("候选仅供研究，不代表实际压力或已发送通知。").foregroundStyle(.secondary)
                } else {
                    Text("仅供已确认研究方案的参与者使用。判断记录只留在本机，不发送提醒，退出时清除本轮统计。")
                    FGCard {
                        VStack(spacing: 16) {
                            TextField("研究方案版本", text: $version)
                            field("证据有效期（分钟）", $freshness)
                            field("冷却时间（分钟）", $cooldown)
                            field("连续窗口（至少 2 个）", $consecutive)
                            field("运动恢复期（分钟）", $recovery)
                        }
                    }
                    Toggle("我确认以上方案并同意参与本机观察", isOn: $consent)
                        .tint(FGTheme.feelingGreen)
                }
                if let message { Text(message).foregroundStyle(FGTheme.feelingAmber) }
            }
            .font(.subheadline)
        } footer: {
            if journal.observation != nil {
                FGSheetSecondaryButton(title: "退出观察", role: .destructive) { confirm = true }
            } else {
                FGSheetPrimaryButton(title: "开始观察", isDisabled: !consent || policy == nil || working) {
                    guard let policy else { return }
                    working = true
                    message = nil
                    Task {
                        defer { working = false }
                        do {
                            try await phone.startObservation(consented: consent, policy: policy)
                            clearDraft()
                        } catch { message = "未能完成首次读取，请检查健康访问后重新读取。" }
                    }
                }
            }
        }
        .confirmationDialog("退出并清除本轮观察统计？", isPresented: $confirm, titleVisibility: .visible) {
            Button("退出并清除", role: .destructive) {
                do { try phone.withdrawObservation(); message = nil; clearDraft() }
                catch { message = "未能退出，请重试。" }
            }
        }
    }

    private func field(_ name: String, _ value: Binding<String>) -> some View {
        LabeledContent(name) {
            TextField("未设置", text: value).keyboardType(.numberPad).multilineTextAlignment(.trailing)
                .frame(width: 90).accessibilityLabel(name)
        }
    }

    private func model(_ title: String, _ summary: StressValidationSummary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).bold()
            Text("有效 \(summary.usable) · 候选 \(summary.candidates) · 配对 \(summary.paired)")
            Text("迟到 \(summary.stale) · 重复 \(summary.duplicates)").foregroundStyle(.secondary)
        }
    }

    private func label(_ reason: StressGap) -> String {
        switch reason {
        case .unknown: "情境不明"
        case .exercise: "活动中"
        case .recovery: "活动后"
        case .asleep: "睡眠中"
        case .practice: "放松练习中"
        case .baseline: "个人参照不足"
        case .mixedSources: "多个设备同时记录"
        }
    }
}
#endif
