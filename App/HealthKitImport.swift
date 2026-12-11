#if os(iOS)
import Foundation
import HealthKit
import FeelingJournal

@MainActor
final class HealthKitImport {
    private let store = HKHealthStore()
    private let sleepType = HKCategoryType(.sleepAnalysis)
    private let workoutType = HKObjectType.workoutType()
    private var observers: [HKObserverQuery] = []

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var types: [HKSampleType] {
        [sleepType, workoutType] + HealthMetric.allCases.map { HKQuantityType($0.identifier) }
    }

    func requestReadAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: Set(types.map { $0 as HKObjectType }))
    }

    func observeChanges(_ invalidate: @escaping @MainActor @Sendable () -> Void) {
        guard observers.isEmpty else { return }
        observers = types.map { type in
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                defer { completion() }
                if let error {
                    Diagnostics.failure("健康数据监听失败", batch: UUID(), error: error)
                    return
                }
                Task { @MainActor in invalidate() }
            }
            store.execute(query)
            return query
        }
    }

    /// 每次刷新按 HealthKit 当前可读结果替换窗口，增补和删除均可反映在回顾中。
    func load(from start: Date, to end: Date, calendar: Calendar) async throws -> HealthReview {
        let batch = UUID()
        Diagnostics.event("健康数据读取开始", batch: batch)
        let predicate = HKQuery.predicateForSamples(withStart: calendar.date(
            byAdding: .day, value: -1, to: start
        ) ?? start, end: end, options: [])
        do {
            let sleep = try await samples(sleepType, predicate: predicate) { samples in
                samples.compactMap { ($0 as? HKCategorySample)?.sleepReading }
            }
            let workouts = try await samples(workoutType, predicate: predicate) { samples in
                samples.compactMap { ($0 as? HKWorkout)?.workoutReading }
            }
            var readings = try await daySteps(start: start, end: end, calendar: calendar)
            for metric in HealthMetric.allCases where metric != .steps {
                let type = HKQuantityType(metric.identifier)
                readings += try await samples(type, predicate: predicate) { samples in
                    samples.compactMap { ($0 as? HKQuantitySample)?.reading(metric) }
                }
            }
            let review = HealthReview(sleep: sleep, readings: readings, workouts: workouts)
            Diagnostics.event("健康数据读取完成", batch: batch, count: review.sleep.count + review.readings.count + review.workouts.count)
            Diagnostics.event("健康数据排除无效或重复项", batch: batch, count: readings.count + workouts.count - review.readings.count - review.workouts.count)
            return review
        } catch {
            Diagnostics.failure("健康数据读取失败", batch: batch, error: error)
            throw error
        }
    }

    private func samples<T: Sendable>(
        _ type: HKSampleType, predicate: NSPredicate, map: @escaping @Sendable ([HKSample]) -> T
    ) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) {
                _, samples, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: map(samples ?? []))
                }
            }
            store.execute(query)
        }
    }

    private func daySteps(start: Date, end: Date, calendar: Calendar) async throws -> [HealthReading] {
        try await withCheckedThrowingContinuation { continuation in
            let query = HKStatisticsCollectionQuery(
                quantityType: HKQuantityType(.stepCount),
                quantitySamplePredicate: HKQuery.predicateForSamples(withStart: start, end: end, options: []),
                options: .cumulativeSum, anchorDate: calendar.startOfDay(for: start),
                intervalComponents: DateComponents(calendar: calendar, day: 1)
            )
            query.initialResultsHandler = { _, collection, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var readings: [HealthReading] = []
                collection?.enumerateStatistics(from: start, to: end) { statistics, _ in
                    guard let count = statistics.sumQuantity() else { return }
                    readings.append(HealthReading(
                        id: "steps-\(statistics.startDate.timeIntervalSinceReferenceDate)",
                        metric: .steps, date: statistics.startDate, value: count.doubleValue(for: .count()),
                        source: "苹果健康 · 合并来源"
                    ))
                }
                continuation.resume(returning: readings)
            }
            store.execute(query)
        }
    }
}

private extension HealthMetric {
    var identifier: HKQuantityTypeIdentifier {
        switch self {
        case .weight: .bodyMass
        case .bodyFat: .bodyFatPercentage
        case .steps: .stepCount
        case .restingHeartRate: .restingHeartRate
        case .hrv: .heartRateVariabilitySDNN
        case .heartRate: .heartRate
        }
    }

    var healthKitUnit: HKUnit {
        switch self {
        case .weight: .gramUnit(with: .kilo)
        case .bodyFat: .percent()
        case .steps: .count()
        case .restingHeartRate, .heartRate: .count().unitDivided(by: .minute())
        case .hrv: .secondUnit(with: .milli)
        }
    }
}

private extension HKSample {
    var reviewSource: String {
        guard let model = device?.model, !model.isEmpty, model != sourceRevision.source.name else {
            return sourceRevision.source.name
        }
        return sourceRevision.source.name + " · " + model
    }

    var reviewSourceKey: String {
        [sourceRevision.source.bundleIdentifier, sourceRevision.productType].compactMap { $0 }.joined(separator: "|")
    }
}

private extension HKQuantitySample {
    func reading(_ metric: HealthMetric) -> HealthReading {
        let value = quantity.doubleValue(for: metric.healthKitUnit)
        return HealthReading(
            id: uuid.uuidString, metric: metric, date: startDate,
            value: metric == .bodyFat ? value * 100 : value,
            source: reviewSource, sourceKey: reviewSourceKey,
            isManual: metadata?[HKMetadataKeyWasUserEntered] as? Bool == true
        )
    }
}

private extension HKCategorySample {
    var sleepReading: SleepSample? {
        let phase: SleepPhase
        switch HKCategoryValueSleepAnalysis(rawValue: value) {
        case .inBed: phase = .inBed
        case .awake: phase = .awake
        case .asleepUnspecified: phase = .asleep
        case .asleepCore: phase = .core
        case .asleepDeep: phase = .deep
        case .asleepREM: phase = .rem
        default: return nil
        }
        return SleepSample(id: uuid, start: startDate, end: endDate, phase: phase, source: reviewSource)
    }
}

private extension HKWorkout {
    var workoutReading: WorkoutReading {
        let title: String
        switch workoutActivityType {
        case .walking: title = "步行"
        case .running: title = "跑步"
        case .cycling: title = "骑行"
        case .swimming: title = "游泳"
        case .hiking: title = "徒步"
        case .yoga: title = "瑜伽"
        case .traditionalStrengthTraining, .functionalStrengthTraining: title = "力量训练"
        default: title = "训练 · 类型 \(workoutActivityType.rawValue)"
        }
        return WorkoutReading(id: uuid, start: startDate, end: endDate, duration: duration,
                              title: title, source: reviewSource)
    }
}
#endif
