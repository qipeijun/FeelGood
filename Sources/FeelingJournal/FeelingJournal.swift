import Foundation

public struct FeelingJournal {
    private let fileURL: URL

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    /// 按发生时间归入所选日历日，并按当日发生顺序回顾。
    public func entries(on day: Date, calendar: Calendar) throws -> [FeelingEntry] {
        try read()
            .filter { calendar.isDate($0.occurredAt, inSameDayAs: day) }
            .sorted { $0.occurredAt < $1.occurredAt }
    }

    /// 由应用主线程串行调用。读取失败时保留原文件，同一记录重试只保存一次。
    public func save(_ entry: FeelingEntry) throws {
        var entries = try read()
        guard !entries.contains(where: { $0.id == entry.id }) else { return }
        entries.append(entry)
        let data = try JSONEncoder().encode(entries)
        var directory = fileURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        // 标记专用目录，使原子替换记录文件时仍可沿用备份设置。
        var attributes = URLResourceValues()
        attributes.isExcludedFromBackup = true
        try directory.setResourceValues(attributes)
        try data.write(to: fileURL, options: .atomic)
    }

    private func read() throws -> [FeelingEntry] {
        do {
            let data = try Data(contentsOf: fileURL)
            return try JSONDecoder().decode([FeelingEntry].self, from: data)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return []
        }
    }
}
