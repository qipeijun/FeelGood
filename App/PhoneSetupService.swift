import Foundation
import Observation
import FeelingJournal
@preconcurrency import UserNotifications

/// 权限属于系统，开关属于用户。只有主动操作才调用系统授权。
@Observable @MainActor
final class PhoneSetupService {
    enum SetupError: Error {
        case incomplete // 未同意或缺少有效校准配置
        case activePlan // 已有进行中的校准
        case notificationsUnavailable // 未获得完整通知授权
        case expired // 邀请已失效或已经处理
    }
    private let file: LocalFile<PhoneSetup>
    private let center = UNUserNotificationCenter.current()
    private let invitations: PhoneCalibrationNotifications
    private let watch: WatchLink
    private(set) var setup: PhoneSetup?
    private(set) var permission = PhonePermission.unknown
    private(set) var testing = false
    private(set) var testSubmitted: Date?
    private(set) var refreshFailed = false
    var pendingCalibration: UUID?

    init(directory: URL, watch: WatchLink) {
        self.watch = watch
        file = LocalFile(directory.appending(path: "phone-setup.json"), protected: true)
        invitations = PhoneCalibrationNotifications(watch: watch)
        invitations.onOpen = { [weak self] id in self?.pendingCalibration = id }
        invitations.install()
    }

    private func readPermission() async -> PhonePermission {
        let state = await center.notificationSettings()
        switch state.authorizationStatus {
        case .notDetermined: return .undetermined
        case .denied: return .denied
        case .authorized: return state.alertSetting == .enabled ? .allowed : .quiet
        case .provisional, .ephemeral: return .quiet
        @unknown default: return .unknown
        }
    }

    func refresh() async {
        do {
            setup = try file.load() ?? PhoneSetup()
            permission = await readPermission()
            try await reconcile()
            refreshFailed = false
        } catch {
            refreshFailed = true
            Diagnostics.failure("手机设置或校准排程恢复失败", batch: UUID(), error: error)
        }
    }

    func save(_ value: PhoneSetup) async throws {
        guard setup != nil else { throw CocoaError(.fileReadNoPermission) }
        try file.save(value)
        setup = value
        do {
            try await reconcile()
            refreshFailed = false
        } catch {
            refreshFailed = true
            throw error
        }
    }

    private func reconcile() async throws {
        guard let care = setup?.care else { return }
        try watch.loadStressIfNeeded()
        if var ledger = watch.stress.journal.care {
            let policy = CarePolicy(settings: care, at: Date(), calendar: .current,
                                    authorized: permission.fullyAllowed, context: .unknown)
            let cancelled = ledger.cancelInvalid(policy: policy)
            if !cancelled.isEmpty {
                center.removePendingNotificationRequests(withIdentifiers: cancelled.map(\.uuidString))
                try watch.updateStress { $0.care = ledger }
            }
        }
        let enabled = permission.fullyAllowed && care.enabled.contains(.calibration)
        try await invitations.refresh(enabled: enabled) { date in
            care.isQuiet(at: date, calendar: .current)
        }
    }

    @discardableResult
    func requestPermission() async throws -> PhonePermission {
        permission = await readPermission()
        if permission == .undetermined {
            _ = try await center.requestAuthorization(options: [.alert, .sound])
            permission = await readPermission()
        }
        return permission
    }

    /// 返回值只表示系统已接受请求，不能作为用户收到的证据。
    func submitTest() async throws -> Bool {
        guard !testing else { return false }
        testing = true
        defer { testing = false }
        guard try await requestPermission().fullyAllowed else { return false }
        let id = "feelgood.test"
        guard !(await center.pendingNotificationRequests()).contains(where: { $0.identifier == id }) else { return false }
        let content = UNMutableNotificationContent()
        content.title = "好状态 · 测试通知"
        content.body = "这是一次通知测试，不是健康提醒。"
        content.sound = .default
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 3, repeats: false)
        try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
        testSubmitted = Date()
        return true
    }

    func startObservation(consented: Bool, policy: StressStudyPolicy) async throws {
        guard consented else { throw SetupError.incomplete }
        try watch.loadStressIfNeeded()
        guard watch.stress.journal.observation == nil else { throw SetupError.activePlan }
        try watch.updateStress { $0.startObservation(consented: true, at: Date(), policy: policy) }
        guard watch.stress.journal.observation != nil else { throw SetupError.incomplete }
        try await watch.refreshStress(calendar: .current, recovery: policy.recovery)
    }

    func withdrawObservation() throws {
        try watch.updateStress { $0.withdrawObservation() }
    }

    func startCalibration(consented: Bool, weekdays: Set<Int>, minutes: Range<Int>) async throws {
        guard let care = setup?.care, care.enabled.contains(.calibration),
              care.quietStartMinute != nil, care.quietEndMinute != nil,
              let plan = StressCalibration(consented: consented, start: Date(), calendar: .current,
                                           weekdays: weekdays, minutes: minutes) else {
            throw SetupError.incomplete
        }
        try watch.loadStressIfNeeded()
        guard try await requestPermission().fullyAllowed else { throw SetupError.notificationsUnavailable }
        guard watch.stress.journal.calibration?.isActive(at: Date()) != true else { throw SetupError.activePlan }
        try watch.updateStress { $0.calibration = plan }
        await refresh()
    }

    func answerCalibration(_ id: UUID, value: Feeling?) async throws {
        try watch.loadStressIfNeeded()
        guard var plan = watch.stress.journal.calibration, plan.weekdays != nil,
              plan.answer(id, value: value, at: Date(), records: watch.stress.journal.history,
                          window: plan.pairingWindow) else { throw SetupError.expired }
        try watch.updateStress { $0.calibration = plan }
        // 作答已落盘，排程异常只提示重试排程，不能要求再次回答。
        await refresh()
    }

    func exitCalibration() async throws {
        try watch.updateStress { $0.calibration?.exit(at: Date()) }
        await refresh()
    }
}
