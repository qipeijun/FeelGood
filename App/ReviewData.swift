#if os(iOS)
import SwiftUI
import Observation
import FeelingJournal

/// 内存索引 + 本机加密快照缓存层（ADR-0001）：冷启动秒出上次状态、后台静默更新，避免主线程重算与页面跳动。
@MainActor
@Observable
final class ReviewData {
    private let healthKit = HealthKitImport()
    private let napFile: LocalFile<[Nap]>
    private let readingFile: LocalFile<[HealthReading]>
    private let snapshotFile: LocalFile<HealthSnapshotCache>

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

    private var pendingStart: Date?
    private(set) var revision = 0
    private(set) var analysis: ReviewAnalysis?

    func analyze(entries: [FeelingEntry], calendar: Calendar, trendDate: Date, reportDate: Date) async {
        let inputRevision = revision
        let health = allHealth
        let naps = self.naps
        let now = Date()
        let result = await Task.detached(priority: .userInitiated) {
            ReviewAnalysis(health: health, naps: naps, entries: entries, calendar: calendar,
                           now: now, trendDate: trendDate, reportDate: reportDate)
        }.value
        guard !Task.isCancelled, inputRevision == revision else { return }
        analysis = result
    }
    private var loadedStart: Date?
    private var lastLoadedAt: Date?
    private(set) var snapshotDate: Date?
    private var observerDirty = false
    private var stressDirty = false
    private(set) var stressInvalidation = 0
    private var observerDebounceTask: Task<Void, Never>?

    var canReadHealth: Bool { healthKit.isAvailable }

    init(directory: URL) {
        napFile = LocalFile(directory.appending(path: "naps.json"))
        readingFile = LocalFile(directory.appending(path: "measurements.json"))
        snapshotFile = LocalFile(directory.appending(path: "health-snapshot-cache.json"), protected: true)
        do {
            naps = try napFile.load() ?? []
            manual = try readingFile.load() ?? []
        } catch {
            storageFailed = true
            Diagnostics.failure("本地回顾资料读取失败", batch: UUID(), error: error)
        }
        // 读取本机保护的健康聚合快照以实现零跳动冷启动；损坏时静默降级等待 HealthKit 覆盖。
        if let cached = try? snapshotFile.load() {
            health = cached.review
            snapshotDate = cached.savedAt
            loadedStart = cached.loadedStart
            hasLocalSnapshot = !cached.sleep.isEmpty || !cached.readings.isEmpty || !cached.workouts.isEmpty
        }
        rebuildLocalIndexes(calendar: .current)
    }

    /// 按需刷新：已覆盖日期窗口且在冷却期内无 HealthKit 变更时零查询；前台切回可传 shorter cooldown 避免漏掉刚同步的手表睡眠。
    func refresh(around date: Date, calendar: Calendar, force: Bool = false, cooldownSeconds: TimeInterval = 300) async {
        guard canReadHealth else {
            hasCompletedInitialLoad = true
            return
        }
        let requiredStart = HealthReview.requiredStart(for: date, calendar: calendar)

        let coversRequiredRange = loadedStart.map { $0 <= requiredStart } ?? false
        let withinCooldown = lastLoadedAt.map { Date().timeIntervalSince($0) < cooldownSeconds } ?? false
        if !force && coversRequiredRange && withinCooldown && !observerDirty {
            return
        }

        var targetStart = min(loadedStart ?? requiredStart, requiredStart)
        guard !loading else {
            pendingStart = min(pendingStart ?? targetStart, targetStart)
            return
        }
        loading = true
        defer {
            loading = false
            hasCompletedInitialLoad = true
        }

        repeat {
            targetStart = min(pendingStart ?? targetStart, targetStart)
            pendingStart = nil
            observerDirty = false
            let hk = healthKit
            let cacheStore = snapshotFile
            do {
                let cutoff = Date()
                let loaded = try await hk.load(from: targetStart, to: cutoff, calendar: calendar)
                let currentManual = manual
                let currentNaps = naps
                // 在后台线程完成合并去重、睡眠区间索引与按日哈希索引，主线程只做原子赋值。
                let built = await Task.detached(priority: .userInitiated) {
                    let combined = HealthReview(
                        sleep: loaded.sleep,
                        readings: loaded.readings + currentManual,
                        workouts: loaded.workouts
                    )
                    let sleepIdx = SleepReview(samples: combined.sleep, naps: currentNaps)
                    let dayIdx = HealthDayIndex(health: combined, calendar: calendar)
                    return (combined, sleepIdx, dayIdx)
                }.value

                health = loaded
                if currentManual == manual && currentNaps == naps {
                    allHealth = built.0
                    sleepIndex = built.1
                    dayIndex = built.2
                    revision += 1
                } else {
                    // 后台建索引时用户仍可更正或删除记录，以最新本机数据为准。
                    rebuildLocalIndexes(calendar: calendar)
                }
                loadedStart = targetStart
                lastLoadedAt = Date()
                snapshotDate = cutoff
                hasLocalSnapshot = !loaded.sleep.isEmpty || !loaded.readings.isEmpty || !loaded.workouts.isEmpty
                healthFailed = false

                // 后台低优先级异步落盘最新加密快照，绝不阻塞主线程与动画帧。
                let snapshot = HealthSnapshotCache(review: loaded, loadedStart: targetStart, savedAt: cutoff)
                Task.detached(priority: .utility) {
                    try? cacheStore.save(snapshot)
                }
            } catch {
                healthFailed = true
            }
        } while pendingStart != nil
    }

    func authorize(calendar: Calendar) async {
        do {
            try await healthKit.requestReadAccess()
            observe(calendar: calendar)
            await refresh(around: Date(), calendar: calendar, force: true)
        } catch {
            Diagnostics.failure("健康读取授权请求失败", batch: UUID(), error: error)
            healthFailed = true
        }
    }

    func observe(calendar: Calendar) {
        guard canReadHealth else { return }
        healthKit.observeChanges { [weak self] affectsStress in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.observerDirty = true
                self.stressDirty = self.stressDirty || affectsStress
                // 合并 2 秒内多路 HealthKit 变更通知，避免启动或同步时的并发重载风暴与耗电。
                self.observerDebounceTask?.cancel()
                self.observerDebounceTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled, let self else { return }
                    if self.stressDirty {
                        self.stressDirty = false
                        self.stressInvalidation += 1
                    }
                    await self.refresh(around: Date(), calendar: calendar, force: true)
                }
            }
        }
    }

    func sleep(on date: Date, calendar: Calendar) -> SleepDay {
        sleepIndex.day(date, calendar: calendar)
    }

    func saveNap(_ nap: Nap, calendar: Calendar = .current) throws {
        do {
            var updated = try napFile.load() ?? []
            updated.removeAll { $0.id == nap.id }
            updated.append(nap)
            try napFile.save(updated)
            naps = updated
            sleepIndex = SleepReview(samples: allHealth.sleep, naps: updated)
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
        sleepIndex = SleepReview(samples: allHealth.sleep, naps: updated)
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
            workouts: health.workouts
        )
        allHealth = combined
        sleepIndex = SleepReview(samples: combined.sleep, naps: naps)
        dayIndex = HealthDayIndex(health: combined, calendar: calendar)
        revision += 1
    }
}
#endif
