import Foundation

public struct WatchOutbox: Codable, Equatable, Sendable {
    public private(set) var pending: [FeelingEntry] = []

    public init() {}

    public mutating func enqueue(_ entry: FeelingEntry) {
        guard !pending.contains(where: { $0.id == entry.id }) else { return }
        pending.append(entry)
    }

    public mutating func acknowledge(_ id: UUID) {
        pending.removeAll { $0.id == id }
    }
}

public struct WatchSleepSummary: Codable, Equatable, Sendable {
    public let day: Date
    public let sentAt: Date
    public let total: TimeInterval?

    public init(day: Date, sentAt: Date, total: TimeInterval?) {
        self.day = day
        self.sentAt = sentAt
        self.total = total
    }

    public func supersedes(_ previous: Self?) -> Bool {
        guard let previous else { return true }
        return sentAt >= previous.sentAt
    }
}
