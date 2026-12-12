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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(data: ReviewData, date: Date, initialPeriod: InsightPeriod) {
        self.data = data
        self.date = date
        _period = State(initialValue: initialPeriod == .day ? .month : initialPeriod)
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
            VStack(spacing: 14) {
                FGSegmentedControl(
                    items: [InsightPeriod.week, .month, .year],
                    selection: $period,
                    title: { item in
                        switch item {
                        case .week: "本周卡片"
                        case .month: "本月卡片"
                        case .year: "年度总结"
                        case .day: "日报"
                        }
                    }
                )

                if let poster {
                    card(poster)
                        .shadow(color: .black.opacity(scheme == .dark ? 0.45 : 0.10), radius: 22, y: 12)
                        .transition(.opacity.combined(with: .scale(scale: 0.985)))
                        .animation(reduceMotion ? nil : FGMotion.standard, value: period)
                } else if data.loading || data.analysis?.reportDate != date {
                    FGSkeletonBlock(cornerRadius: 24).frame(height: 320)
                } else {
                    ContentUnavailableView("这个周期暂无可分享记录", systemImage: "calendar")
                        .padding(.vertical, 32)
                }

                if period != .week {
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("隐私模式 · 隐藏具体体重数值")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(FGTheme.brand)
                            Text("只展示变化幅度，晒朋友圈更自在")
                                .font(.system(size: 11.5))
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                        Spacer()
                        Toggle("", isOn: $hideWeight.animation(reduceMotion ? nil : FGMotion.snappy))
                            .labelsHidden()
                            .tint(FGTheme.feelingGreen)
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 12)
                    .background(FGRecess(cornerRadius: 14))
                }
            }
        } footer: {
            FGSheetPrimaryButton(title: "保存高清海报", icon: "square.and.arrow.up", isDisabled: poster == nil) {
                guard let poster else { return }
                let renderer = ImageRenderer(content: card(poster).frame(width: 360))
                renderer.scale = 3
                renderer.isOpaque = false
                guard let png = renderer.uiImage?.pngData() else { failed = true; return }
                do {
                    export = try PosterExport(png: png)
                } catch {
                    Diagnostics.failure("分享海报写入失败", batch: UUID(), error: error)
                    failed = true
                }
            }
        }
        .sheet(item: $export) { item in
            PosterActivity(file: item.file) { error in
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

/// 以 PNG 文件交给系统，避免分享时由 UIImage 重新编码丢失透明四角。
private final class PosterExport: Identifiable {
    let id = UUID()
    let file: URL

    init(png: Data) throws {
        file = FileManager.default.temporaryDirectory.appending(path: "FeelGood-\(id).png")
        try png.write(to: file, options: [.atomic, .completeFileProtection])
    }

    deinit {
        try? FileManager.default.removeItem(at: file)
    }
}

private struct PosterActivity: UIViewControllerRepresentable {
    let file: URL
    let finish: @MainActor (Bool) -> Void

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [file], applicationActivities: nil)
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
    @Environment(\.colorScheme) private var scheme

    private var kickerTag: String {
        switch period {
        case .week: "WEEKLY SNAPSHOT"
        case .month: "MONTHLY SNAPSHOT"
        case .year: "ANNUAL REVIEW"
        case .day: "DAILY SNAPSHOT"
        }
    }

    var body: some View {
        let dark = scheme == .dark
        let start = poster.window.lowerBound
        let end = calendar.date(byAdding: .day, value: -1, to: poster.window.upperBound) ?? start
        let inkPrimary = dark ? Color.white : Color(red: 10/255, green: 12/255, blue: 16/255)
        let tileFill = dark ? Color.white.opacity(0.055) : Color.white.opacity(0.74)
        let tileBorder = dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07)

        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(kickerTag)
                    .tracking(1.4)
                Spacer()
                Text("\(start.formatted(.dateTime.year().month().day())) – \(end.formatted(.dateTime.month().day()))")
                    .monospacedDigit()
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(inkPrimary.opacity(0.52))

            Text(poster.headline)
                .font(.system(size: 22, weight: .bold))
                .tracking(-0.6)
                .lineSpacing(3)
                .foregroundStyle(inkPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 14)

            if !poster.legend.isEmpty {
                if !poster.moods.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(poster.moods.indices, id: \.self) { i in
                            let mood = poster.moods[i]
                            VStack(spacing: 4) {
                                if let feeling = mood.feeling {
                                    FGMoodGlyph(feeling: feeling).frame(width: 19, height: 19)
                                } else {
                                    Color.clear.frame(height: 19)
                                }
                                Text("\(mood.day)")
                                    .font(.system(size: 9.5, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(inkPrimary.opacity(0.45))
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tileFill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(tileBorder, lineWidth: 0.6)
                            )
                        }
                    }
                    .padding(.top, 16)
                } else {
                    posterCurve(inkPrimary: inkPrimary)
                        .frame(height: 48)
                        .padding(.top, 16)
                }
            }

            Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                ForEach(0..<2, id: \.self) { row in
                    GridRow {
                        ForEach(0..<2, id: \.self) { column in
                            let tile = poster.tiles[row * 2 + column]
                            VStack(alignment: .leading, spacing: 5) {
                                Text(tile.metric.title)
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(inkPrimary.opacity(0.55))
                                Text(tile.change)
                                    .font(.system(size: 21, weight: .bold, design: .rounded))
                                    .tracking(-0.6)
                                    .foregroundStyle(inkPrimary)
                                    .minimumScaleFactor(0.68)
                                    .lineLimit(1)
                                Text(tile.detail)
                                    .font(.system(size: 11))
                                    .foregroundStyle(inkPrimary.opacity(0.68))
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)
                            }
                            .padding(13)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(
                                RoundedRectangle(cornerRadius: 15, style: .continuous).fill(tileFill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(tileBorder, lineWidth: 0.6)
                            )
                        }
                    }
                }
            }
            .padding(.top, 16)

            Rectangle()
                .fill(inkPrimary.opacity(0.10))
                .frame(height: 0.5)
                .padding(.top, 18)

            HStack {
                Text("FEELGOOD · 好状态")
                    .tracking(0.8)
                Spacer()
                Text("真实记录 · 无虚构评分")
            }
            .font(.system(size: 10.5, weight: .semibold))
            .foregroundStyle(inkPrimary.opacity(0.48))
            .padding(.top, 13)
        }
        .monospacedDigit()
        .padding(.horizontal, 22)
        .padding(.top, 24)
        .padding(.bottom, 20)
        .background {
            if dark {
                ZStack {
                    Color(red: 5/255, green: 6/255, blue: 10/255)
                    RadialGradient(
                        colors: [Color(red: 30/255, green: 36/255, blue: 56/255), Color(red: 11/255, green: 13/255, blue: 20/255), .clear],
                        center: UnitPoint(x: 0.18, y: 0.12),
                        startRadius: 10,
                        endRadius: 340
                    )
                }
            } else {
                LinearGradient(
                    colors: [.white, Color(red: 237/255, green: 241/255, blue: 248/255), Color(red: 225/255, green: 231/255, blue: 242/255)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: dark
                            ? [.white.opacity(0.24), .white.opacity(0.08)]
                            : [.white, .black.opacity(0.08)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: 0.8
                )
        )
    }

    private func posterCurve(inkPrimary: Color) -> some View {
        Canvas { context, size in
            var baseline = Path()
            baseline.move(to: CGPoint(x: 0, y: size.height * 0.76))
            baseline.addLine(to: CGPoint(x: size.width, y: size.height * 0.76))
            context.stroke(baseline, with: .color(inkPrimary.opacity(0.14)), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))

            let points = poster.points
            let values = points.compactMap { $0 }
            guard let low = values.min(), let high = values.max() else { return }

            var segments: [[CGPoint]] = []
            var current: [CGPoint] = []
            for (i, item) in points.enumerated() {
                guard let item else {
                    if !current.isEmpty { segments.append(current); current = [] }
                    continue
                }
                let position = high > low ? (high - item) / (high - low) : 0.45
                let x = 4 + CGFloat(i) * (size.width - 10) / CGFloat(max(1, points.count - 1))
                let y = 6 + CGFloat(position) * (size.height - 14)
                current.append(CGPoint(x: x, y: y))
            }
            if !current.isEmpty { segments.append(current) }

            for seg in segments where seg.count >= 1 {
                var path = Path()
                path.move(to: seg[0])
                for idx in 1..<seg.count {
                    let prev = seg[idx - 1]
                    let cur = seg[idx]
                    let midX = (prev.x + cur.x) / 2
                    path.addCurve(to: cur, control1: CGPoint(x: midX, y: prev.y), control2: CGPoint(x: midX, y: cur.y))
                }
                context.stroke(path, with: .color(FGTheme.feelingGreen), style: StrokeStyle(lineWidth: 2.2, lineCap: .round))
            }

            if let endPt = segments.last?.last {
                context.fill(Path(ellipseIn: CGRect(x: endPt.x - 3.8, y: endPt.y - 3.8, width: 7.6, height: 7.6)),
                             with: .color(FGTheme.feelingGreen))
            }
        }
    }
}
#endif
