import Foundation

/// 独立于手动快记，不能参与原周报的下午最后一次自评。
public struct StressCalibration: Codable, Sendable, Identifiable {
    public enum Missing: String, Codable, Sendable {
        case noRecord // 答题时无已到达记录
        case outsideWindow // 最近记录过期
        case late // 只收到补传
        case unsuitable // 场景或基线不足
        case changed // 原有证据已删除或变化
    }
    public enum Status: Codable, Sendable, Equatable {
        case planned // 已计划，尚未触达
        case missed // 无适合的触达条件
        case delivered(Date) // 已触达，时间为实际送达时间
        case skipped // 本人略过，不折算为低压力
        case replied(Feeling, Date, Date?) // 本人答复、发生时间、可选配对窗口
    }

    public struct Invitation: Codable, Sendable, Identifiable {
        public let id: UUID
        public let date: Date
        public let expires: Date
        public fileprivate(set) var status: Status
        public fileprivate(set) var deliveredAt: Date?
        public fileprivate(set) var respondedAt: Date?
    }

    public let id: UUID
    public let start: Date
    public let end: Date
    public let pairingWindow: TimeInterval
    public let weekdays: Set<Int>?
    public let minutes: Range<Int>?
    private let sameAssessmentWindow: Bool?
    public private(set) var exited: Date?
    public private(set) var invitations: [Invitation] = []
    public private(set) var scheduledOnPhone: Set<UUID>?
    public private(set) var pairs: [UUID: StressModel] = [:]
    public private(set) var reasons: [UUID: Missing] = [:]
    /// 离线答复按作答时刻裁剪，只保留核验需要的原样本与参照日期，不保存事后计算的分位。
    private struct Evidence: Codable, Sendable {
        struct Reference: Codable, Sendable { let dates: [Date] }
        let id: Date
        let samples: [StressSample]
        let pulseReference: Reference?
        let sdnnReference: Reference?
        var measured: Date { samples.last!.measured }
        var late: Bool { samples.contains { $0.received > id.addingTimeInterval(StressReplay.seconds) } }
        var model: StressModel? {
            guard pulseReference != nil else { return nil }
            return sdnnReference == nil ? .pulseOnly : .combined
        }

        init?(_ row: StressAssessment, at time: Date) {
            let known = row.samples.filter { $0.received <= time && $0.measured <= time }
            guard !known.isEmpty else { return nil }
            id = row.id
            samples = known
            if let pulse = row.pulseReference {
                guard pulse.availableAt <= time, known.contains(where: { $0.metric == .pulse }) else { return nil }
                pulseReference = Reference(dates: pulse.dates)
            } else { pulseReference = nil }
            if let sdnn = row.sdnnReference, sdnn.availableAt <= time, known.contains(where: { $0.metric == .sdnn }) {
                sdnnReference = Reference(dates: sdnn.dates)
            } else { sdnnReference = nil }
        }
    }
    private var pairedEvidence: [UUID: Evidence] = [:]
    func pairedSource(_ id: UUID) -> String? { pairedEvidence[id]?.samples.first?.source }
    fileprivate var candidates: [Date: Date] = [:]
    fileprivate var unsuitableEvents: Set<Date> = []

    mutating func noteCandidate(_ window: Date, at time: Date) {
        guard isActive(at: time), window >= StressReplay.windowStart(start) else { return }
        candidates[window] = time
    }

    /// 只记录明确的场景反馈，不从自评分歧推断误触。
    public mutating func markUnsuitable(_ window: Date, value: Bool) {
        guard candidates[window] != nil else { return }
        if value { unsuitableEvents.insert(window) } else { unsuitableEvents.remove(window) }
    }

    /// 工作时段由调用端按本地日历提供；保存首次排定的随机时间，重启不重新抽取。
    public init(start: Date, calendar: Calendar, workHours: Range<Int>, pairingWindow: TimeInterval? = nil) {
        let valid = workHours.lowerBound >= 0 && workHours.upperBound <= 24 && !workHours.isEmpty
        self.init(start: start, calendar: calendar, weekdays: nil,
                  minutes: valid ? workHours.lowerBound * 60..<workHours.upperBound * 60 : 0..<0,
                  pairingWindow: pairingWindow)
    }

