#if os(iOS)
import SwiftUI
import Observation
import FeelingJournal

/// 内存索引缓存层：后台构建 HealthReview / SleepReview / HealthDayIndex，避免主线程重算与重复唤醒 HealthKit。
@MainActor
@Observable
final class ReviewData {
    private let healthKit = HealthKitImport()
    private let napFile: LocalFile<[Nap]>
    private let readingFile: LocalFile<[HealthReading]>

    private(set) var health = HealthReview()
    /// 缓存合并后的全量健康视图（只在数据真实变更时重建一次，绝不在 body 中重建）。
    private(set) var allHealth = HealthReview()
    private(set) var sleepIndex = SleepReview(samples: [], naps: [])
    private(set) var dayIndex = HealthDayIndex(health: HealthReview(), calendar: .current)
    private(set) var naps: [Nap] = []
    private(set) var manual: [HealthReading] = []
    private(set) var loading = false
    private(set) var healthFailed = false
    private(set) var storageFailed = false

    private var needsRefresh = false
    private var loadedStart: Date?
    private var lastLoadedAt: Date?
    private var observerDirty = false
    private var observerDebounceTask: Task<Void, Never>?

    var canReadHealth: Bool { healthKit.isAvailable }

    init(directory: URL) {
        napFile = LocalFile(directory.appending(path: "naps.json"))
        readingFile = LocalFile(directory.appending(path: "measurements.json"))
        do {
            naps = try napFile.load() ?? []
            manual = try readingFile.load() ?? []
            rebuildLocalIndexes(calendar: .current)
        } catch {
            storageFailed = true
            Diagnostics.failure("本地回顾资料读取失败", batch: UUID(), error: error)
        }
    }

    /// 按需刷新：已覆盖日期窗口且在冷却期内无 HealthKit 变更时零查询，兼顾响应速度与省电。
    func refresh(around date: Date, calendar: Calendar, force: Bool = false) async {
        guard canReadHealth else { return }
        let start = calendar.date(byAdding: .year, value: -1, to: calendar.startOfDay(for: date)) ?? date
        // 为一年趋势首日的七日均值保留前六个自然日。
        let requiredStart = calendar.date(byAdding: .day, value: -6, to: start) ?? start

        let coversRequiredRange = loadedStart.map { $0 <= requiredStart } ?? false
        let withinCooldown = lastLoadedAt.map { Date().timeIntervalSince($0) < 300 } ?? false
        if !force && coversRequiredRange && (withinCooldown && !observerDirty) {
            return
        }

        let targetStart = loadedStart.map { min($0, requiredStart) } ?? requiredStart
        guard !loading else {
            needsRefresh = true
            return
        }
        loading = true
        defer { loading = false }

        repeat {
            needsRefresh = false
            observerDirty = false
            let currentManual = manual
            let currentNaps = naps
            let hk = healthKit
            do {
                let loaded = try await hk.load(from: targetStart, to: Date(), calendar: calendar)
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
                allHealth = built.0
                sleepIndex = built.1
                dayIndex = built.2
                loadedStart = targetStart
                lastLoadedAt = Date()
                healthFailed = false
            } catch {
                healthFailed = true
            }
        } while needsRefresh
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
        healthKit.observeChanges { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.observerDirty = true
                // 合并 2 秒内多路 HealthKit 变更通知，避免启动或同步时的并发重载风暴与耗电。
                self.observerDebounceTask?.cancel()
                self.observerDebounceTask = Task { [weak self] in
                    try? await Task.sleep(for: .seconds(2))
                    guard !Task.isCancelled, let self else { return }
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
    }
}
#endif
