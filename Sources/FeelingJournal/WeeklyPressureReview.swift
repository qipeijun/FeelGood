import Foundation

public struct PressurePair: Identifiable, Equatable, Sendable {
    public let day: Date
    public let mainSleep: TimeInterval
    public let entry: FeelingEntry

    public var id: Date { day }
}

public struct PressureComparison: Equatable, Sendable {
    public let shorter: [PressurePair]
    public let longer: [PressurePair]

    public var shorterHigh: Int { shorter.count { $0.entry.feeling == .pressureHigh } }
    public var longerHigh: Int { longer.count { $0.entry.feeling == .pressureHigh } }
}

public struct WeeklyPressureReview: Equatable, Sendable {
    public static let ruleVersion = 1
    public let days: [Date]
    public let pairs: [PressurePair]
    public let comparison: PressureComparison?

    public init(
        containing date: Date, calendar: Calendar, entries: [FeelingEntry],
        mainSleepOn: (Date) -> TimeInterval?
    ) {
        var weekCalendar = calendar
        weekCalendar.firstWeekday = 2
        let start = weekCalendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
        days = (0..<7).compactMap { weekCalendar.date(byAdding: .day, value: $0, to: start) }
        pairs = days.compactMap { day in
            guard let sleep = mainSleepOn(day), sleep > 0 else { return nil }
            let entry = entries.filter {
                let hour = calendar.component(.hour, from: $0.occurredAt)
                return $0.feeling.descriptor.kind == .pressure &&
                    calendar.isDate($0.occurredAt, inSameDayAs: day) && (12..<18).contains(hour)
            }.max {
                if $0.occurredAt == $1.occurredAt { return $0.recordedAt < $1.recordedAt }
                return $0.occurredAt < $1.occurredAt
            }
            guard let entry else { return nil }
            if let identifier = entry.timeZoneID, let entryZone = TimeZone(identifier: identifier),
               entryZone.secondsFromGMT(for: entry.occurredAt) != calendar.timeZone.secondsFromGMT(for: entry.occurredAt) {
                return nil
            }
            return PressurePair(day: day, mainSleep: sleep, entry: entry)
        }
        let sorted = pairs.sorted { $0.mainSleep < $1.mainSleep }
        let half = sorted.count / 2
        guard half >= 2,
              sorted[half - 1].mainSleep < sorted[sorted.count - half].mainSleep else {
            comparison = nil
            return
        }
        comparison = PressureComparison(shorter: Array(sorted.prefix(half)), longer: Array(sorted.suffix(half)))
    }
}
