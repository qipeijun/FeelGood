import Foundation

public struct FeelingJournal {
    // 避免跨模块优化时将私有 Contents 的类型元数据带入应用目标。
    private let fileURL: URL
    private var file: LocalFile<Contents> { LocalFile(fileURL) }

    public init(fileURL: URL) {
        self.fileURL = fileURL
    }

    public func allEntries() throws -> [FeelingEntry] {
        try contents().entries
    }

    public func entries(on day: Date, calendar: Calendar) throws -> [FeelingEntry] {
        try allEntries()
            .filter { calendar.isDate($0.occurredAt, inSameDayAs: day) }
            .sorted { $0.occurredAt < $1.occurredAt }
    }

    /// 由应用主线程串行调用。读档失败保留原文件，重复投递和已删除记录均忽略。
    public func save(_ entry: FeelingEntry) throws {
        let batch = UUID()
        do {
            var data = try contents()
            guard !data.removed.contains(entry.id), !data.entries.contains(where: { $0.id == entry.id }) else {
                Diagnostics.event("感受导入跳过重复或已删除项", batch: batch, count: 1)
                return
            }
            data.entries.append(entry)
            try file.save(data)
            Diagnostics.event("感受已保存", batch: batch, count: 1)
        } catch {
            Diagnostics.failure("感受保存失败", batch: batch, error: error)
            throw error
        }
    }

    public func correct(_ entry: FeelingEntry) throws {
        var data = try contents()
        guard let index = data.entries.firstIndex(where: { $0.id == entry.id }) else { return }
        data.entries[index] = entry
        try file.save(data)
    }

    public func delete(_ id: UUID) throws {
        var data = try contents()
        guard data.entries.contains(where: { $0.id == id }) else { return }
        data.entries.removeAll { $0.id == id }
        data.removed.insert(id)
        try file.save(data)
    }

    private func contents() throws -> Contents { try file.load() ?? Contents() }

    private struct Contents: Codable {
        var entries: [FeelingEntry] = []
        var removed: Set<UUID> = []

        init() {}

        init(from decoder: Decoder) throws {
            if var legacy = try? decoder.unkeyedContainer() {
                while !legacy.isAtEnd { entries.append(try legacy.decode(FeelingEntry.self)) }
                return
            }
            let container = try decoder.container(keyedBy: CodingKeys.self)
            entries = try container.decode([FeelingEntry].self, forKey: .entries)
            removed = try container.decode(Set<UUID>.self, forKey: .removed)
        }
    }
}
