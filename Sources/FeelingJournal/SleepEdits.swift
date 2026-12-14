import Foundation

/// 修正仅覆盖本人明确选择的区间。撤销后使用最新一次可读的健康来源。
public struct SleepEdits: Codable, Equatable, Sendable {
    public enum Action: String, Codable, CaseIterable, Sendable {
        case sleep = "补记睡眠" // 手填睡着，分期未知
        case awake = "改为清醒" // 明确醒来的时段
        case ignore = "忽略时段" // 不采用该时段的设备判断
        case merge = "合并睡眠" // 连接两段，中间仍保留原清醒或空缺
        case split = "拆分睡眠" // 选中间隔作为分界，不累计该段实睡
        case adjust = "调整起止" // 只裁剪或延伸边界，保留交叠区间原分期
    }

    public struct Edit: Codable, Equatable, Identifiable, Sendable {
        public let id: UUID
        public let action: Action
        public let interval: DateInterval
        public let original: DateInterval?

        var bounds: DateInterval { original.map { DateInterval(start: min(interval.start, $0.start), end: max(interval.end, $0.end)) } ?? interval }
        func covers(_ date: Date) -> Bool {
            guard bounds.start <= date, date < bounds.end else { return false }
            switch action {
            case .merge: return false
            case .adjust:
                let inNew = interval.start <= date && date < interval.end
                let inOld = original.map { $0.start <= date && date < $0.end } ?? false
                return inNew != inOld
            default: return true
            }
        }
    }

    public struct Invalid: Error {}
    public var items: [Edit] = []
    public var dismissed: Set<UUID> = []
    public var preferredSource: String?
    public init() {}

    public mutating func add(_ action: Action, start: Date, end: Date, original: DateInterval? = nil) throws {
        guard start < end, end.timeIntervalSince(start) <= 86400,
              action != .adjust || original.map({ $0.start < end && $0.end > start }) == true else { throw Invalid() }
        items.append(Edit(id: UUID(), action: action, interval: DateInterval(start: start, end: end),
                          original: action == .adjust ? original : nil))
    }
}
