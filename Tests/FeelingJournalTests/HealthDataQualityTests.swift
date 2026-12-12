import Foundation
import Testing
import FeelingJournal

struct HealthDataQualityTests {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func migratesSingleSourceAndKeepsEachWatchOnPartialFailure() throws {
        let first = HealthReading(id: "1", metric: .heartRate, date: now, value: 70, source: "手表", sourceKey: "A")
        let second = HealthReading(id: "2", metric: .heartRate, date: now.addingTimeInterval(5),
                                   value: 75, source: "手表", sourceKey: "B")
        let older = HealthReading(id: "3", metric: .heartRate, date: now.addingTimeInterval(-20),
                                  value: 65, source: "手表", sourceKey: "A")
        let encoder = JSONEncoder()
        let decoder = JSONDecoder()
        let cache = HealthSnapshotCache(review: HealthReview(), loadedStart: now, savedAt: now)
        var object = try #require(JSONSerialization.jsonObject(with: encoder.encode(cache)) as? [String: Any])
        object["latestSamples"] = try JSONSerialization.jsonObject(with: encoder.encode([HealthMetric.heartRate: first]))
        let legacy = try decoder.decode(HealthDataQuality.self, from: JSONSerialization.data(withJSONObject: object))
        #expect(legacy.latestBySource[.heartRate] == [first])
        let updated = legacy.refreshing(HealthReview(), failed: [], start: now, at: now.addingTimeInterval(10),
                                        observer: true, samples: [older, second, first])
        let restored = try decoder.decode(HealthDataQuality.self, from: encoder.encode(updated))
        let partial = restored.refreshing(HealthReview(), failed: [.metric(.heartRate)], start: now,
                                          at: now.addingTimeInterval(20), observer: false)
        #expect(partial.latestBySource[.heartRate] == [second, first])
        #expect(partial.receipts[first.id]?.observer == true)
        #expect(partial.receipts[second.id]?.observer == true)
        #expect(partial.receipts[older.id] == nil)
    }

    @Test func repeatedImportKeepsFirstReceiptAndDistinctDays() throws {
        let old = now.addingTimeInterval(-86400 * 3)
        let zero = HealthReading(id: "1", metric: .steps, date: old, value: 0, source: "手机")
        let second = HealthReading(id: "2", metric: .steps, date: old, value: 10, source: "手表")
        let review = HealthReview(readings: [zero, zero, second])
        let first = HealthDataQuality().refreshing(review, failed: [], start: old, at: now, observer: true)
        let data = try JSONEncoder().encode(first)
        #expect(try JSONDecoder().decode(HealthSnapshotCache.self, from: data).readings.count == 2)
        let updated = try JSONDecoder().decode(HealthDataQuality.self, from: data)
            .refreshing(review, failed: [], start: old, at: now.addingTimeInterval(20), observer: false)
        #expect(updated.receipts["1"]?.at == now)
        #expect(updated.receipts["1"]?.observer == true)
        let range = old..<now
        #expect(review.coveredDays(.metric(.steps), in: range, calendar: .current) == 1)
        #expect(review.coveredDays(.metric(.heartRate), in: range, calendar: .current) == 0)
    }

    @Test func partialFailureRestoresOnlyFailedItemsFromLegacySnapshot() throws {
        let weight = HealthReading(id: "w", metric: .weight, date: now, value: 65, source: "秤")
        let steps = HealthReading(id: "s", metric: .steps, date: now, value: 0, source: "手机")
        let old = HealthSnapshotCache(review: HealthReview(readings: [weight, steps]), loadedStart: now, savedAt: now)
        let restored = try JSONDecoder().decode(HealthDataQuality.self, from: JSONEncoder().encode(old))
        let updated = restored.refreshing(HealthReview(), failed: [.metric(.weight)], start: now,
                                          at: now.addingTimeInterval(300), observer: false)
        #expect(updated.cache.readings == [weight])
        #expect(updated.lastSuccess[.metric(.weight)] == nil)
        #expect(updated.lastSuccess[.metric(.steps)] == now.addingTimeInterval(300))
        let retry = updated.refreshing(HealthReview(), failed: [], start: now, at: now.addingTimeInterval(400), observer: false)
        #expect(retry.cache.readings.isEmpty)
    }
}