    /// 手机独立计划。星期沿用 Calendar.weekday（1 为周日），时段为本地当天分钟数，右端不含。
    public init?(consented: Bool, start: Date, calendar: Calendar, weekdays: Set<Int>, minutes: Range<Int>) {
        guard consented, !weekdays.isEmpty, weekdays.isSubset(of: 1...7),
              !minutes.isEmpty, minutes.lowerBound >= 0, minutes.upperBound <= 1440 else { return nil }
        self.init(start: start, calendar: calendar, weekdays: weekdays, minutes: minutes, pairingWindow: nil)
    }

    private init(start: Date, calendar: Calendar, weekdays: Set<Int>?, minutes: Range<Int>, pairingWindow: TimeInterval?) {
        id = UUID()
        self.weekdays = weekdays
        self.minutes = minutes
        // 未指定独立配对时限时，只在已有研究评估窗内配对。旧计划和显式 0 保持原义。
        sameAssessmentWindow = pairingWindow == nil
        self.pairingWindow = pairingWindow ?? StressReplay.seconds
        self.start = start
        let first = calendar.startOfDay(for: start)
        end = calendar.date(byAdding: .day, value: 14, to: first)!
        guard !minutes.isEmpty else { return }
        func boundary(_ minute: Int, on date: Date) -> Date? {
            if minute == 1440 { return calendar.date(byAdding: .day, value: 1, to: date) }
            return calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: date)
        }
        for day in 0..<14 {
            guard let date = calendar.date(byAdding: .day, value: day, to: first),
                  weekdays?.contains(calendar.component(.weekday, from: date)) ?? !calendar.isDateInWeekend(date),
                  let open = boundary(minutes.lowerBound, on: date),
                  let close = boundary(minutes.upperBound, on: date) else { continue }
            let begin = max(open, Date(timeIntervalSince1970: start.timeIntervalSince1970.rounded(.up)))
            let duration = Int(close.timeIntervalSince(begin))
            guard duration > 0 else { continue }
            let count = duration < 3600 ? 1 : Int.random(in: 1...2)
            for slot in 0..<count {
                let seconds = Int.random(in: (duration * slot / count)..<(duration * (slot + 1) / count))
                invitations.append(Invitation(id: UUID(), date: begin.addingTimeInterval(Double(seconds)),
                                              expires: begin.addingTimeInterval(Double(duration * (slot + 1) / count)),
                                              status: .planned))
            }
        }
    }

    public func isActive(at time: Date) -> Bool { exited == nil && time >= start && time < end }

    /// 仅返回手机计划，避免为旧手表计划重复安排通知。
    public func phoneRequests(at time: Date, enabled: Bool, isQuiet: (Date) -> Bool) -> [Invitation] {
        guard weekdays != nil, enabled, isActive(at: time) else { return [] }
        return invitations.filter { $0.status == .planned && $0.date > time && !isQuiet($0.date) }
    }

    /// 系统接受排程不等于触达。保留已到点的排程痕迹，避免将清空通知中心误判为未投递。
    public mutating func updatePhoneSchedule(_ ids: Set<UUID>, at time: Date) {
        guard weekdays != nil else { return }
        let previous = scheduledOnPhone ?? []
        scheduledOnPhone = Set(invitations.compactMap {
            ids.contains($0.id) || ($0.date <= time && previous.contains($0.id)) ? $0.id : nil
        })
    }

    func prompts(at time: Date) -> [WatchStressSnapshot.Prompt] {
        guard weekdays == nil, isActive(at: time) else { return [] }
        return invitations.compactMap { invite in
            guard invite.expires > time else { return nil }
            let delivered: Date?
            switch invite.status {
            case .planned: delivered = nil
            case .delivered(let sent): delivered = sent
            default: return nil
            }
            return .init(id: invite.id, date: invite.date, expires: invite.expires, deliveredAt: delivered)
        }
    }

    public mutating func exit(at time: Date) {
        if isActive(at: time) { exited = time }
    }

    public mutating func deliver(_ id: UUID, at time: Date, permitted: Bool) {
        guard isActive(at: time), let i = invitations.firstIndex(where: { $0.id == id }),
              invitations[i].status == .planned, invitations[i].date <= time else { return }
        invitations[i].status = permitted && time < invitations[i].expires ? .delivered(time) : .missed
        if case .delivered = invitations[i].status { invitations[i].deliveredAt = time }
    }

    /// nil 代表主动略过；仅选作答时已经到达且有效的同窗证据。
    @discardableResult
    public mutating func answer(_ id: UUID, value: Feeling?, at time: Date,
                                records: [StressAssessment], window: TimeInterval) -> Bool {
        guard isActive(at: time), let i = invitations.firstIndex(where: { $0.id == id }),
              case .delivered(let sent) = invitations[i].status,
              time >= sent, time < invitations[i].expires else { return false }
        guard let value else {
            invitations[i].status = .skipped
            invitations[i].respondedAt = time
            return true
        }
        guard value.descriptor.kind == .pressure else { return false }
        let known = records.compactMap { Evidence($0, at: time) }
        let recent = known.filter {
            window > 0 && time.timeIntervalSince($0.measured) <= window &&
            (sameAssessmentWindow != true || $0.id == StressReplay.windowStart(time))
        }
        let row = recent.max { $0.measured < $1.measured }
        let reason: Missing?
        if known.isEmpty { reason = .noRecord }
        else if recent.isEmpty { reason = .outsideWindow }
        else if row?.late == true { reason = .late }
        else if row?.model == nil { reason = .unsuitable }
        else { reason = nil }
        reasons[id] = reason
        let evidence = reason == nil ? row : nil
        invitations[i].status = .replied(value, time, evidence?.id)
        invitations[i].respondedAt = time
        pairs[id] = evidence?.model
        pairedEvidence[id] = evidence
        return true
    }

    public var report: CalibrationReport { CalibrationReport(self) }

    public func report(at time: Date) -> CalibrationReport { CalibrationReport(self, at: time) }

    mutating func reconcile(_ history: [StressAssessment]) {
        let current = Dictionary(uniqueKeysWithValues: history.map { ($0.id, $0) })
        candidates = candidates.filter { current[$0.key] != nil }
        unsuitableEvents.formIntersection(candidates.keys)
        for (id, row) in pairedEvidence {
            // 允许同窗追加；原采样、参照日期或可比情境丢失时才撤销配对。
            if let refreshed = current[row.id], refreshed.model != nil,
               row.samples.allSatisfy({ refreshed.samples.contains($0) }),
               Set(row.pulseReference?.dates ?? []).isSubset(of: refreshed.pulseReference?.dates ?? []),
               Set(row.sdnnReference?.dates ?? []).isSubset(of: refreshed.sdnnReference?.dates ?? []) {
                continue
            }
            pairs[id] = nil
            pairedEvidence[id] = nil
            reasons[id] = .changed
            if let i = invitations.firstIndex(where: { $0.id == id }),
               case .replied(let value, let time, _) = invitations[i].status {
                invitations[i].status = .replied(value, time, nil)
            }
        }
    }
}

