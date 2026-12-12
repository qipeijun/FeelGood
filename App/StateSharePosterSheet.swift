#if os(iOS)
import SwiftUI
import UIKit
import FeelingJournal

struct StateSharePosterSheet: View {
    let data: ReviewData
    let date: Date
    @State private var period: InsightPeriod
    @State private var hideWeight = true
    @State private var export: PosterExport?
    @State private var failed = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.calendar) private var calendar

    init(data: ReviewData, date: Date, initialPeriod: InsightPeriod) {
        self.data = data
        self.date = date
        _period = State(initialValue: initialPeriod == .day ? .week : initialPeriod)
    }

    private var model: StatePoster? {
        guard let analysis = data.analysis, analysis.reportDate == date else { return nil }
        let scope: ComparisonPeriod = switch period {
        case .day, .week: .week
        case .month: .month
        case .year: .year
        }
        return analysis.poster(scope, hideWeight: hideWeight)
    }

    var body: some View {
        let poster = model
        FGSheetContainer(title: "状态分享卡") {
            VStack(spacing: 16) {
                Picker("分享周期", selection: $period) {
                    ForEach([InsightPeriod.week, .month, .year]) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                if let poster {
                    card(poster)
                } else if data.loading || data.analysis?.reportDate != date {
                    FGSkeletonBlock().frame(height: 300)
                } else {
                    ContentUnavailableView("这个周期暂无可分享记录", systemImage: "calendar")
                }
                if period != .week {
                    Toggle("隐私模式 · 隐藏具体体重", isOn: $hideWeight)
                        .font(.subheadline)
                }
            }
        } footer: {
            FGSheetPrimaryButton(title: "保存或分享", icon: "square.and.arrow.up", isDisabled: poster == nil) {
                guard let poster else { return }
                let renderer = ImageRenderer(content: card(poster).frame(width: 360))
                renderer.scale = 3
                guard let image = renderer.uiImage else { failed = true; return }
                export = PosterExport(image: image)
            }
        }
        .sheet(item: $export) { item in
            PosterActivity(image: item.image) { error in
                export = nil
                if error { failed = true }
            }
        }
        .alert("海报未能导出", isPresented: $failed) {
            Button("返回重试", role: .cancel) {}
        }
    }

    private func card(_ poster: StatePoster) -> some View {
        PosterCard(poster: poster, period: period)
            .environment(\.calendar, calendar)
            .environment(\.locale, Locale(identifier: "zh_CN"))
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, .large)
    }
}

private struct PosterExport: Identifiable {
    let id = UUID()
    let image: UIImage
}

private struct PosterActivity: UIViewControllerRepresentable {
    let image: UIImage
    let finish: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [image], applicationActivities: nil)
        controller.completionWithItemsHandler = { [finish] _, _, _, error in
            let failed = error != nil
            Task { @MainActor in finish(failed) }
        }
        return controller
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

private struct PosterCard: View {
    let poster: StatePoster
    let period: InsightPeriod
    @Environment(\.calendar) private var calendar

    var body: some View {
        let start = poster.window.lowerBound
        let end = calendar.date(byAdding: .day, value: -1, to: poster.window.upperBound) ?? start
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(period.rawValue)
                Spacer()
                Text(start, format: .dateTime.year().month().day())
                Text("至")
                Text(end, format: .dateTime.month().day())
            }
            .font(.caption.weight(.medium))
            .foregroundStyle(.secondary)
            Text(poster.headline).font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
            if !poster.legend.isEmpty {
                Text(poster.legend).font(.caption).foregroundStyle(.secondary)
                if !poster.moods.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(poster.moods.indices, id: \.self) { i in
                            let mood = poster.moods[i]
                            VStack(spacing: 6) {
                                if let feeling = mood.feeling {
                                    FGMoodGlyph(feeling: feeling).frame(width: 22, height: 22)
                                } else {
                                    Color.clear.frame(height: 22)
                                }
                                Text("\(mood.day)").font(.caption2).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(FGRecess())
                        }
                    }
                } else {
                    curve.frame(height: 54)
                }
            }
            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                ForEach(0..<2, id: \.self) { row in
                    GridRow {
                        ForEach(0..<2, id: \.self) { column in
                            let tile = poster.tiles[row * 2 + column]
                            VStack(alignment: .leading, spacing: 5) {
                                Text(tile.metric.title).foregroundStyle(.secondary)
                                Text(tile.change).font(.headline.bold()).minimumScaleFactor(0.75).lineLimit(1)
                                Text(tile.detail).foregroundStyle(.secondary)
                            }
                            .font(.caption)
                            .padding(12)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(FGRecess())
                        }
                    }
                }
            }
            Divider()
            Text("FEELGOOD · 好状态").font(.caption.weight(.semibold))
        }
        .monospacedDigit()
        .padding(20)
        .background(LinearGradient(colors: [FGTheme.surface, FGTheme.canvas],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(FGTheme.cardStroke, lineWidth: 0.5))
    }

    private var curve: some View {
        Canvas { context, size in
            let points = poster.points
            let values = points.compactMap { $0 }
            guard let low = values.min(), let high = values.max() else { return }
            var path = Path()
            var connected = false
            for (i, item) in points.enumerated() {
                guard let item else { connected = false; continue }
                let position = high > low ? (high - item) / (high - low) : 0.5
                let x = 4 + CGFloat(i) * (size.width - 8) / CGFloat(max(1, points.count - 1))
                let point = CGPoint(x: x, y: 4 + CGFloat(position) * (size.height - 8))
                if connected { path.addLine(to: point) } else { path.move(to: point) }
                connected = true
                context.fill(Path(ellipseIn: CGRect(x: point.x - 3, y: point.y - 3, width: 6, height: 6)),
                             with: .color(FGTheme.brand))
            }
            context.stroke(path, with: .color(FGTheme.brand), lineWidth: 2)
        }
    }
}
#endif
