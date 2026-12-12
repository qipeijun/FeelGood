import Foundation

public extension ComparisonMetric {
    internal func displayChange(_ difference: Double) -> Double {
        let precision = self == .weight ? 10.0 : 1.0
        let value = self == .sleep ? difference / 60 : difference
        return (value * precision).rounded() / precision
    }

    var title: String {
        switch self {
        case .weight: "体重"
        case .sleep: "睡眠"
        case .steps: "日均步数"
        case .hrv: "恢复力 · HRV"
        case .restingHeartRate: "静息心率"
        case .goodMood: "好心情占比"
        case .highPressure: "自觉高压"
        }
    }
}

public extension PeriodComparison {
    var valueText: String {
        guard let average = current.average else { return "暂无记录" }
        if metric == .sleep { return DurationFormat.text(average) }
        if metric == .highPressure && period == .week {
            return String(format: "%.0f 天", average * Double(current.validDays) / 100)
        }
        return String(format: metric == .weight ? "%.1f" : "%.0f", average) + " " + metric.unit
    }

    /// 周报比较两周的实际高压日数；与全年对比时分母不同，只比较占比。
    func changeText(_ change: ComparisonChange) -> String {
        guard let difference = change.difference else { return "暂无对比" }
        let delta = metric.displayChange(difference)
        var suffix = metric.unit
        switch metric {
        case .sleep:
            suffix = "分"
        case .goodMood, .highPressure:
            suffix = "个百分点"
            if metric == .highPressure, period == .week, change == previous {
                suffix = "天"
            }
        default: break
        }
        guard delta != 0 else { return "持平" }
        let number = String(format: metric == .weight ? "%.1f" : "%.0f", abs(delta))
        return (delta > 0 ? "↑ " : "↓ ") + number + " " + suffix
    }
}