public struct CalibrationReport: Sendable {
    public let planned: Int
    public let silentCandidates: Int
    public let reportedUnsuitable: Int
    public private(set) var delivered = 0
    public private(set) var undelivered = 0
    public private(set) var unknown = 0
    public private(set) var skipped = 0
    public private(set) var answered = 0
    public private(set) var ignored = 0
    public private(set) var reasons: [StressCalibration.Missing: Int] = [:]
    public private(set) var coverage: [StressModel: Int] = [:]
    public private(set) var distribution: [StressModel: [Feeling: Int]] = [:]
    public var pending: Int { planned - delivered - undelivered - unknown }
    public var paired: Int { distribution.values.reduce(0) { $0 + $1.values.reduce(0, +) } }
    public var unpaired: Int { answered - paired }

    init(_ period: StressCalibration, at time: Date? = nil) {
        planned = period.invitations.count
        silentCandidates = period.candidates.count
        reportedUnsuitable = period.unsuitableEvents.count
        reasons = Dictionary(grouping: period.reasons.values, by: { $0 }).mapValues(\.count)
        coverage = Dictionary(grouping: period.pairs.values, by: { $0 }).mapValues(\.count)
        for invite in period.invitations {
            let expired = time.map { $0 >= invite.expires || period.exited != nil } ?? false
            switch invite.status {
            case .planned:
                if expired {
                    if period.scheduledOnPhone?.contains(invite.id) == true,
                       (period.exited ?? period.end) >= invite.date {
                        unknown += 1
                    } else {
                        undelivered += 1
                    }
                }
            case .missed: undelivered += 1
            case .delivered:
                delivered += 1
                if expired { ignored += 1 }
            case .skipped:
                delivered += 1
                skipped += 1
            case .replied(let feeling, _, _):
                delivered += 1
                answered += 1
                if let model = period.pairs[invite.id] {
                    distribution[model, default: [:]][feeling, default: 0] += 1
                }
            }
        }
    }
}
