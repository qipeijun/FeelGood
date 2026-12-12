import Foundation

/// 仅输出本轮前瞻观察的计数与延迟，不包含来源标识、具体日期或样本。
public struct StressValidationSummary: Sendable {
    public let policyVersion: String
    public let modelVersion: String
    public let model: StressModel
    public let comparable: Int
    public let usable: Int
    public let candidates: Int
    public let paired: Int
    /// 自觉偏高但没有静默候选，仅供核对遗漏，不等于算法错误。
    public let highWithoutCandidate: Int
    /// 有候选而本人未选偏高，不等于本人认为受到打扰。
    public let candidateWithoutHigh: Int
    public let duplicates: Int
    public let stale: Int
    public let excluded: [StressGap: Int]
    public let meanReceiptDelay: TimeInterval?
    public let meanDecisionDelay: TimeInterval?
    public let displayAllowed: Bool
    public let reminderAllowed: Bool
}

public extension StressObservation {
    /// 仅供本机逐来源查看，不导出设备标识。
    var observedSources: [String] { Set(results.map(\.source)).sorted() }

    func summary(source: String, model: StressModel,
                 calibration: StressCalibration? = nil) -> StressValidationSummary {
        let rows = results.filter { $0.source == source }
        let selected = rows.filter { $0.model == model }
        let valid = selected.filter { $0.decision != .stale }
        let other = Set(rows.filter {
            $0.model != nil && $0.model != model && $0.decision != .stale
        }.map(\.window))
        func mean(_ delay: (Result) -> TimeInterval) -> TimeInterval? {
            // 迟到样本不可提醒，但仍是实际链路延迟的一部分。
            selected.isEmpty ? nil : selected.map(delay).reduce(0, +) / Double(selected.count)
        }
        let gate = StressReleaseGate.production
        var paired = 0
        var highWithoutCandidate = 0
        var candidateWithoutHigh = 0
        if let calibration {
            for invite in calibration.invitations {
                guard case let .replied(value, at, window?) = invite.status,
                      calibration.pairedSource(invite.id) == source,
                      let result = valid.first(where: { $0.window == window && $0.judged <= at }) else { continue }
                paired += 1
                let candidate = result.decision == .silentCandidate
                if value == .pressureHigh && !candidate { highWithoutCandidate += 1 }
                if value != .pressureHigh && candidate { candidateWithoutHigh += 1 }
            }
        }
        let scope = StressReleaseScope(source: source, model: model, context: .still, version: modelVersion)
        return StressValidationSummary(
            policyVersion: policy.version, modelVersion: modelVersion, model: model,
            comparable: valid.filter { other.contains($0.window) }.count, usable: valid.count,
            candidates: valid.filter { $0.decision == .silentCandidate }.count,
            paired: paired, highWithoutCandidate: highWithoutCandidate, candidateWithoutHigh: candidateWithoutHigh,
            duplicates: valid.filter { $0.decision == .duplicate }.count, stale: selected.count - valid.count,
            excluded: Dictionary(grouping: rows.compactMap(\.gap), by: { $0 }).mapValues(\.count),
            meanReceiptDelay: mean { $0.received.timeIntervalSince($0.measured) },
            meanDecisionDelay: mean { $0.judged.timeIntervalSince($0.received) },
            displayAllowed: gate.allowsDisplay(scope), reminderAllowed: gate.allowsReminder(scope))
    }
}

public struct StressReleaseScope: Hashable, Codable, Sendable {
    public let source: String
    public let model: StressModel
    public let context: StressContext
    public let version: String
}

/// 仅由已审核的发布配置提供证据版本。本机统计、通知授权和校准均不能开放功能。
public struct StressReleaseGate: Sendable {
    public static let production = Self()
    private let display: [StressReleaseScope: String]
    private let reminders: [StressReleaseScope: String]

    public init() {
        self.init(display: [:])
    }

    init(display: [StressReleaseScope: String], reminders: [StressReleaseScope: String] = [:]) {
        self.display = display.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        self.reminders = reminders.filter { !$0.value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    public func allowsDisplay(_ scope: StressReleaseScope) -> Bool {
        scope.context == .still && display[scope] != nil
    }

    public func allowsReminder(_ scope: StressReleaseScope) -> Bool {
        allowsDisplay(scope) && reminders[scope] != nil
    }
}
