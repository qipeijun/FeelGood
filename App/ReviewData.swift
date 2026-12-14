#if os(iOS)
import SwiftUI
import HealthKit
import Observation
import FeelingJournal

struct SleepPreferences: Codable, Equatable, Sendable {
    var edits = SleepEdits()
    var schedule = SleepSchedule()
    var beforeNap: [UUID: WakingFeeling] = [:]
    var afterNap: [UUID: WakingFeeling] = [:]
}

/// 内存索引 + 本机加密快照缓存层（ADR-0001）：冷启动秒出上次状态、后台静默更新，避免主线程重算与页面跳动。
@MainActor
@Observable
final class ReviewData {
    private let healthKit = HealthKitImport()
    let wakingJournal: WakingJournal
    private let preferencesFile: LocalFile<SleepPreferences>
    private(set) var preferences = SleepPreferences()
    private let napFile: LocalFile<[Nap]>
    private let readingFile: LocalFile<[HealthReading]>
    private let snapshotFile: LocalFile<HealthDataQuality>
    private(set) var quality = HealthDataQuality()
    private(set) var requestingHealthAccess = false
    private(set) var authorizationError: String?
    private var healthRequestStatus: HKAuthorizationRequestStatus = .unknown
    var needsHealthAuthorization: Bool { healthRequestStatus == .shouldRequest }
    var canRequestHealthAccess: Bool { canReadHealth && healthRequestStatus != .unnecessary }
    private(set) var backgroundRegistration: [String: Bool] = [:]
    @ObservationIgnored var onStressChange: (@MainActor () async -> Void)?
    private var pendingObserver = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var deliveries: [HealthKitImport.Delivery] = []

    private(set) var health = HealthReview()
    /// 缓存合并后的全量健康视图（只在数据真实变更时重建一次，绝不在 body 中重建）。
    private(set) var allHealth = HealthReview()
    private(set) var sleepIndex = SleepReview(samples: [], naps: [])
    private(set) var dayIndex = HealthDayIndex(health: HealthReview(), calendar: .current)
    private(set) var naps: [Nap] = []
    private(set) var manual: [HealthReading] = []
    private(set) var loading = false
    private(set) var hasLocalSnapshot = false
    private(set) var hasCompletedInitialLoad = false
    private(set) var healthFailed = false
    private(set) var storageFailed = false
    private var waitingForProtectedData = false

    private var pendingStart: Date?
    private(set) var revision = 0
    private(set) var sleepChanges: [Date: SleepReview.Change] = [:]
    var sleepLastSuccess: Date? { quality.lastSuccess[.sleep] }
    var sleepReadFailed: Bool { quality.failed.contains(.sleep) }

    /// 调用方用选中日期和 revision 驱动可取消任务，结果不写入共享的“当前夜晚”。
    func nightReadings(on date: Date, calendar: Calendar) async -> NightReadings? {
        guard let interval = sleep(on: date, calendar: calendar).mainInterval else { return nil }
        let version = revision
        let result = await healthKit.nightReadings(in: interval)
        guard !Task.isCancelled, version == revision else { return nil }
        return result
    }

    private(set) var analysis: ReviewAnalysis?

    func analyze(entries: [FeelingEntry], assessments: [StressAssessment], calendar: Calendar,
                 trendDate: Date, reportDate: Date) async {
        let inputRevision = revision
        let health = allHealth
        let naps = self.naps
        let now = Date()
        let result = await Task.detached(priority: .userInitiated) {
            ReviewAnalysis(health: health, naps: naps, entries: entries, calendar: calendar,
                           now: now, trendDate: trendDate, reportDate: reportDate, assessments: assessments)
        }.value
        guard !Task.isCancelled, inputRevision == revision else { return }
        analysis = result
    }
    private var loadedStart: Date?
    private var lastLoadedAt: Date?
    private(set) var snapshotDate: Date?
    private var observerDirty = false
    private var stressDirty = false
    private var observerDebounceTask: Task<Void, Never>?

    var canReadHealth: Bool { healthKit.isAvailable }

    init(directory: URL) {
        wakingJournal = WakingJournal(directory: directory, calendar: .autoupdatingCurrent)
        preferencesFile = LocalFile(directory.appending(path: "sleep-preferences.json"), protected: true)
        napFile = LocalFile(directory.appending(path: "naps.json"))
        readingFile = LocalFile(directory.appending(path: "measurements.json"))
        snapshotFile = LocalFile(directory.appending(path: "health-snapshot-cache.json"), protected: true)
        restore(calendar: .current)
    }

