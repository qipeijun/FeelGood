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

    /// 同一时段最新一次调整决定边界。重新放回已裁剪的区间时，恢复之前的明确修正或当前实测。
    func effectiveEdit(at date: Date, hasMeasurement: Bool) -> Edit? {
        guard let latest = items.last(where: { $0.covers(date) }) else { return nil }
        guard latest.action == .adjust, latest.interval.start <= date, date < latest.interval.end else {
            return latest
        }
        if let explicit = items.last(where: { $0.action != .adjust && $0.covers(date) }) {
            return explicit
        }
        return hasMeasurement ? nil : latest
    }

    public struct Invalid: Error {}
    public var items: [Edit] = []
    public var dismissed: Set<UUID> = []
    public var preferredSource: String?
    public init() {}

    public mutating func add(_ action: Action, start: Date, end: Date, original: DateInterval? = nil) throws {
        guard start < end, end.timeIntervalSince(start) <= 86400,
              action != .adjust || original.map({ $0.start < end && $0.end > start }) == true else { throw Invalid() }
        let interval = DateInterval(start: start, end: end)
        if action == .adjust, original == interval { return }
        // 区间内已有同一操作时不追加。其间若另有交叠修正，仍允许再次覆盖。
        if let last = items.last(where: { $0.bounds.start < end && start < $0.bounds.end }),
           last.interval == interval, last.action == action, action != .adjust || last.original == original { return }
        items.append(Edit(id: UUID(), action: action, interval: interval,
                          original: action == .adjust ? original : nil))
    }
}
