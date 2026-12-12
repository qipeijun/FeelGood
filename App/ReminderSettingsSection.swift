#if os(iOS)
import SwiftUI
import UIKit
import FeelingJournal

struct ReminderSettingsSection: View {
    @Environment(PhoneSetupService.self) private var phone
    @Environment(\.openURL) private var openURL
    @State private var working = false
    @State private var notice: String?
    @State private var result: String?
    @State private var categories = Set<CareCategory>()
    @State private var start: Int?
    @State private var end: Int?
    @State private var limit = ""
    @State private var interval = ""
    @State private var windows = ""
    @State private var loaded = false

    private var hasChanges: Bool {
        guard loaded, let care = phone.setup?.care else { return false }
        return categories != care.enabled || start != care.quietStartMinute || end != care.quietEndMinute
            || limit != (care.dailyLimit.map(String.init) ?? "")
            || interval != (care.cooldown.flatMap { Int(exactly: $0 / 60) }.map(String.init) ?? "")
            || windows != (care.consecutive.map(String.init) ?? "")
    }

    var body: some View {
        FGSheetContainer(title: "通知与关怀", preventDismiss: hasChanges || working) {
            content
        } footer: {
            if loaded {
                FGSheetPrimaryButton(title: "保存提醒偏好", isDisabled: working || !hasChanges, action: save)
            }
        }
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 16) {
            permissionCard
            if phone.refreshFailed {
                Text("上次读取设置或更新提醒计划失败，请重新检查。")
                    .font(.footnote).foregroundStyle(FGTheme.feelingCoral)
            }
            if loaded {
                preferences
                quietHours
                frequency
                if let result {
                    Text(result).font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(working || phone.testing)
        .onChange(of: start) { result = nil }
        .onChange(of: end) { result = nil }
        .onChange(of: limit) { result = nil }
        .onChange(of: interval) { result = nil }
        .onChange(of: windows) { result = nil }
        .task {
            await phone.refresh()
            guard !loaded, let care = phone.setup?.care else { return }
            load(care)
        }
    }

    private var permissionLabel: String {
        switch phone.permission {
        case .unknown: "状态待确认"
        case .undetermined: "尚未申请"
        case .denied: "已拒绝"
        case .quiet: "静默授权或提示已关闭"
        case .allowed: "允许显示提示"
        }
    }

    private var permissionCard: some View {
        FGCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("系统通知", systemImage: "bell").font(.headline)
                Text(permissionLabel).foregroundStyle(.secondary)
                if phone.permission == .denied || phone.permission == .quiet {
                    FGSheetPrimaryButton(title: "前往系统通知设置", icon: "gear") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            openURL(url) { opened in
                                if !opened { notice = "无法打开通知设置，请在系统设置中查看好状态。" }
                            }
                        }
                    }
                } else if phone.permission != .unknown {
                    FGSheetPrimaryButton(title: phone.testing ? "正在提交…" : "发送测试通知",
                                         icon: "paperplane", action: test)
                    if phone.permission == .undetermined {
                        Text("测试前会请求通知权限，不会开启健康提醒。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                if let notice {
                    Text(notice).font(.footnote)
                }
                FGSheetSecondaryButton(title: "重新检查") {
                    working = true
                    notice = nil
                    Task {
                        defer { working = false }
                        await phone.refresh()
                        if !loaded, let care = phone.setup?.care { load(care) }
                    }
                }
            }
        }
    }

