#if os(iOS)
import Foundation
import HealthKit
import FeelingJournal

/// 低能耗后台 HealthKit 读取器：脱离主线程并发拉取，步数与心率均采用系统级按日聚合查询。
final class HealthKitImport: @unchecked Sendable {
    private let store = HKHealthStore()
    private let sleepType = HKCategoryType(.sleepAnalysis)
    private let workoutType = HKObjectType.workoutType()
    private let lock = NSLock()
    private var observers: [HKObserverQuery] = []

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var types: [HKSampleType] {
        [sleepType, workoutType] + HealthMetric.allCases.map { HKQuantityType($0.identifier) }
    }

    func requestReadAccess() async throws {
        try await store.requestAuthorization(toShare: [], read: Set(types.map { $0 as HKObjectType }))
    }

    func observeChanges(_ invalidate: @escaping @Sendable () -> Void) {
        lock.lock()
        guard observers.isEmpty else {
            lock.unlock()
            return
        }
        let created = types.map { type in
            let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                defer { completion() }
                if let error {
                    Diagnostics.failure("健康数据监听失败", batch: UUID(), error: error)
                    return
                }
                invalidate()
            }
            store.execute(query)
            return query
        }
        observers = created
        lock.unlock()
    }

    /// 并发在后台加载窗口内健康记录：心率与步数使用系统级按日统计，避免拉取数十万条裸心率样本阻塞主线程与耗电。
    func load(from start: Date, to end: Date, calendar: Calendar) async throws -> HealthReview {
        let batch = UUID()
        Diagnostics.event("健康数据读取开始", batch: batch)
        let sampleStart = calendar.date(byAdding: .day, value: -1, to: start) ?? start

        do {
            async let sleepTask = sleepSamples(start: sampleStart, end: end)
            async let workoutsTask = workoutSamples(start: sampleStart, end: end)
            async let stepsTask = daySteps(start: start, end: end, calendar: calendar)
            async let heartRateTask = dayHeartRate(start: start, end: end, calendar: calendar)
            async let weightTask = quantitySamples(.weight, start: sampleStart, end: end)
            async let bodyFatTask = quantitySamples(.bodyFat, start: sampleStart, end: end)
            async let restingHRTask = quantitySamples(.restingHeartRate, start: sampleStart, end: end)
            async let hrvTask = quantitySamples(.hrv, start: sampleStart, end: end)

            let sleep = try await sleepTask
            let workouts = try await workoutsTask
            let readings = try await stepsTask
                + heartRateTask
                + weightTask
                + bodyFatTask
                + restingHRTask
                + hrvTask

            let review = HealthReview(sleep: sleep, readings: readings, workouts: workouts)
            Diagnostics.event("健康数据读取完成", batch: batch, count: review.sleep.count + review.readings.count + review.workouts.count)
            Diagnostics.event("健康数据排除无效或重复项", batch: batch, count: readings.count + workouts.count - review.readings.count - review.workouts.count)
            return review
        } catch {
            Diagnostics.failure("健康数据读取失败", batch: batch, error: error)
            throw error
        }
    }

    private func sleepSamples(start: Date, end: Date) async throws -> [SleepSample] {
        try await samples(HKCategoryType(.sleepAnalysis), start: start, end: end) { samples in
            samples.compactMap { ($0 as? HKCategorySample)?.sleepReading }
        }
    }

    private func workoutSamples(start: Date, end: Date) async throws -> [WorkoutReading] {
        try await samples(HKObjectType.workoutType(), start: start, end: end) { samples in
            samples.compactMap { ($0 as? HKWorkout)?.workoutReading }
        }
    }

    private func quantitySamples(_ metric: HealthMetric, start: Date, end: Date) async throws -> [HealthReading] {
        let type = HKQuantityType(metric.identifier)
        return try await samples(type, start: start, end: end) { samples in
            samples.compactMap { ($0 as? HKQuantitySample)?.reading(metric) }
        }
    }

    private func samples<T: Sendable>(
        _ type: HKSampleType, start: Date, end: Date, map: @escaping @Sendable ([HKSample]) -> T
    ) async throws -> T {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end, options: [])
        return try await withCheckedThrowingContinuation { continuation in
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
                options: .cumulativeSum,
                anchorDate: calendar.startOfDay(for: start),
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
                        metric: .steps,
                        date: statistics.startDate,
                        value: count.doubleValue(for: .count()),
                        source: "苹果健康 · 合并来源"
                    ))
                }
                continuation.resume(returning: readings)
            }
            store.execute(query)
        }
    }

    /// 系统级按日心率聚合（均值 + 最低 + 最高），保留单日心率摘要功能同时避免读取几十万条裸心率。
    private func dayHeartRate(start: Date, end: Date, calendar: Calendar) async throws -> [HealthReading] {
        try await withCheckedThrowingContinuation { continuation in
            let bpmUnit = HKUnit.count().unitDivided(by: .minute())
            let query = HKStatisticsCollectionQuery(
                quantityType: HKQuantityType(.heartRate),
                quantitySamplePredicate: HKQuery.predicateForSamples(withStart: start, end: end, options: []),
                options: [.discreteAverage, .discreteMin, .discreteMax],
                anchorDate: calendar.startOfDay(for: start),
                intervalComponents: DateComponents(calendar: calendar, day: 1)
            )
            query.initialResultsHandler = { _, collection, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }
                var readings: [HealthReading] = []
                collection?.enumerateStatistics(from: start, to: end) { statistics, _ in
                    guard let avg = statistics.averageQuantity()?.doubleValue(for: bpmUnit) else { return }
                    let minV = statistics.minimumQuantity()?.doubleValue(for: bpmUnit)
                    let maxV = statistics.maximumQuantity()?.doubleValue(for: bpmUnit)
                    let anchorTime = calendar.date(byAdding: .hour, value: 12, to: statistics.startDate) ?? statistics.startDate
                    readings.append(HealthReading(
                        id: "hr-day-\(statistics.startDate.timeIntervalSinceReferenceDate)",
                        metric: .heartRate,
                        date: anchorTime,
                        value: avg,
                        source: "苹果健康 · 日心率汇总",
                        sourceKey: "apple-health-hr-daily",
                        isManual: false,
                        minValue: minV,
                        maxValue: maxV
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
