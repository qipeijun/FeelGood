import Foundation

public enum CareResponse: Codable, Equatable, Sendable {
    case fine // 本人感觉还好
    case context(String) // 本人补充当时的干扰因素
    case ignored // 本人明确选择忽略
}

public struct CareBatch: Codable, Sendable {
    public fileprivate(set) var events: [CareEvent]
    public let evaluated: Date
    public fileprivate(set) var reserved: Date?
    public fileprivate(set) var submitted: Date?
    public fileprivate(set) var delivered: Date?
    public fileprivate(set) var cancelled: Date?
    public fileprivate(set) var response: CareResponse?
    public fileprivate(set) var responded: Date?
}

public struct CareLedger: Codable, Sendable {
    public struct Suppressed: Codable, Sendable {
        public let event: CareEvent
        public let reason: CareSuppression
        public let at: Date
    }

    public private(set) var batches: [UUID: CareBatch] = [:]
    public private(set) var suppressed: [Suppressed] = []
    private var latest: [CareCategory: Date] = [:]
    public init() {}

    private func mute(at now: Date, settings: CareSettings, calendar: Calendar) -> CareSuppression? {
        guard !settings.isQuiet(at: now, calendar: calendar) else { return .quiet }
        guard let cooldown = settings.cooldown, cooldown.isFinite, cooldown > 0,
              let limit = settings.dailyLimit, limit > 0 else { return .unreleased }
        // 已保留的请求即使进程在回执前退出，也不能假定没有打扰用户。
        let times = batches.values.compactMap { $0.submitted ?? $0.reserved }
        if let last = times.max(), now.timeIntervalSince(last) < cooldown { return .cooldown }
        return times.filter { calendar.isDate($0, inSameDayAs: now) }.count >= limit ? .dailyLimit : nil
    }

    public func isMuted(at now: Date, settings: CareSettings, calendar: Calendar) -> Bool {
        mute(at: now, settings: settings, calendar: calendar) != nil
    }

    /// 同次评估合成一个请求。使用业务事件起点而非样本编号或自然日做防重。
    public mutating func prepare(_ events: [CareEvent], policy: CarePolicy) -> UUID? {
        var accepted: [CareEvent] = []
        let muted = mute(at: policy.now, settings: policy.settings, calendar: policy.calendar)
        for event in events {
            let duplicate = latest[event.category].map { $0 >= event.episode } ?? false
            let reason = duplicate ? CareSuppression.duplicate : policy.suppression(event) ?? muted
            let awaitingWindow = event.category == .pressure && reason == .insufficient
            if !duplicate && !awaitingWindow && event.episode <= policy.now {
                latest[event.category] = event.episode
            }
            if let reason {
                suppressed.append(.init(event: event, reason: reason, at: policy.now))
            } else {
                accepted.append(event)
            }
        }
        guard !accepted.isEmpty else { return nil }
        let id = UUID()
        batches[id] = CareBatch(events: accepted, evaluated: policy.now)
        return id
    }

    /// 调用方应先持久化保留结果，再以批次 ID 向系统提交。
    public mutating func reserve(_ id: UUID, policy: CarePolicy) -> [CareEvent]? {
        guard var batch = batches[id], batch.reserved == nil, batch.cancelled == nil,
              policy.now >= batch.evaluated else { return nil }
        let muted = mute(at: policy.now, settings: policy.settings, calendar: policy.calendar)
        batch.events.removeAll { event in
            guard let reason = policy.suppression(event) ?? muted else { return false }
            suppressed.append(.init(event: event, reason: reason, at: policy.now))
            return true
        }
        if batch.events.isEmpty { batch.cancelled = policy.now }
        else { batch.reserved = policy.now }
        batches[id] = batch
        return batch.events.isEmpty ? nil : batch.events
    }

    /// 返回应从系统撤销的请求 ID，未确认触达不等同于本人拒绝。
    public mutating func cancelInvalid(policy: CarePolicy) -> Set<UUID> {
        var ids = Set<UUID>()
        for (id, batch) in batches where batch.cancelled == nil && batch.delivered == nil {
            for event in batch.events {
                guard let reason = policy.suppression(event) else { continue }
                suppressed.append(.init(event: event, reason: reason, at: policy.now))
                batches[id]?.cancelled = policy.now
                ids.insert(id)
                break
            }
        }
        return ids
    }

    public mutating func submitted(_ id: UUID, at time: Date) {
        guard let batch = batches[id], let reserved = batch.reserved, reserved <= time,
              batch.submitted == nil, batch.cancelled == nil else { return }
        batches[id]?.submitted = time
    }

    public mutating func delivered(_ id: UUID, at time: Date) {
        guard let batch = batches[id], let submitted = batch.submitted, submitted <= time,
              batch.delivered == nil else { return }
        batches[id]?.delivered = time
    }

    public mutating func respond(_ id: UUID, with response: CareResponse, at time: Date) {
        guard let batch = batches[id], time >= (batch.responded ?? batch.evaluated) else { return }
        batches[id]?.response = response
        batches[id]?.responded = time
    }
}