    private var preferences: some View {
        FGCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("关怀偏好").font(.headline)
                Text("以下六类关怀还在验证中，仅保存偏好，暂不发送。")
                    .font(.footnote).foregroundStyle(.secondary)
                preference(.pressure, "压力")
                preference(.sleep, "睡眠")
                preference(.fatigue, "疲劳")
                preference(.mood, "情绪")
                preference(.activity, "活动")
                preference(.routine, "生活规律")
                Divider()
                preference(.calibration, "校准邀请")
                Text("仅在已加入校准计划、允许通知且不在安静时段时安排。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func preference(_ category: CareCategory, _ title: String) -> some View {
        Toggle(title, isOn: Binding(
            get: { categories.contains(category) },
            set: { value in
                result = nil
                if value { categories.insert(category) } else { categories.remove(category) }
            }
        ))
        .tint(FGTheme.feelingGreen)
        .accessibilityHint(category == .calibration ? "仅在校准期间生效" : "仅保存偏好，暂不发送")
    }

    private var quietHours: some View {
        FGCard {
            VStack(alignment: .leading, spacing: 12) {
                Label("安静时段", systemImage: "moon").font(.headline)
                ReminderTimeRow(title: "开始", minute: $start)
                ReminderTimeRow(title: "结束", minute: $end)
                if let start, let end {
                    if start >= end {
                        Text(start == end ? "全天安静" : "次日结束")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                } else {
                    Text("未设置完整时段前，不安排关怀和校准邀请。")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var frequency: some View {
        FGCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("关怀频次").font(.headline)
                number("每日上限（次）", text: $limit)
                number("最短间隔（分钟）", text: $interval)
                number("压力连续窗口数", text: $windows)
                Text("偏高至少需两个独立窗口。窗口越多，提醒越谨慎，不影响历史记录。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func number(_ title: String, text: Binding<String>) -> some View {
        LabeledContent(title) {
            TextField("未设置", text: text)
                .keyboardType(.numberPad)
                .multilineTextAlignment(.trailing)
                .frame(width: 90)
                .accessibilityLabel(title)
        }
        .frame(minHeight: 44)
    }

    private func load(_ care: CareSettings) {
        categories = care.enabled
        start = care.quietStartMinute
        end = care.quietEndMinute
        limit = care.dailyLimit.map { String($0) } ?? ""
        interval = care.cooldown.flatMap { Int(exactly: $0 / 60) }.map { String($0) } ?? ""
        windows = care.consecutive.map { String($0) } ?? ""
        loaded = true
    }

    private func test() {
        guard !working, !phone.testing else { return }
        working = true
        notice = nil
        Task {
            defer { working = false }
            do {
                if try await phone.submitTest() {
                    notice = "测试请求已提交，请在手机上确认是否收到。"
                } else {
                    notice = phone.permission.fullyAllowed ? "测试请求正在等待投递。" : "未获完整授权，未发送测试通知。"
                }
            } catch {
                notice = "授权或测试请求失败：\(error.localizedDescription)"
            }
        }
    }

    private func save() {
        guard !working, var setup = phone.setup else { return }
        guard (start == nil) == (end == nil) else {
            result = "请同时设置或清除开始和结束时间。"
            return
        }
        guard limit.isEmpty || (Int(limit) ?? 0) > 0,
              interval.isEmpty || validInterval,
              windows.isEmpty || (Int(windows) ?? 0) >= 2 else {
            result = "上限和间隔需为正整数，压力窗口数至少为 2。"
            return
        }
        let requesting = categories.contains(.calibration) && !setup.care.enabled.contains(.calibration)
        setup.care.enabled = categories
        setup.care.quietStartMinute = start
        setup.care.quietEndMinute = end
        setup.care.dailyLimit = Int(limit)
        setup.care.cooldown = Int(interval).map { Double($0) * 60 }
        setup.care.consecutive = Int(windows)
        working = true
        result = nil
        Task {
            defer { working = false }
            do {
                if requesting && phone.permission == .undetermined {
                    try await phone.requestPermission()
                }
                try await phone.save(setup)
                result = categories.contains(.calibration) && !phone.permission.fullyAllowed
                    ? "偏好已保存，通知权限不足，暂不发送校准邀请。" : "提醒偏好已保存。"
            } catch {
                result = "未能完成设置，请重试：\(error.localizedDescription)"
            }
        }
    }

    private var validInterval: Bool {
        guard let minutes = Int(interval), minutes > 0 else { return false }
        return Int(exactly: Double(minutes) * 60 / 60) == minutes
    }
}

private struct ReminderTimeRow: View {
    let title: String
    @Binding var minute: Int?
    @State private var editing = false
    @State private var selection = Date()
    @State private var initialMinute = 0

    private var selectedMinute: Int {
        let calendar = Calendar.current
        return calendar.component(.hour, from: selection) * 60 + calendar.component(.minute, from: selection)
    }

    var body: some View {
        LabeledContent(title) {
            Button(minute.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) } ?? "未设置") {
                if let minute {
                    selection = Calendar.current.date(bySettingHour: minute / 60, minute: minute % 60,
                                                      second: 0, of: Date()) ?? Date()
                } else {
                    selection = Date()
                }
                initialMinute = selectedMinute
                editing = true
            }
            .frame(minHeight: 44)
            .accessibilityLabel("安静时段\(title)")
            .accessibilityValue(minute.map { String(format: "%02d:%02d", $0 / 60, $0 % 60) } ?? "未设置")
        }
        .sheet(isPresented: $editing) {
            FGSheetContainer(title: "安静时段\(title)", detentStyle: .compact,
                             preventDismiss: selectedMinute != initialMinute) {
                DatePicker(title, selection: $selection, displayedComponents: .hourAndMinute)
                    .datePickerStyle(.wheel).labelsHidden()
            } footer: {
                VStack {
                    FGSheetPrimaryButton(title: "确定") {
                        minute = selectedMinute
                        editing = false
                    }
                    if minute != nil {
                        FGSheetSecondaryButton(title: "清除时间") {
                            minute = nil
                            editing = false
                        }
                    }
                }
            }
        }
    }
}
#endif
