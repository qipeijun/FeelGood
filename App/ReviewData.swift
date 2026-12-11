#if os(iOS)
import SwiftUI
import Observation
import FeelingJournal

@MainActor
@Observable
final class ReviewData {
    private let healthKit = HealthKitImport()
    private let napFile: LocalFile<[Nap]>
    private let readingFile: LocalFile<[HealthReading]>
    private(set) var health = HealthReview() {
        didSet { sleepIndex = SleepReview(samples: health.sleep, naps: naps) }
    }
    private(set) var sleepIndex = SleepReview(samples: [], naps: [])
    private(set) var naps: [Nap] = [] {
        didSet { sleepIndex = SleepReview(samples: health.sleep, naps: naps) }
    }
    private(set) var manual: [HealthReading] = []
    private(set) var loading = false
    private(set) var healthFailed = false
    private(set) var storageFailed = false
    private var needsRefresh = false
    private var earliest: Date?

    var canReadHealth: Bool { healthKit.isAvailable }
    var allHealth: HealthReview {
        HealthReview(sleep: health.sleep, readings: health.readings + manual, workouts: health.workouts)
    }

    init(directory: URL) {
        napFile = LocalFile(directory.appending(path: "naps.json"))
        readingFile = LocalFile(directory.appending(path: "measurements.json"))
        do {
            naps = try napFile.load() ?? []
            manual = try readingFile.load() ?? []
            sleepIndex = SleepReview(samples: health.sleep, naps: naps)
        } catch {
            storageFailed = true
            Diagnostics.failure("本地回顾资料读取失败", batch: UUID(), error: error)
        }
    }

    func refresh(around date: Date, calendar: Calendar) async {
        guard canReadHealth else { return }
        let start = calendar.date(byAdding: .year, value: -1, to: calendar.startOfDay(for: date)) ?? date
        // 为一年趋势首日的七日均值保留前六个自然日。
        let limit = calendar.date(byAdding: .day, value: -6, to: start) ?? start
        earliest = min(earliest ?? limit, limit)
        guard !loading else { needsRefresh = true; return }
        loading = true
        defer { loading = false }
        repeat {
            needsRefresh = false
            do {
                health = try await healthKit.load(from: earliest ?? limit, to: Date(), calendar: calendar)
                healthFailed = false
            } catch {
                health = HealthReview()
                healthFailed = true
            }
        } while needsRefresh
    }

    func authorize(calendar: Calendar) async {
        do {
            try await healthKit.requestReadAccess()
            observe(calendar: calendar)
            await refresh(around: Date(), calendar: calendar)
        } catch {
            Diagnostics.failure("健康读取授权请求失败", batch: UUID(), error: error)
            healthFailed = true
        }
    }

    func observe(calendar: Calendar) {
        guard canReadHealth else { return }
        healthKit.observeChanges { [weak self] in
            Task { await self?.refresh(around: Date(), calendar: calendar) }
        }
    }

    func sleep(on date: Date, calendar: Calendar) -> SleepDay {
        sleepIndex.day(date, calendar: calendar)
    }

    func saveNap(_ nap: Nap) throws {
        do {
            var updated = try napFile.load() ?? []
            updated.removeAll { $0.id == nap.id }
            updated.append(nap)
            try napFile.save(updated)
            naps = updated
            Diagnostics.event("午睡保存或确认", batch: UUID(), count: 1)
        } catch {
            Diagnostics.failure("午睡保存失败", batch: UUID(), error: error)
            throw error
        }
    }

    func deleteNap(_ id: UUID) throws {
        var updated = try napFile.load() ?? []
        updated.removeAll { $0.id == id }
        try napFile.save(updated)
        naps = updated
    }

    func saveReading(_ reading: HealthReading) throws {
        do {
            var updated = try readingFile.load() ?? []
            updated.append(reading)
            try readingFile.save(updated)
            manual = updated
        } catch {
            Diagnostics.failure("手工测量值保存失败", batch: UUID(), error: error)
            throw error
        }
    }

    func deleteReading(_ id: String) throws {
        var updated = try readingFile.load() ?? []
        updated.removeAll { $0.id == id }
        try readingFile.save(updated)
        manual = updated
    }
}
#endif