    private func restore(calendar: Calendar) {
        waitingForProtectedData = false
        storageFailed = false
        do {
            preferences = try preferencesFile.load() ?? SleepPreferences()
        } catch {
            storageFailed = true
            Diagnostics.failure("睡眠设置读取失败", batch: UUID(), error: error)
        }
        do {
            naps = try napFile.load() ?? []
        } catch {
            storageFailed = true
            Diagnostics.failure("午睡记录读取失败", batch: UUID(), error: error)
        }
        do {
            manual = try readingFile.load() ?? []
        } catch {
            storageFailed = true
            Diagnostics.failure("手填测量读取失败", batch: UUID(), error: error)
        }
        do {
            if quality.cache.loadedStart == nil, let stored = try snapshotFile.load() {
                quality = stored
                health = stored.cache.review
                snapshotDate = stored.lastSuccess[.metric(.steps)]
                loadedStart = stored.cache.loadedStart
                healthFailed = !stored.failed.isEmpty
                hasLocalSnapshot = !health.sleep.isEmpty || !health.readings.isEmpty || !health.workouts.isEmpty
            }
        } catch {
            storageFailed = true
            // 只有确认快照格式损坏时才允许重建；暂时无法读文件时禁止覆盖。
            waitingForProtectedData = !(error is DecodingError)
            Diagnostics.failure("健康快照读取失败", batch: UUID(), error: error)
        }
        rebuildLocalIndexes(calendar: calendar)
    }

    /// 已覆盖日期窗口且在冷却期内无变更时跳过查询；前台补查可强制刷新。
    func refresh(around date: Date, calendar: Calendar, force: Bool = false,
                 cooldownSeconds: TimeInterval = 300, observer: Bool = false) async {
        if storageFailed && !loading { restore(calendar: calendar) }
        guard canReadHealth, !waitingForProtectedData else {
            hasCompletedInitialLoad = true
            return
        }
        await checkAuthorizationStatus()
        let requiredStart = HealthReview.requiredStart(for: date, calendar: calendar)

        let coversRequiredRange = loadedStart.map { $0 <= requiredStart } ?? false
        let withinCooldown = lastLoadedAt.map { Date().timeIntervalSince($0) < cooldownSeconds } ?? false
        if !force && coversRequiredRange && withinCooldown && !observerDirty {
            return
        }

        var targetStart = min(loadedStart ?? requiredStart, requiredStart)
        guard !loading else {
            pendingStart = min(pendingStart ?? targetStart, targetStart)
            pendingObserver = pendingObserver || observer
            await withCheckedContinuation { waiters.append($0) }
            return
        }
        loading = true
        pendingObserver = observer
        defer {
            loading = false
            hasCompletedInitialLoad = true
            for waiter in waiters { waiter.resume() }
            waiters.removeAll()
        }

        repeat {
            targetStart = min(pendingStart ?? targetStart, targetStart)
            pendingStart = nil
            observerDirty = false
            let hk = healthKit
            let cacheStore = snapshotFile
            let fromObserver = pendingObserver
            pendingObserver = false
            let updated = await hk.load(from: targetStart, to: Date(), calendar: calendar,
                                        previous: quality, observer: fromObserver)
            let priorSleep = sleepIndex
            let compareSleep = sleepLastSuccess != nil && !updated.failed.contains(.sleep)
            quality = updated
            sleepChanges = [:]
            healthFailed = !updated.failed.isEmpty
            lastLoadedAt = healthFailed ? nil : updated.cache.savedAt
            if updated.failed.count < HealthItem.all.count {
                let loaded = updated.cache.review
                let currentManual = manual
                let currentNaps = naps
                let edits = preferences.edits
                // 在后台线程完成合并去重、睡眠区间索引与按日哈希索引，主线程只做原子赋值。
                let built = await Task.detached(priority: .userInitiated) {
                    let combined = HealthReview(
                        sleep: loaded.sleep,
                        readings: loaded.readings + currentManual,
                        workouts: loaded.workouts, sleepEdits: edits
                    )
                    let sleepIdx = SleepReview(samples: combined.sleep, naps: currentNaps, calendar: calendar, edits: edits)
                    let dayIdx = HealthDayIndex(health: combined, calendar: calendar)
                    let changes = compareSleep ? sleepIdx.changes(from: priorSleep, calendar: calendar) : [:]
                    return (combined, sleepIdx, dayIdx, changes)
                }.value

                health = loaded
                if currentManual == manual && currentNaps == naps && preferences.edits == edits {
                    allHealth = built.0
                    sleepIndex = built.1
                    dayIndex = built.2
                    sleepChanges = built.3
                    revision += 1
                } else {
                    // 后台建索引时用户仍可更正或删除记录，以最新本机数据为准。
                    rebuildLocalIndexes(calendar: calendar)
                    if compareSleep { sleepChanges = sleepIndex.changes(from: priorSleep, calendar: calendar) }
                }
                loadedStart = targetStart
                snapshotDate = updated.lastSuccess[.metric(.steps)]
                hasLocalSnapshot = !loaded.sleep.isEmpty || !loaded.readings.isEmpty || !loaded.workouts.isEmpty
            }
            // 等待原子落盘再结束观察回调，避免旧任务晚写覆盖新快照。
            guard updated.cache.loadedStart != nil else { continue }
            do {
                try await Task.detached(priority: .utility) {
                    try cacheStore.save(updated)
                }.value
            } catch {
                storageFailed = true
                Diagnostics.failure("健康快照保存失败", batch: UUID(), error: error)
            }
        } while pendingStart != nil
    }

