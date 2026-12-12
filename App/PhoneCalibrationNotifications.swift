import Foundation
import FeelingJournal
@preconcurrency import UserNotifications

@MainActor
final class PhoneCalibrationNotifications: NSObject, UNUserNotificationCenterDelegate {
    // 快捷操作可能在后台结束进程前完成，只保留提示，不保存答案或通知标识。
    static let noticeKey = "calibration.notificationNotice"
    private let watch: WatchLink
    private let center = UNUserNotificationCenter.current()
    private let category = "feelgood.calibration"
    private var scheduling: Task<Void, Error>?
    private var canNotify: (Date) -> Bool = { _ in false }
    var onOpen: ((UUID) -> Void)?

    init(watch: WatchLink) {
        self.watch = watch
    }

    func install() {
        center.delegate = self
        let actions = [("low", "压力小"), ("mid", "压力适中"), ("high", "压力大"), ("skip", "略过")]
        center.setNotificationCategories([UNNotificationCategory(
            identifier: category,
            actions: actions.map { UNNotificationAction(identifier: $0.0, title: $0.1, options: [.authenticationRequired]) },
            intentIdentifiers: [], options: []
        )])
    }

    /// 设置变更和回前台可能同时发生，先完成旧对账，最后一次调用决定有效排程。
    func refresh(enabled: Bool, isQuiet: @escaping (Date) -> Bool) async throws {
        canNotify = { enabled && !isQuiet($0) }
        let previous = scheduling
        let task = Task {
            _ = await previous?.result
            try await reconcile(enabled: enabled, isQuiet: isQuiet)
        }
        scheduling = task
        try await task.value
    }

    private func reconcile(enabled: Bool, isQuiet: (Date) -> Bool) async throws {
        try watch.loadStressIfNeeded()
        let status = await center.notificationSettings().authorizationStatus
        let allowed = enabled && [.authorized, .provisional].contains(status)
        let pending = await center.pendingNotificationRequests().filter { $0.content.categoryIdentifier == category }
        let delivered = await center.deliveredNotifications().filter { $0.request.content.categoryIdentifier == category }
        let now = Date()
        let period = watch.stress.journal.calibration
        let requests = period?.phoneRequests(at: now, enabled: allowed, isQuiet: isQuiet) ?? []
        let wanted = Set(requests.map { $0.id.uuidString })
        let existing = Set(pending.map(\.identifier))
        center.removePendingNotificationRequests(withIdentifiers: Array(existing.subtracting(wanted)))
        var refreshed = period
        var remove: [String] = []
        for notification in delivered {
            let key = notification.request.identifier
            guard let id = UUID(uuidString: key) else { continue }
            refreshed?.deliver(id, at: notification.date, permitted: true)
            if !allowed || refreshed?.isActive(at: now) != true ||
                refreshed?.invitations.contains(where: {
                    guard case .delivered = $0.status else { return false }
                    return $0.id == id && $0.expires > now
                }) != true {
                remove.append(key)
            }
        }
        if refreshed?.invitations.map(\.status) != period?.invitations.map(\.status) {
            try watch.updateStress { $0.calibration = refreshed }
        }
        center.removeDeliveredNotifications(withIdentifiers: remove)
        guard let period, period.weekdays != nil else { return }
        // 先存排程意图，避免系统接收后进程退出，把不确定的送达误报为未送达。
        if var intent = watch.stress.journal.calibration, intent.id == period.id {
            let previous = intent.scheduledOnPhone
            intent.updatePhoneSchedule(Set(requests.map(\.id)), at: now)
            if previous != intent.scheduledOnPhone {
                try watch.updateStress { $0.calibration = intent }
            }
        }
        var scheduled = Set<UUID>()
        var failure: Error?
        for item in requests {
            guard watch.stress.journal.calibration?.id == period.id,
                  watch.stress.journal.calibration?.exited == nil else { break }
            if !existing.contains(item.id.uuidString) {
                guard item.date > Date() else { continue }
                do { try await center.add(request(item)) }
                catch {
                    failure = error
                    continue
                }
            }
            scheduled.insert(item.id)
        }
        guard var current = watch.stress.journal.calibration, current.id == period.id, current.exited == nil else {
            center.removePendingNotificationRequests(withIdentifiers: Array(wanted))
            return
        }
        let before = current.scheduledOnPhone
        current.updatePhoneSchedule(scheduled, at: now)
        if current.scheduledOnPhone != before {
            try watch.updateStress { $0.calibration = current }
        }
        if let failure { throw failure }
    }

    private func request(_ item: StressCalibration.Invitation) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.categoryIdentifier = category
        content.title = "习惯校准计划"
        content.body = "此刻你感觉压力如何？长按通知可回答或略过。"
        content.sound = .default
        let date = Calendar.current.dateComponents([.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second],
                                                   from: item.date)
        return UNNotificationRequest(identifier: item.id.uuidString, content: content,
                                     trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                              willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let key = notification.request.identifier
        if key == "feelgood.test" { return [.banner] }
        guard let id = UUID(uuidString: key), await canPresent(id) else { return [] }
        return [.banner, .list, .sound]
    }

    private func canPresent(_ id: UUID) -> Bool {
        let now = Date()
        guard canNotify(now), let period = watch.stress.journal.calibration,
              period.weekdays != nil, period.isActive(at: now) else {
            return false
        }
        return period.invitations.contains { $0.id == id && $0.status == .planned && $0.date <= now && now < $0.expires }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                              didReceive response: UNNotificationResponse) async {
        guard let id = UUID(uuidString: response.notification.request.identifier) else { return }
        await receive(id, sent: response.notification.date, action: response.actionIdentifier, now: Date())
    }

    private func receive(_ id: UUID, sent: Date, action: String, now: Date) {
        let expired = "校准邀请已失效或已处理，本次操作未计入。"
        do {
            try watch.loadStressIfNeeded()
            guard var period = watch.stress.journal.calibration, period.weekdays != nil,
                  period.isActive(at: now), period.invitations.contains(where: { $0.id == id }) else {
                UserDefaults.standard.set(expired, forKey: Self.noticeKey)
                return
            }
            period.deliver(id, at: sent, permitted: true)
            let value: Feeling?
            switch action {
            case "low": value = .pressureLow
            case "mid": value = .pressureMid
            case "high": value = .pressureHigh
            case "skip": value = nil
            default:
                // 普通打开只能确认触达，不等同于略过。
                try watch.updateStress { $0.calibration = period }
                if action == UNNotificationDefaultActionIdentifier {
                    if period.invitations.contains(where: { $0.id == id && $0.expires > now && $0.respondedAt == nil }) {
                        onOpen?(id)
                    } else {
                        UserDefaults.standard.set(expired, forKey: Self.noticeKey)
                    }
                }
                return
            }
            let accepted = period.answer(id, value: value, at: now, records: watch.stress.journal.history,
                                         window: period.pairingWindow)
            try watch.updateStress { $0.calibration = period }
            if !accepted { UserDefaults.standard.set(expired, forKey: Self.noticeKey) }
        } catch {
            UserDefaults.standard.set("校准操作未保存，请在习惯校准计划中查看邀请状态。", forKey: Self.noticeKey)
            Diagnostics.failure("校准回执保存失败", batch: UUID(), error: error)
        }
    }
}
