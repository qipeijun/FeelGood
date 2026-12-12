import Foundation

public enum CareCategory: String, CaseIterable, Codable, Sendable {
    case pressure // 压力关怀
    case sleep // 睡眠关怀
    case fatigue // 疲劳关怀
    case mood // 情绪关怀
    case activity // 活动关怀
    case routine // 生活规律关怀
    case calibration // 独立的盲答邀请
}

public struct CareSettings: Codable, Equatable, Sendable {
    public var enabled: Set<CareCategory>
    public var quietStartMinute: Int?
    public var quietEndMinute: Int?
    public var dailyLimit: Int?
    public var consecutive: Int?
    public var cooldown: TimeInterval?
    public var freshness: TimeInterval?

    public init(enabled: Set<CareCategory> = []) { self.enabled = enabled }

    public func isQuiet(at date: Date, calendar: Calendar) -> Bool {
        guard let start = quietStartMinute, let end = quietEndMinute,
              (0..<1440).contains(start), (0..<1440).contains(end) else { return true }
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        return start < end ? (start..<end).contains(minute) : minute >= start || minute < end
    }
}
