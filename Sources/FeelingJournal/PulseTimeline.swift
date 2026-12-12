import Foundation

public extension StressAssessment {
    /// 用于未正式分档记录；不根据心率数值推断活动或压力。
    var pulseExplanation: String {
        let reason: String = switch unavailable {
        case .exercise: "正在活动，不计入压力"
        case .recovery: "刚活动完，不计入压力"
        case .asleep: "睡眠期间，不计入压力"
        case .practice: "练习期间，不计入压力"
        case .mixedSources: "多台设备同时记录，暂时无法判断压力"
        case .baseline: "平时的记录还不够，暂时无法比较"
        case .unknown: "暂时无法判断当时的压力"
        case nil:
            samples.contains { $0.metric == .pulse && $0.context == .still }
                ? "静坐记录 · 压力判断还在验证中，暂不显示档位"
                : "暂时无法判断当时的压力"
        }
        // 首次导入历史测量也可能晚于评估窗口，不能据此推断手表延迟。
        let end = id.addingTimeInterval(StressReplay.seconds)
        return samples.contains { $0.received > end } ? reason + " · 稍后读取到这条记录" : reason
    }
}

/// 时间线的一行，原事件同时作为展开明细与计数依据。
public struct PulseTimelineRow: Identifiable, Equatable, Sendable {
    public let id: String
    public private(set) var events: [TimelineEvent]
    public var summary: String? {
        events.count > 1 ? "后台心率 · \(events.count) 次" : nil
    }

    public static func build(_ events: [TimelineEvent], calendar: Calendar) -> [Self] {
        let unique = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        let ordered = unique.values.sorted { ($0.occurredAt, $0.id) < ($1.occurredAt, $1.id) }
        var rows: [Self] = []
        var previousPulse: Date?
        for event in ordered {
            let isPulse = event.isBackgroundPulse
            if isPulse, let previousPulse, calendar.isDate(previousPulse, inSameDayAs: event.occurredAt) {
                rows[rows.count - 1].events.append(event)
            } else {
                rows.append(Self(id: event.id, events: [event]))
            }
            previousPulse = isPulse ? event.occurredAt : nil
        }
        return rows
    }
}

private extension TimelineEvent {
    var isBackgroundPulse: Bool {
        guard case let .stressAssessment(record, _) = payload else { return false }
        return record.publishedTier == nil && record.samples.contains { $0.metric == .pulse }
    }
}
