import Foundation
import Testing
import FeelingJournal

struct PerformanceAndAggregationTests {
    private var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = .gmt
        return cal
    }

    private func day(_ offsetFromBase: Int, hour: Int = 8, minute: Int = 0) throws -> Date {
        let base = try #require(calendar.date(from: DateComponents(year: 2026, month: 1, day: 1, hour: hour, minute: minute)))
        return try #require(calendar.date(byAdding: .day, value: offsetFromBase, to: base))
    }

    @Test func trendAggregationCompressesQuarterAndYearWithoutZeroFillingMissingDays() throws {
        let quarterDays = try (0..<90).map { try day($0, hour: 0) }
        // 仅每隔一天有步数记录，共 45 个有效日。
        let stepReadings = try (0..<90).compactMap { idx -> HealthReading? in
            guard idx % 2 == 0 else { return nil }
            return HealthReading(
                id: "step-\(idx)",
                metric: .steps,
                date: try day(idx, hour: 12),
                value: Double(6000 + idx * 20),
                source: "Apple Watch"
            )
        }

        let quarter = TrendAggregation.metricSeries(
            metric: .steps,
            days: quarterDays,
            granularity: TrendGranularity.recommended(forWindowDays: 90),
            readings: stepReadings,
            calendar: calendar
        )
        #expect(TrendGranularity.recommended(forWindowDays: 90) == .week)
        #expect(quarter.buckets.count <= 14)
        #expect(quarter.stats?.validDays == 45)
        #expect(quarter.stats?.totalDays == 90)
        // 缺测日未归零，因此最低值必等于首个有效日 6000。
        #expect(quarter.stats?.minValue == 6000)

        let yearDays = try (0..<365).map { try day($0, hour: 0) }
        let yearReadings = try (0..<365).map { idx in
            HealthReading(
                id: "hrv-\(idx)",
                metric: .hrv,
                date: try day(idx, hour: 7),
                value: Double(45 + (idx % 20)),
                source: "Apple Watch"
            )
        }
        let year = TrendAggregation.metricSeries(
            metric: .hrv,
            days: yearDays,
            granularity: TrendGranularity.recommended(forWindowDays: 365),
            readings: yearReadings,
            calendar: calendar
        )
        #expect(TrendGranularity.recommended(forWindowDays: 365) == .month)
        #expect(year.buckets.count == 12)
        #expect(year.stats?.validDays == 365)
    }

    @Test func timelineFoldsHighFrequencyHeartRateAndMultipleHRVSamples() throws {
        let targetDay = try day(10, hour: 0)
        // 200 条单日原始心率样本应折叠为 1 条摘要节点。
        let hrSamples = try (0..<200).map { idx in
            let ts = try #require(calendar.date(byAdding: .minute, value: idx * 5, to: targetDay))
            return HealthReading(
                id: "hr-\(idx)",
                metric: .heartRate,
                date: ts,
                value: Double(58 + (idx % 55)),
                source: "Apple Watch"
            )
        }
        // 4 条 HRV 样本应折叠为 1 条可展开摘要节点并保留明细。
        let hrvSamples = try [8, 11, 15, 20].enumerated().map { idx, hour in
            HealthReading(
                id: "hrv-\(idx)",
                metric: .hrv,
                date: try day(10, hour: hour),
                value: Double(42 + idx * 6),
                source: "Apple Watch"
            )
        }

        let health = HealthReview(readings: hrSamples + hrvSamples)
        let index = HealthDayIndex(health: health, calendar: calendar)
        let events = TimelineEvent.buildDay(
            targetDay,
            sleep: SleepReview.day(targetDay, samples: [], naps: [], calendar: calendar),
            health: health,
            entries: [],
            calendar: calendar,
            dayIndex: index
        )

        #expect(events.count == 2)
        let summaries = events.compactMap { event -> DailyCardiacSummary? in
            if case .cardiacSummary(let s) = event.payload { return s }
            return nil
        }
        #expect(summaries.count == 2)
        let hrSummary = try #require(summaries.first { $0.metric == .heartRate })
        #expect(hrSummary.sampleCount == 200)
        #expect(hrSummary.minValue == 58)
        #expect(hrSummary.maxValue == 112)

        let hrvSummary = try #require(summaries.first { $0.metric == .hrv })
        #expect(hrvSummary.sampleCount == 4)
        #expect(hrvSummary.samples.count == 4)
        #expect(hrvSummary.minValue == 42)
        #expect(hrvSummary.maxValue == 60)
    }

    @Test func baselineGaugeMapsBelowWithinAndAboveStates() throws {
        let readings = try (0..<10).map { idx in
            HealthReading(id: "g-\(idx)", metric: .hrv, date: try day(idx, hour: 7), value: Double(40 + idx * 2), source: "Apple Watch")
        }
        let band = try #require(CardiacRangeBand.build(metric: .hrv, endingOn: try day(10, hour: 8), readings: readings, calendar: calendar))
        let low = BaselineGauge.build(value: band.lower - 10, band: band)
        let mid = BaselineGauge.build(value: band.median, band: band)
        let high = BaselineGauge.build(value: band.upper + 10, band: band)

        #expect(low.status == .below)
        #expect(mid.status == .within)
        #expect(high.status == .above)
        #expect(low.normalizedPosition < mid.normalizedPosition)
        #expect(mid.normalizedPosition < high.normalizedPosition)
        #expect(low.bandStart < low.bandEnd)
    }

    @Test func weeklyRhythmMatrixAlignsFourDimensionsAndPrefersAllDayMood() throws {
        let days = try (0..<7).map { try day($0, hour: 0) }
        let sleepSample = SleepSample(
            id: UUID(),
            start: try day(0, hour: 23),
            end: try day(1, hour: 6, minute: 30),
            phase: .core,
            source: "Apple Watch"
        )
        let sleepIndex = SleepReview(samples: [sleepSample], naps: [])
        let stepReading = HealthReading(id: "s1", metric: .steps, date: try day(1, hour: 10), value: 8200, source: "Apple Watch")
        let workout = WorkoutReading(id: UUID(), start: try day(1, hour: 18), end: try day(1, hour: 18, minute: 30), duration: 1800, title: "跑步", source: "Apple Watch")
        let health = HealthReview(sleep: [sleepSample], readings: [stepReading], workouts: [workout])
        let dayIndex = HealthDayIndex(health: health, calendar: calendar)

        let entries = [
            FeelingEntry(feeling: .lowMood, occurredAt: try day(1, hour: 10), recordedAt: try day(1, hour: 10), note: "", allDay: false),
            FeelingEntry(feeling: .happy, occurredAt: try day(1, hour: 21), recordedAt: try day(1, hour: 21), note: "", allDay: true),
            FeelingEntry(feeling: .pressureMid, occurredAt: try day(1, hour: 15), recordedAt: try day(1, hour: 15), note: "")
        ]

        let matrix = WeeklyRhythmDay.buildWeek(
            days: days,
            sleepOn: { sleepIndex.day($0, calendar: calendar) },
            dayIndex: dayIndex,
            entries: entries,
            calendar: calendar
        )
        #expect(matrix.count == 7)
        #expect(matrix[0].sleepDuration == nil)
        #expect(matrix[1].sleepDuration == 7.5 * 3600)
        #expect(matrix[1].mood == .happy)
        #expect(matrix[1].pressure == .pressureMid)
        #expect(matrix[1].steps == 8200)
        #expect(matrix[1].hasWorkout == true)
    }

    @Test func legacyHealthReadingJSONDecodesWithoutOptionalRangeFields() throws {
        let json = """
        {
          "id": "legacy-1",
          "metric": "weight",
          "date": 788918400,
          "value": 71.5,
          "source": "Keep",
          "sourceKey": "com.gotokeep.keep",
          "isManual": false
        }
        """
        let decoded = try JSONDecoder().decode(HealthReading.self, from: Data(json.utf8))
        #expect(decoded.id == "legacy-1")
        #expect(decoded.value == 71.5)
        #expect(decoded.minValue == nil)
        #expect(decoded.maxValue == nil)
        #expect(decoded.sampleCount == nil)
    }

    @Test func healthSnapshotCacheRoundTripsThroughProtectedLocalFile() throws {
        let dir = FileManager.default.temporaryDirectory.appending(path: "fg-snap-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = LocalFile<HealthSnapshotCache>(dir.appending(path: "health-snapshot-cache.json"), protected: true)

        let wake = try day(20, hour: 7)
        let sleep = SleepSample(id: UUID(), start: wake.addingTimeInterval(-7 * 3600), end: wake, phase: .core, source: "Apple Watch")
        let hr = HealthReading(
            id: "hr-day-20", metric: .heartRate, date: wake, value: 68,
            source: "苹果健康 · 日心率汇总", minValue: 52, maxValue: 108
        )
        let workout = WorkoutReading(id: UUID(), start: wake.addingTimeInterval(3600), end: wake.addingTimeInterval(5400), duration: 1800, title: "步行", source: "Apple Watch")
        let review = HealthReview(sleep: [sleep], readings: [hr], workouts: [workout])
        let expectedStart = try day(0, hour: 0)

        try file.save(HealthSnapshotCache(review: review, loadedStart: expectedStart))
        let restored = try #require(try file.load())
        #expect(restored.loadedStart == expectedStart)
        #expect(restored.review.sleep.count == 1)
        #expect(restored.review.readings.first?.minValue == 52)
        #expect(restored.review.readings.first?.maxValue == 108)
        #expect(restored.review.workouts.count == 1)
    }

    @Test func fullYearDenseDatasetAggregatesWellUnderBudget() throws {
        var sleepSamples: [SleepSample] = []
        var readings: [HealthReading] = []
        var workouts: [WorkoutReading] = []
        var entries: [FeelingEntry] = []

        for idx in 0..<365 {
            let wake = try day(idx, hour: 7)
            sleepSamples.append(SleepSample(id: UUID(), start: wake.addingTimeInterval(-7 * 3600), end: wake.addingTimeInterval(-5 * 3600), phase: .deep, source: "Apple Watch"))
            sleepSamples.append(SleepSample(id: UUID(), start: wake.addingTimeInterval(-5 * 3600), end: wake.addingTimeInterval(-2 * 3600), phase: .core, source: "Apple Watch"))
            sleepSamples.append(SleepSample(id: UUID(), start: wake.addingTimeInterval(-2 * 3600), end: wake, phase: .rem, source: "Apple Watch"))

            readings.append(HealthReading(id: "w-\(idx)", metric: .weight, date: wake, value: 70.0 + Double(idx % 5) * 0.2, source: "Keep"))
            readings.append(HealthReading(id: "st-\(idx)", metric: .steps, date: wake.addingTimeInterval(3600 * 6), value: Double(6500 + (idx % 10) * 400), source: "Apple Watch"))
            readings.append(HealthReading(
                id: "hr-day-\(idx)", metric: .heartRate, date: wake.addingTimeInterval(3600 * 12),
                value: 72, source: "苹果健康日统计", sourceKey: "healthkit-daily-hr",
                minValue: 54, maxValue: 118, sampleCount: 1
            ))
            for slot in 0..<4 {
                readings.append(HealthReading(id: "hrv-\(idx)-\(slot)", metric: .hrv, date: wake.addingTimeInterval(Double(slot) * 3600 * 4), value: Double(45 + (idx + slot) % 15), source: "Apple Watch"))
            }
            if idx % 3 == 0 {
                workouts.append(WorkoutReading(id: UUID(), start: wake.addingTimeInterval(3600 * 11), end: wake.addingTimeInterval(3600 * 11 + 1800), duration: 1800, title: "跑步", source: "Apple Watch"))
            }
            if idx % 2 == 0 {
                entries.append(FeelingEntry(feeling: .pressureMid, occurredAt: wake.addingTimeInterval(3600 * 8), recordedAt: wake.addingTimeInterval(3600 * 8), note: ""))
            }
        }

        let startClock = Date()
        let health = HealthReview(sleep: sleepSamples, readings: readings, workouts: workouts)
        let sleepIndex = SleepReview(samples: health.sleep, naps: [])
        let dayIndex = HealthDayIndex(health: health, calendar: calendar)
        let allDays = try (0..<365).map { try day($0, hour: 0) }
        let lastDay = try #require(allDays.last)

        let weightAvgs = health.weightAverages(on: allDays, calendar: calendar)
        let sleepYear = TrendAggregation.sleepSeries(days: allDays, granularity: .month, sleepOn: { sleepIndex.day($0, calendar: calendar) }, calendar: calendar)
        let hrvYear = TrendAggregation.metricSeries(metric: .hrv, days: allDays, granularity: .month, readings: dayIndex.readings(for: .hrv), calendar: calendar)
        let snapshot = TodaySnapshot.build(
            today: lastDay,
            sleep: sleepIndex.day(lastDay, calendar: calendar),
            health: health,
            entries: entries,
            calendar: calendar,
            dayIndex: dayIndex,
            sleepIndex: sleepIndex
        )
        let elapsed = Date().timeIntervalSince(startClock)

        #expect(weightAvgs.count == 365)
        #expect(sleepYear.buckets.count == 12)
        #expect(hrvYear.buckets.count == 12)
        #expect(snapshot.latestWeight != nil)
        #expect(snapshot.sleepDeltaFromSevenDayMean != nil)
        #expect(snapshot.hrvBaselineGauge != nil)
        #expect(elapsed < 1.5, "365-day full indexing + aggregation took \(elapsed)s")
    }
}
