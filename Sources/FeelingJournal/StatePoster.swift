import Foundation

/// 预览和导出只接收可公开的文字、心情与非体重走势，不携带原始测量或笔记。
public struct StatePoster: Sendable {
    public struct Tile: Equatable, Sendable {
        public let metric: ComparisonMetric
        public let change: String
        public let detail: String
    }

    public let window: Range<Date>
    public let headline: String
    public let tiles: [Tile]
    public let legend: String
    public let points: [Double?]
    public let moods: [(day: Int, feeling: Feeling?)]
}

public extension ReviewAnalysis {
    func poster(_ period: ComparisonPeriod, hideWeight: Bool = true) -> StatePoster? {
        guard let comparisons = report[period], let window = comparisons[.sleep]?.current.days else { return nil }
        let metrics: [ComparisonMetric]
        switch period {
        case .week: metrics = [.sleep, .hrv, .highPressure, .steps]
        case .month: metrics = monthly.cards.map { $0.comparison.metric }
        case .year: metrics = [.goodMood, .weight, .steps, .sleep]
        case .quarter: return nil
        }
        let rows = metrics.compactMap { comparisons[$0] }
        let facts = period == .month ? [monthly.goodMood] + rows : rows
        guard facts.contains(where: { $0.current.validDays > 0 }) else { return nil }
        let tiles = rows.map { row in
            let hidden = row.metric == .weight && hideWeight
            let detail = hidden ? "已隐藏体重" : row.valueText
            return StatePoster.Tile(metric: row.metric, change: row.changeText(row.previous), detail: detail)
        }
        let headline: String
        if let row = facts.first(where: { $0.previous.difference != nil }) {
            headline = "\(row.metric.title)\(row.previous.label) \(row.changeText(row.previous))"
        } else {
            headline = "有 \(facts.filter { $0.current.validDays > 0 }.count) 项记录，暂无上期对比"
        }
        let calendar = index.calendar
        let count = calendar.dateComponents([.day], from: window.lowerBound, to: window.upperBound).day ?? 0
        var points: [Double?] = []
        var legend = ""
        var moods: [(Int, Feeling?)] = []
        if period == .month {
            for offset in max(0, count - 7)..<count {
                guard let day = calendar.date(byAdding: .day, value: offset, to: window.lowerBound) else { continue }
                moods.append((calendar.component(.day, from: day), index.mood(on: day)))
            }
            legend = "月内最近七日心情"
        } else if let row = rows.first(where: { $0.metric != .weight && $0.current.validDays > 0 }) {
            let metric = row.metric
            if period == .year {
                points = annual.cards.first { $0.comparison.metric == metric }?.months.map(\.current.average) ?? []
                legend = "\(metric.title) · 按月"
            } else {
                points = (0..<row.current.totalDays).map { offset -> Double? in
                    guard let day = calendar.date(byAdding: .day, value: offset, to: row.current.days.lowerBound) else { return nil }
                    return index.value(metric, on: day)
                }
                legend = "\(metric.title) · 按日"
            }
        }
        return StatePoster(window: window, headline: headline, tiles: tiles, legend: legend, points: points, moods: moods)
    }
}
