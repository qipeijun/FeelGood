import Foundation

public struct PeriodReview {
    public let days: [Date]
    public let health: HealthReview
    public let naps: [Nap]
    public let entries: [FeelingEntry]
    public let calendar: Calendar
    private let sleepIndex: SleepReview

    public init(
        days: [Date],
        health: HealthReview,
        naps: [Nap],
        entries: [FeelingEntry],
        calendar: Calendar,
        sleepIndex: SleepReview? = nil
    ) {
        self.days = days
        self.health = health
        self.naps = naps
        self.entries = entries
        self.calendar = calendar
        self.sleepIndex = sleepIndex ?? SleepReview(samples: health.sleep, naps: naps, calendar: calendar, edits: health.sleepEdits)
    }

    public func reportedDates(_ feeling: Feeling, allDay: Bool = false) -> [Date] {
        let matches = entries.filter {
            $0.feeling == feeling && (($0.allDay == true) == allDay)
        }
        let dates = Set(matches.map { calendar.startOfDay(for: $0.occurredAt) })
        return days.filter { dates.contains($0) }
    }

    public func feedback(on day: Date, kind: FeelingKind, allDay: Bool) -> [FeelingEntry] {
        entries.filter {
            $0.feeling.descriptor.kind == kind && ($0.allDay == true) == allDay &&
                calendar.isDate($0.occurredAt, inSameDayAs: day)
        }.sorted { $0.occurredAt < $1.occurredAt }
    }

    public func feedbackDates(_ kind: FeelingKind, allDay: Bool = false) -> [Date] {
        let matches = entries.filter {
            $0.feeling.descriptor.kind == kind && (($0.allDay == true) == allDay)
        }
        let dates = Set(matches.map { calendar.startOfDay(for: $0.occurredAt) })
        return days.filter { dates.contains($0) }
    }

    public func readingDates(_ metric: HealthMetric) -> [Date] {
        let dates = Set(health.readings.filter { $0.metric == metric }.map { calendar.startOfDay(for: $0.date) })
        return days.filter { dates.contains($0) }
    }

    public func readings(_ metric: HealthMetric) -> [HealthReading] {
        let dates = Set(days)
        return health.readings.filter { $0.metric == metric && dates.contains(calendar.startOfDay(for: $0.date)) }
    }

    public func dailyMean(_ metric: HealthMetric, sourceKey: String? = nil) -> (mean: Double, count: Int)? {
        let selected = readings(metric).filter { sourceKey == nil || $0.sourceKey == sourceKey }
        let groups = Dictionary(grouping: selected) { calendar.startOfDay(for: $0.date) }
        let values = groups.values.compactMap { readings -> Double? in
            if metric == .weight || metric == .bodyFat {
                return readings.min {
                    $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date
                }?.value
            }
            return readings.reduce(0) { $0 + $1.value } / Double(readings.count)
        }
        guard !values.isEmpty else { return nil }
        return (values.reduce(0, +) / Double(values.count), values.count)
    }

    public func workoutMinutes() -> Double {
        let dates = Set(days)
        return health.workouts.filter { dates.contains(calendar.startOfDay(for: $0.start)) }
            .reduce(0) { $0 + $1.duration } / 60
    }

    public func sleepDurations() -> [TimeInterval] {
        days.compactMap { sleepIndex.day($0, calendar: calendar).totalDuration }
    }

    public func workoutDates() -> [Date] {
        let dates = Set(health.workouts.map { calendar.startOfDay(for: $0.start) })
        return days.filter { dates.contains($0) }
    }
}
