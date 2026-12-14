import Foundation

public enum WakingFeeling: String, Codable, CaseIterable, Sendable {
    case refreshed // 精神饱满
    case rested // 还不错
    case neutral // 一般
    case tired // 有点累
    case exhausted // 很疲惫
}

public enum WakingContext: String, Codable, CaseIterable, Sendable {
    case dreams // 多梦
    case wokeUp // 半夜醒来
    case troubleSleeping // 入睡困难
    case troubleWaking // 起床困难
    case unwell // 身体不适
    case alcohol // 睡前饮酒
    case coffee // 睡前咖啡
}

public enum WakingEntry: Codable, Equatable, Sendable {
    case skipped // 主动跳过，不产生感受值
    case answered(WakingFeeling, Set<WakingContext>) // 本人回答，未选标签不代表否认
}

/// 按起床日保存，独立于设备数据和全天精力。没有记录时返回 nil。
public struct WakingJournal {
    private let file: LocalFile<[String: WakingEntry]>
    private let calendar: Calendar

    public init(directory: URL, calendar: Calendar) {
        file = LocalFile(directory.appending(path: "waking-journal.json"), protected: true)
        self.calendar = calendar
    }

    private func key(_ date: Date) -> String {
        let day = calendar.dateComponents([.year, .month, .day], from: date)
        return "\(day.year!)-\(day.month!)-\(day.day!)"
    }

    /// 周期统计只读取一次本地文件，跳过未回答的日期。
    public func feelings(on days: [Date]) throws -> [Date: WakingFeeling] {
        let journal = try file.load() ?? [:]
        var result = [Date: WakingFeeling]()
        for day in days {
            if case .answered(let feeling, _) = journal[key(day)] { result[day] = feeling }
        }
        return result
    }

    public func entry(on date: Date) throws -> WakingEntry? {
        try file.load()?[key(date)]
    }

    /// nil 表示删除该日自评，读取失败时不覆盖原始文件。
    public func save(_ entry: WakingEntry?, on date: Date) throws {
        var journal = try file.load() ?? [:]
        journal[key(date)] = entry
        try file.save(journal)
    }
}
