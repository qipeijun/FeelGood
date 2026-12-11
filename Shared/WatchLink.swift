#if os(iOS) || os(watchOS)
import Foundation
import Observation
import WatchConnectivity
import FeelingJournal

@MainActor
@Observable
final class WatchLink: NSObject, WCSessionDelegate {
    private let outboxFile: LocalFile<WatchOutbox>
    private let sleepFile: LocalFile<WatchSleepSummary>
    private let journal: FeelingJournal
    private var outbox = WatchOutbox()
    private var desiredSleep: WatchSleepSummary?
    private var lastPublishedDay: Date?
    private var lastPublishedTotal: TimeInterval?
    private(set) var summary: WatchSleepSummary?
    private(set) var pendingCount = 0
    private(set) var lastError = false
    private(set) var revision = 0

    init(directory: URL, journal: FeelingJournal) {
        self.journal = journal
        outboxFile = LocalFile(directory.appending(path: "watch-outbox.json"))
        sleepFile = LocalFile(directory.appending(path: "watch-sleep.json"))
        super.init()
        do {
            outbox = try outboxFile.load() ?? WatchOutbox()
            pendingCount = outbox.pending.count
            summary = try sleepFile.load()
        } catch {
            failed(error, action: "互联数据恢复失败")
        }
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        session.delegate = self
        session.activate()
    }

    func queue(_ feeling: Feeling) {
        let now = Date()
        let entry = FeelingEntry(feeling: feeling, occurredAt: now, recordedAt: now,
                                 note: "", source: .watchSelfReport, timeZoneID: TimeZone.current.identifier)
        do {
            var stored = try outboxFile.load() ?? WatchOutbox()
            stored.enqueue(entry)
            try outboxFile.save(stored)
            outbox = stored
            pendingCount = stored.pending.count
            lastError = false
            retry()
        } catch {
            failed(error, action: "手表快记保存失败")
        }
    }

    func retry() {
        guard WCSession.isSupported() else { return }
        let session = WCSession.default
        guard session.activationState == .activated else { return }
        let batch = UUID()
        do {
            let queued = Set(session.outstandingUserInfoTransfers.compactMap { $0.userInfo["key"] as? String })
            var count = 0
            for entry in outbox.pending where !queued.contains(entry.id.uuidString) {
                let data = try JSONEncoder().encode(entry)
                session.transferUserInfo(["key": entry.id.uuidString, "entry": data])
                count += 1
            }
            if let desiredSleep {
                try session.updateApplicationContext(["sleep": JSONEncoder().encode(desiredSleep)])
                lastPublishedDay = desiredSleep.day
                lastPublishedTotal = desiredSleep.total
                self.desiredSleep = nil
            }
            Diagnostics.event("互联投递", batch: batch, count: count)
        } catch {
            failed(error, action: "互联投递失败", batch: batch)
        }
    }

    func publishSleep(_ snapshot: WatchSleepSummary) {
        // 内容与上次已投递一致时跳过蓝牙传输，避免频繁唤醒 WatchConnectivity 耗电。
        if lastPublishedDay == snapshot.day && lastPublishedTotal == snapshot.total && desiredSleep == nil {
            return
        }
        desiredSleep = snapshot
        retry()
    }

    nonisolated func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?
    ) {
        let received = session.receivedApplicationContext["sleep"] as? Data
        Task { @MainActor in
            if let error { self.failed(error, action: "互联激活失败") }
            if let received { self.receiveSleep(received) }
            self.retry()
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        let entry = userInfo["entry"] as? Data
        let receipt = (userInfo["ack"] as? String).flatMap(UUID.init(uuidString:))
        Task { @MainActor in
            if let entry { self.receiveEntry(entry) }
            if let receipt { self.acknowledge(receipt) }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        guard let data = applicationContext["sleep"] as? Data else { return }
        Task { @MainActor in self.receiveSleep(data) }
    }

    nonisolated func session(_ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: Error?) {
        guard let error else { return }
        Task { @MainActor in self.failed(error, action: "互联传输待重试") }
    }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        Task { @MainActor in self.activate() }
    }
    #endif

    private func receiveEntry(_ data: Data) {
        let batch = UUID()
        do {
            let entry = try JSONDecoder().decode(FeelingEntry.self, from: data)
            guard entry.source == .watchSelfReport else { return }
            try journal.save(entry)
            revision += 1
            let session = WCSession.default
            if session.activationState == .activated {
                session.transferUserInfo(["ack": entry.id.uuidString])
            }
            Diagnostics.event("手表快记接收完成", batch: batch, count: 1)
        } catch {
            failed(error, action: "手表快记接收失败", batch: batch)
        }
    }

    private func acknowledge(_ id: UUID) {
        do {
            var stored = try outboxFile.load() ?? WatchOutbox()
            stored.acknowledge(id)
            try outboxFile.save(stored)
            outbox = stored
            pendingCount = stored.pending.count
            lastError = false
        } catch {
            failed(error, action: "互联确认保存失败")
        }
    }

    private func receiveSleep(_ data: Data) {
        do {
            let snapshot = try JSONDecoder().decode(WatchSleepSummary.self, from: data)
            guard snapshot.supersedes(summary) else { return }
            try sleepFile.save(snapshot)
            summary = snapshot
            Diagnostics.event("睡眠总量同步完成", batch: UUID(), count: 1)
        } catch {
            failed(error, action: "睡眠总量同步失败")
        }
    }

    private func failed(_ error: Error, action: String, batch: UUID = UUID()) {
        lastError = true
        Diagnostics.failure(action, batch: batch, error: error)
    }
}
#endif