    func checkAuthorizationStatus() async {
        guard canReadHealth else {
            healthRequestStatus = .unknown
            return
        }
        healthRequestStatus = await healthKit.authorizationRequestStatus()
        if !canRequestHealthAccess { authorizationError = nil }
    }

    func authorize(calendar: Calendar) async {
        guard canRequestHealthAccess, !requestingHealthAccess else { return }
        requestingHealthAccess = true
        defer { requestingHealthAccess = false }
        authorizationError = nil
        do {
            try await healthKit.requestReadAccess()
            await checkAuthorizationStatus()
            observe(calendar: calendar)
            await refresh(around: Date(), calendar: calendar, force: true)
        } catch {
            authorizationError = error.localizedDescription
            Diagnostics.failure("健康读取授权请求失败", batch: UUID(), error: error)
        }
    }

    func observe(calendar: Calendar) {
        guard canReadHealth else { return }
        healthKit.observeChanges { [weak self] affectsStress, delivery in
            Task { @MainActor [weak self] in
                guard let self else { delivery.finish(); return }
                self.deliveries.append(delivery)
                self.observerDirty = true
                self.stressDirty = self.stressDirty || affectsStress
                guard self.observerDebounceTask == nil else { return }
                self.observerDebounceTask = Task {
                    while !self.deliveries.isEmpty {
                        try? await Task.sleep(for: .milliseconds(300))
                        let batch = self.deliveries
                        self.deliveries.removeAll()
                        let needsStress = self.stressDirty
                        self.stressDirty = false
                        await self.refresh(around: Date(), calendar: calendar, force: true, observer: true)
                        if needsStress { await self.onStressChange?() }
                        for update in batch { update.finish() }
                    }
                    self.observerDebounceTask = nil
                }
            }
        } registration: { [weak self] identifier, enabled in
            Task { @MainActor [weak self] in self?.backgroundRegistration[identifier] = enabled }
        }
    }

    func sleep(on date: Date, calendar: Calendar) -> SleepDay {
        sleepIndex.day(date, calendar: calendar)
    }

    func updateSleep(calendar: Calendar, _ change: (inout SleepPreferences) throws -> Void) throws {
        var next = try preferencesFile.load() ?? SleepPreferences()
        try change(&next)
        guard next != preferences else { return }
        try preferencesFile.save(next)
        guard preferences.edits != next.edits else {
            preferences = next
            return
        }
        let prior = sleepIndex
        preferences = next
        rebuildLocalIndexes(calendar: calendar)
        sleepChanges = sleepIndex.changes(from: prior, calendar: calendar)
    }

    func rawSleepReadings(_ interval: DateInterval) async -> NightReadings {
        await healthKit.nightReadings(in: interval)
    }

    func vital(_ metric: SleepVital, range: DateInterval) async throws -> SleepVitals {
        try await healthKit.vital(metric, range: range)
    }

    func saveNap(_ nap: Nap, calendar: Calendar = .current) throws {
        do {
            var updated = try napFile.load() ?? []
            updated.removeAll { $0.id == nap.id }
            updated.append(nap)
            try napFile.save(updated)
            naps = updated
            sleepIndex = SleepReview(samples: allHealth.sleep, naps: updated, calendar: calendar, edits: preferences.edits)
            revision += 1
            Diagnostics.event("午睡保存或确认", batch: UUID(), count: 1)
        } catch {
            Diagnostics.failure("午睡保存失败", batch: UUID(), error: error)
            throw error
        }
    }

    func deleteNap(_ id: UUID, calendar: Calendar = .current) throws {
        var updated = try napFile.load() ?? []
        updated.removeAll { $0.id == id }
        try napFile.save(updated)
        naps = updated
        sleepIndex = SleepReview(samples: allHealth.sleep, naps: updated, calendar: calendar, edits: preferences.edits)
        revision += 1
    }

    func saveReading(_ reading: HealthReading, calendar: Calendar = .current) throws {
        do {
            var updated = try readingFile.load() ?? []
            updated.append(reading)
            try readingFile.save(updated)
            manual = updated
            rebuildLocalIndexes(calendar: calendar)
        } catch {
            Diagnostics.failure("手工测量值保存失败", batch: UUID(), error: error)
            throw error
        }
    }

    func deleteReading(_ id: String, calendar: Calendar = .current) throws {
        var updated = try readingFile.load() ?? []
        updated.removeAll { $0.id == id }
        try readingFile.save(updated)
        manual = updated
        rebuildLocalIndexes(calendar: calendar)
    }

    private func rebuildLocalIndexes(calendar: Calendar) {
        let combined = HealthReview(
            sleep: health.sleep,
            readings: health.readings + manual,
            workouts: health.workouts, sleepEdits: preferences.edits
        )
        allHealth = combined
        sleepIndex = SleepReview(samples: combined.sleep, naps: naps, calendar: calendar, edits: preferences.edits)
        dayIndex = HealthDayIndex(health: combined, calendar: calendar)
        revision += 1
    }
}
#endif
