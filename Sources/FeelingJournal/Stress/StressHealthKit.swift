import Foundation

/// 独立于长期图表的日内原始读数。每次查询使用同一份活动区间。
public struct StressInput: Sendable {
    public let samples: [StressSample]
    public let received: Date
    let recovery: TimeInterval

    public init(readings: [StressSample], received: Date, workouts: [DateInterval],
                sleep: [DateInterval], practices: [DateInterval], recovery: TimeInterval) {
        self.received = received
        self.recovery = recovery
        samples = readings.filter { $0.measured <= received }.map { sample in
            let date = sample.measured
            func overlaps(_ interval: DateInterval) -> Bool { interval.start <= date && date < interval.end }
            let context: StressContext
            if workouts.contains(where: overlaps) { context = .exercise }
            else if workouts.contains(where: { date >= $0.end && date.timeIntervalSince($0.end) < recovery }) {
                context = .recovery
            } else if sleep.contains(where: overlaps) { context = .asleep }
            else if practices.contains(where: overlaps) { context = .practice }
            else { context = sample.context }
            return sample.observed(at: received, context: context)
        }
    }
}

#if os(iOS)
import HealthKit

/// 调用前沿用应用已有授权；各查询全部成功后才可提交新的区间快照。
public struct StressHealthKit {
    private let store = HKHealthStore()

    public init() {}

    public func read(interval: DateInterval, calendar: Calendar, recovery: TimeInterval,
                     practices: [DateInterval]) async throws -> StressInput {
        let start = calendar.date(byAdding: .day, value: -28, to: calendar.startOfDay(for: interval.start))!
        let end = min(Date(), interval.end)
        let workouts = try await query(HKObjectType.workoutType(), from: start.addingTimeInterval(-max(0, recovery)),
                                       to: end) { sample in
            DateInterval(start: sample.startDate, end: sample.endDate)
        }
        let sleep: [DateInterval] = try await query(HKCategoryType(.sleepAnalysis), from: start, to: end) { sample in
            guard let category = sample as? HKCategorySample else { return nil }
            switch HKCategoryValueSleepAnalysis(rawValue: category.value) {
            case .asleepUnspecified, .asleepCore, .asleepDeep, .asleepREM:
                return DateInterval(start: sample.startDate, end: sample.endDate)
            default: return nil
            }
        }
        var readings: [StressSample] = []
        for metric in [StressMetric.pulse, .sdnn] {
            let type = HKQuantityType(metric == .pulse ? .heartRate : .heartRateVariabilitySDNN)
            let batch: [StressSample] = try await query(type, from: start, to: end) { item in
                guard let sample = item as? HKQuantitySample,
                      sample.metadata?[HKMetadataKeyWasUserEntered] as? Bool != true,
                      let product = sample.sourceRevision.productType, product.hasPrefix("Watch"),
                      sample.endDate >= start, sample.endDate < end else { return nil }
                let source = sample.sourceRevision.source.bundleIdentifier + ":" + product
                let unit = metric == .pulse ? HKUnit.count().unitDivided(by: .minute()) : HKUnit.secondUnit(with: .milli)
                let motion = (sample.metadata?[HKMetadataKeyHeartRateMotionContext] as? NSNumber)?.intValue
                let context: StressContext
                switch motion {
                case 1: context = .still // HealthKit 明确标记静止
                case 2: context = .exercise // HealthKit 明确标记活动中
                default: context = .unknown
                }
                return StressSample(id: sample.uuid, source: source, metric: metric,
                                    value: sample.quantity.doubleValue(for: unit), measured: sample.endDate,
                                    received: Date(), context: context)
            }
            readings.append(contentsOf: batch)
        }
        return StressInput(readings: readings, received: Date(), workouts: workouts, sleep: sleep,
                           practices: practices, recovery: recovery)
    }

    private func query<T: Sendable>(_ type: HKSampleType, from: Date, to: Date,
                                    map: @escaping @Sendable (HKSample) -> T?) async throws -> [T] {
        let predicate = HKQuery.predicateForSamples(withStart: from, end: to, options: [])
        return try await withCheckedThrowingContinuation { continuation in
            let query = HKSampleQuery(sampleType: type, predicate: predicate,
                                      limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error { continuation.resume(throwing: error) }
                else if let samples { continuation.resume(returning: samples.compactMap(map)) }
                else { continuation.resume(throwing: CocoaError(.fileReadUnknown)) }
            }
            store.execute(query)
        }
    }
}
#endif
