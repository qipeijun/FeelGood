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

    /// 只判断是否还有项目需要询问，不能据此判断某项读取权限是否已开启。
    func authorizationRequestStatus() async -> HKAuthorizationRequestStatus {
        await withCheckedContinuation { continuation in
            store.getRequestStatusForAuthorization(toShare: [], read: Set(types.map { $0 as HKObjectType })) { status, error in
                if let error {
                    Diagnostics.failure("健康授权状态查询失败", batch: UUID(), error: error)
                }
                continuation.resume(returning: status)
            }
        }
    }

    /// HealthKit 的完成块只转交一次，由主线程在本轮更新结束后调用。
    struct Delivery: @unchecked Sendable {
        let finish: () -> Void
    }

    func observeChanges(_ invalidate: @escaping @Sendable (Bool, Delivery) -> Void,
                        registration: @escaping @Sendable (String, Bool) -> Void) {
        lock.lock()
        if observers.isEmpty {
            observers = types.map { type in
                let affectsStress = type == sleepType || type == workoutType ||
                    type == HKQuantityType(.heartRate) || type == HKQuantityType(.heartRateVariabilitySDNN)
                let query = HKObserverQuery(sampleType: type, predicate: nil) { _, completion, error in
                    if let error {
                        Diagnostics.failure("健康数据监听失败", batch: UUID(), error: error)
                        registration(type.identifier, false)
                        completion()
                        return
                    }
                    invalidate(affectsStress, Delivery(finish: completion))
                }
                store.execute(query)
                return query
            }
        }
        lock.unlock()
        for type in types {
            store.enableBackgroundDelivery(for: type, frequency: .immediate) { enabled, error in
                if let error {
                    Diagnostics.failure("健康后台投递注册失败", batch: UUID(), error: error)
                }
                registration(type.identifier, enabled && error == nil)
            }
        }
    }


    /// 并发在后台加载窗口内健康记录：各维度独立容错（单项失败不连坐丢弃睡眠等其他数据）；心率与步数采用系统级按日统计。
    func load(from start: Date, to end: Date, calendar: Calendar,
              previous: HealthDataQuality, observer: Bool) async -> HealthDataQuality {
        let batch = UUID()
        Diagnostics.event("健康数据读取开始", batch: batch)
        let sampleStart = calendar.date(byAdding: .day, value: -1, to: start) ?? start

        async let sleepTask = resilient(batch: batch, label: "睡眠") {
            try await self.sleepSamples(start: sampleStart, end: end)
        }
        async let workoutsTask = resilient(batch: batch, label: "训练") {
            try await self.workoutSamples(start: sampleStart, end: end)
        }
        async let stepsTask = resilient(batch: batch, label: "步数") {
            try await self.daySteps(start: start, end: end, calendar: calendar)
        }
        async let heartRateTask = resilient(batch: batch, label: "心率") {
            try await self.dayHeartRate(start: start, end: end, calendar: calendar)
        }
        async let weightTask = resilient(batch: batch, label: "体重") {
            try await self.quantitySamples(.weight, start: sampleStart, end: end)
        }
        async let bodyFatTask = resilient(batch: batch, label: "体脂率") {
            try await self.quantitySamples(.bodyFat, start: sampleStart, end: end)
        }
        async let restingHRTask = resilient(batch: batch, label: "静息心率") {
            try await self.quantitySamples(.restingHeartRate, start: sampleStart, end: end)
        }
        async let hrvTask = resilient(batch: batch, label: "HRV") {
            try await self.quantitySamples(.hrv, start: sampleStart, end: end)
        }

        let recentStart = calendar.date(byAdding: .day, value: -27, to: calendar.startOfDay(for: end)) ?? start
        async let lastSteps = resilient(batch: batch, label: "最近步数") {
            try await self.latestBySource(.steps, start: recentStart, end: end)
        }
        async let lastHeart = resilient(batch: batch, label: "最近心率") {
            try await self.latestBySource(.heartRate, start: recentStart, end: end)
        }
        let results = await (
            sleepTask, workoutsTask, stepsTask, heartRateTask,
            weightTask, bodyFatTask, restingHRTask, hrvTask, lastSteps, lastHeart
        )
        let success: [HealthItem: Bool] = [
            .sleep: results.0.succeeded, .workouts: results.1.succeeded,
            .metric(.steps): results.2.succeeded && results.8.succeeded,
            .metric(.heartRate): results.3.succeeded && results.9.succeeded,
            .metric(.weight): results.4.succeeded, .metric(.bodyFat): results.5.succeeded,
            .metric(.restingHeartRate): results.6.succeeded, .metric(.hrv): results.7.succeeded
        ]

        let sleep = results.0.value
        let workouts = results.1.value
        let readings = results.2.value
            + results.3.value
            + results.4.value
            + results.5.value
            + results.6.value
            + results.7.value

        let review = HealthReview(sleep: sleep, readings: readings, workouts: workouts)
        Diagnostics.event("健康数据读取完成", batch: batch, count: review.sleep.count + review.readings.count + review.workouts.count)
        Diagnostics.event("健康数据排除无效或重复项", batch: batch, count: readings.count + workouts.count - review.readings.count - review.workouts.count)
        return previous.refreshing(review, failed: Set(success.filter { !$0.value }.keys),
                                   start: start, at: Date(), observer: observer,
                                   samples: results.8.value + results.9.value)
    }

    private func resilient<T: Sendable>(
        batch: UUID,
        label: String,
        operation: () async throws -> [T]
    ) async -> (value: [T], succeeded: Bool) {
        do {
            return (try await operation(), true)
        } catch {
            Diagnostics.failure("健康维度读取降级（\(label)）", batch: batch, error: error)
            return ([], false)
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

    /// 仅枚举近期有记录的来源，每个来源限取一条，不拉取整段心率明细。
    private func latestBySource(_ metric: HealthMetric, start: Date, end: Date) async throws -> [HealthReading] {
        let type = HKQuantityType(metric.identifier)
        let interval = HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate)
        let sources: Set<HKSource> = try await withCheckedThrowingContinuation { continuation in
            let query = HKSourceQuery(sampleType: type, samplePredicate: interval) { _, sources, error in
                if let error { continuation.resume(throwing: error) }
                else { continuation.resume(returning: sources ?? []) }
            }
            store.execute(query)
        }
        var latest: [HealthReading] = []
        for source in sources {
            latest += try await quantitySamples(metric, start: start, end: end, source: source)
        }
        return latest
    }

    /// 仅在睡眠详情请求时加载；首页继续使用日汇总。
    func nightReadings(in interval: DateInterval) async -> NightReadings {
        let batch = UUID()
        let start = interval.start.addingTimeInterval(-NightReadings.margin)
        let end = interval.end.addingTimeInterval(NightReadings.margin)
        async let pulse = resilient(batch: batch, label: "夜间心率") {
            try await self.quantitySamples(.heartRate, start: start, end: end)
        }
        async let variability = resilient(batch: batch, label: "夜间 HRV") {
            try await self.quantitySamples(.hrv, start: start, end: end)
        }
        let (heart, hrv) = await (pulse, variability)
        var failed = Set<HealthMetric>()
        if !heart.succeeded { failed.insert(.heartRate) }
        if !hrv.succeeded { failed.insert(.hrv) }
        return NightReadings(interval: interval, readings: heart.value + hrv.value, failed: failed)
    }

    // 可选项由本人逐项发起，不加入首次授权和后台批量刷新。
    func vital(_ metric: SleepVital, range: DateInterval) async throws -> SleepVitals {
        let id: HKQuantityTypeIdentifier = switch metric {
        case .respiration: .respiratoryRate
        case .oxygen: .oxygenSaturation
        case .temperature: .appleSleepingWristTemperature
        }
        let type = HKQuantityType(id)
        try await store.requestAuthorization(toShare: [], read: [type])
        return try await samples(type, start: range.start, end: range.end) { rows in
            let unit: HKUnit = switch metric {
            case .respiration: .count().unitDivided(by: .minute())
            case .oxygen: .percent()
            case .temperature: .degreeCelsius()
            }
            return SleepVitals(metric: metric, points: rows.compactMap { row in
                guard let q = row as? HKQuantitySample,
                      q.metadata?[HKMetadataKeyWasUserEntered] as? Bool != true else { return nil }
                return SleepVitalPoint(id: q.uuid, date: q.startDate,
                                       value: metric.displayValue(q.quantity.doubleValue(for: unit)), source: q.reviewSourceKey, sourceName: q.reviewSource)
            })
        }
    }

    private func quantitySamples(_ metric: HealthMetric, start: Date, end: Date,
                                 source: HKSource? = nil) async throws -> [HealthReading] {
        let type = HKQuantityType(metric.identifier)
        return try await samples(type, start: start, end: end, source: source) { samples in
            samples.compactMap { ($0 as? HKQuantitySample)?.reading(metric) }
        }
    }

    private func samples<T: Sendable>(
        _ type: HKSampleType, start: Date, end: Date, source: HKSource? = nil,
        map: @escaping @Sendable ([HKSample]) -> T
    ) async throws -> T {
        let latestOnly = source != nil
        let interval = HKQuery.predicateForSamples(withStart: start, end: end, options: latestOnly ? .strictStartDate : [])
        let predicate: NSPredicate
        if let source {
            predicate = NSCompoundPredicate(andPredicateWithSubpredicates: [interval, HKQuery.predicateForObjects(from: source)])
        } else {
            predicate = interval
        }
        return try await withCheckedThrowingContinuation { continuation in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
            let query = HKSampleQuery(sampleType: type, predicate: predicate, limit: latestOnly ? 1 : HKObjectQueryNoLimit,
                                      sortDescriptors: latestOnly ? [sort] : nil) {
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
        [sourceRevision.source.bundleIdentifier, sourceRevision.productType, device?.localIdentifier]
            .compactMap { $0 }.joined(separator: "|")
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
        let measured = sourceRevision.productType?.hasPrefix("Watch") == true
            && metadata?[HKMetadataKeyWasUserEntered] as? Bool != true
        return SleepSample(id: uuid, start: startDate, end: endDate, phase: phase,
                           source: reviewSource, watchMeasurement: measured)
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
