import Foundation

/// 文件保护暂时阻止写入时，在进程内保留原命令；整批落盘后才能交给传输队列。
public struct StressWriteQueue: Sendable {
    public private(set) var commands: [StressCommand] = []

    public init() {}

    public mutating func append(_ command: StressCommand) {
        commands.append(command)
    }

    public mutating func flush(_ save: ([StressCommand]) throws -> Void) rethrows {
        guard !commands.isEmpty else { return }
        try save(commands)
        commands.removeAll()
    }
}

public struct StressCommand: Codable, Sendable, Identifiable {
    public enum Payload: Codable, Sendable {
        case relaxation(Relaxation) // 手表完成或中止的放松
        case delivered(UUID, Date) // 实际触达校准邀请
        case reply(UUID, delivered: Date, at: Date, value: Feeling?) // 答复或略过，可先于触达包到达
    }

    public let id: UUID
    public let payload: Payload

    public init(_ payload: Payload) {
        id = UUID()
        self.payload = payload
    }
}

/// 两端各自存储，手机持有唯一评估历史；手表只保留摘要及未确认的命令。
public struct StressSync: Codable, Sendable {
    public var journal = StressJournal()
    public private(set) var snapshot: WatchStressSnapshot?
    public private(set) var pending: [StressCommand] = []

    public init() {}

    public mutating func enqueue(_ command: StressCommand) {
        guard !pending.contains(where: { $0.id == command.id }) else { return }
        pending.append(command)
    }

    public mutating func acknowledge(_ id: UUID) {
        pending.removeAll { $0.id == id }
    }

    public mutating func receive(_ incoming: WatchStressSnapshot) {
        if incoming.supersedes(snapshot) { snapshot = incoming }
    }

    /// 在手机上应用业务事件。过期或重复的命令也应确认，防止手表反复投递。
    public mutating func apply(_ command: StressCommand, now: Date) {
        switch command.payload {
        case .relaxation(let item):
            guard item.end <= now else { return }
            if let saved = journal.relaxations[item.id] {
                guard saved.start == item.start, saved.end == item.end, saved.kind == item.kind,
                      saved.completed == item.completed, saved.feedback == nil else { return }
            }
            journal.record(item)
        case .delivered(let id, let sent):
            guard sent <= now else { return }
            journal.calibration?.deliver(id, at: sent, permitted: true)
        case .reply(let id, let sent, let time, let value):
            guard sent <= time, time <= now, var period = journal.calibration else { return }
            period.deliver(id, at: sent, permitted: true)
            period.answer(id, value: value, at: time, records: journal.history, window: period.pairingWindow)
            journal.calibration = period
        }
    }
}
