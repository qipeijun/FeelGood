#if os(iOS)
import SwiftUI
import FeelingJournal

extension SleepPhase {
    var sleepLabel: String {
        switch self {
        case .deep: "深睡"
        case .core: "核心"
        case .rem: "REM"
        case .awake: "清醒"
        case .asleep: "未分期"
        case .inBed: "卧床"
        }
    }

    var tint: Color {
        self == .asleep ? FGTheme.inkSecondary : FGTheme.color(for: self)
    }
}

/// 非颜色依赖的睡眠阶段/空缺标识块：支持深睡/核心/REM/清醒、45°斜纹未分期与虚框空缺。
struct SleepStageSwatch: View {
    let phase: SleepPhase?
    var isGap: Bool = false
    var size: CGFloat = 8.5

    var body: some View {
        let radius = max(2, size * 0.28)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Group {
            if isGap || phase == nil {
                shape
                    .fill(FGTheme.recessFill)
                    .overlay(
                        shape.strokeBorder(
                            FGTheme.inkTertiary,
                            style: StrokeStyle(lineWidth: 1.1, dash: [2, 1.5])
                        )
                    )
            } else if phase == .asleep {
                Canvas { context, sz in
                    let rect = CGRect(origin: .zero, size: sz)
                    let path = Path(roundedRect: rect, cornerRadius: radius)
                    context.fill(path, with: .color(FGTheme.barLow))
                    var clipped = context
                    clipped.clip(to: path)
                    var lines = Path()
                    for offset in stride(from: -sz.height, to: sz.width + sz.height, by: 3.5) {
                        lines.move(to: CGPoint(x: offset, y: sz.height))
                        lines.addLine(to: CGPoint(x: offset + sz.height, y: 0))
                    }
                    clipped.stroke(lines, with: .color(FGTheme.inkSecondary), lineWidth: 1)
                    context.stroke(path, with: .color(FGTheme.inkTertiary), lineWidth: 0.7)
                }
            } else if let phase {
                shape.fill(phase.tint)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// 缩略图、单晚、两晚共用同一比例。缺测区虚框留白不补线，未分期单列斜纹。
struct SleepTrack: View {
    let night: SleepNight
    let range: DateInterval
    let focus: SleepPhase?
    var showLaneGuides: Bool = true

    var body: some View {
        Canvas { context, size in
            guard range.duration > 0, size.width > 0, size.height > 0 else { return }
            let stages: [SleepPhase] = [.awake, .rem, .core, .deep, .asleep]
            let laneCount = night.share(of: .asleep) == nil ? 4 : 5
            let height = size.height / CGFloat(laneCount)

            func x(_ date: Date) -> CGFloat {
                size.width * date.timeIntervalSince(range.start) / range.duration
            }

            // 极淡水平轨道基准线，建立精密计时感
            if showLaneGuides {
                var guides = Path()
                for lane in 0..<laneCount {
                    let y = (CGFloat(lane) + 0.5) * height
                    guides.move(to: CGPoint(x: 0, y: y))
                    guides.addLine(to: CGPoint(x: size.width, y: y))
                }
                context.stroke(guides, with: .color(FGTheme.hairline), lineWidth: 0.5)
            }

            // 睡眠记录空缺：透明虚线框，绝不伪装成清醒或睡眠
            for gap in night.gaps {
                let gx = x(gap.start)
                let gxEnd = x(gap.end)
                guard gxEnd > 0, gx < size.width else { continue }
                let rect = CGRect(x: gx, y: 1, width: max(1, gxEnd - gx), height: size.height - 2)
                let gapPath = Path(roundedRect: rect, cornerRadius: 3)
                context.fill(gapPath, with: .color(FGTheme.recessFill))
                context.stroke(gapPath, with: .color(FGTheme.inkTertiary.opacity(0.75)),
                               style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }

            var previous: (end: Date, point: CGPoint)?
            for sample in night.summary.samples {
                guard let lane = stages.firstIndex(of: sample.phase), lane < laneCount else { continue }
                let y = (CGFloat(lane) + 0.5) * height
                let start = x(sample.start)
                let end = x(sample.end)
                let isFocused = focus == nil || focus == sample.phase
                let color = sample.phase.tint.opacity(isFocused ? 1 : 0.14)

                // 首尾相接片段之间的细腻垂向过渡线
                if let previous, abs(sample.start.timeIntervalSince(previous.end)) <= 1 {
                    var link = Path()
                    link.move(to: previous.point)
                    link.addLine(to: CGPoint(x: start, y: y))
                    context.stroke(link, with: .color(color.opacity(isFocused ? 0.36 : 0.12)), lineWidth: 1.2)
                }
                previous = (sample.end, CGPoint(x: end, y: y))

                guard end >= -2, start <= size.width + 2 else { continue }
                let barHeight = height * 0.68
                let width = max(1.5, end - start)
                let rect = CGRect(x: start, y: y - barHeight / 2, width: width, height: barHeight)
                let corner = min(4.5, width / 2)
                let shape = Path(roundedRect: rect, cornerRadius: corner)

                if sample.phase == .asleep {
                    context.fill(shape, with: .color(FGTheme.barLow.opacity(isFocused ? 1 : 0.25)))
                    var striped = context
                    striped.clip(to: shape)
                    var lines = Path()
                    for offset in stride(from: start - barHeight, to: end + barHeight, by: 5.5) {
                        lines.move(to: CGPoint(x: offset, y: rect.maxY))
                        lines.addLine(to: CGPoint(x: offset + barHeight, y: rect.minY))
                    }
                    striped.stroke(lines, with: .color(FGTheme.inkSecondary.opacity(isFocused ? 0.85 : 0.20)), lineWidth: 1)
                    context.stroke(shape, with: .color(FGTheme.inkTertiary.opacity(isFocused ? 0.65 : 0.15)), lineWidth: 0.6)
                } else {
                    context.fill(shape, with: .color(color))
                }
            }
        }
        .clipped()
    }
}

/// 夜间心率/HRV 共轴曲线：心率遇空缺或 >15 分钟间隔自动断开；HRV 坚持离散空心环绝不伪连线。
struct NightCurve: View {
    let points: [HealthReading]
    let range: DateInterval
    let gaps: [DateInterval]
    var bounds: ClosedRange<Double>? = nil
    var dashed: Bool = false
    var highlight: DateInterval? = nil
    var showGuides: Bool = true

    private var isHRV: Bool {
        points.first?.metric == .hrv
    }

    var body: some View {
        let values = points.map(\.value)
        let low = bounds?.lowerBound ?? values.min()
        let high = bounds?.upperBound ?? values.max()

        ZStack {
            Canvas { context, size in
                guard range.duration > 0, size.width > 0, size.height > 0 else { return }
                let padTop: CGFloat = 6
                let padBottom: CGFloat = 6
                let plotHeight = max(1, size.height - padTop - padBottom)

                if showGuides {
                    var guides = Path()
                    guides.move(to: CGPoint(x: 0, y: padTop))
                    guides.addLine(to: CGPoint(x: size.width, y: padTop))
                    guides.move(to: CGPoint(x: 0, y: size.height - padBottom))
                    guides.addLine(to: CGPoint(x: size.width, y: size.height - padBottom))
                    context.stroke(guides, with: .color(FGTheme.hairline), lineWidth: 0.5)
                }

                guard let low, let high else { return }
                let baseInk: Color = dashed
                    ? FGTheme.inkSecondary
                    : (isHRV ? FGTheme.feelingGreen : FGTheme.brand)

                func position(_ point: HealthReading) -> CGPoint {
                    let x = size.width * point.date.timeIntervalSince(range.start) / range.duration
                    let ratio = high > low ? (high - point.value) / (high - low) : 0.5
                    let y = padTop + plotHeight * ratio
                    return CGPoint(x: x, y: y)
                }

                // 心率连续段分组（遇空缺或 >15 分钟严格断开）
                if !isHRV {
                    var segments: [[CGPoint]] = []
                    var current: [CGPoint] = []
                    var previousDate: Date?

                    for point in points where point.metric == .heartRate {
                        let pos = position(point)
                        let continuous: Bool
                        if let previousDate {
                            let withinStep = point.date.timeIntervalSince(previousDate) <= 15 * 60
                            let crossesGap = gaps.contains { $0.start < point.date && $0.end > previousDate }
                            continuous = withinStep && !crossesGap
                        } else {
                            continuous = false
                        }

                        if continuous {
                            current.append(pos)
                        } else {
                            if !current.isEmpty { segments.append(current) }
                            current = [pos]
                        }
                        previousDate = point.date
                    }
                    if !current.isEmpty { segments.append(current) }

                    let lineAlpha: Double = highlight == nil ? (dashed ? 0.60 : 0.82) : (dashed ? 0.35 : 0.45)
                    for segment in segments where segment.count >= 2 {
                        var line = Path()
                        line.move(to: segment[0])
                        for pt in segment.dropFirst() { line.addLine(to: pt) }

                        if !dashed {
                            var area = line
                            area.addLine(to: CGPoint(x: segment.last!.x, y: size.height - padBottom))
                            area.addLine(to: CGPoint(x: segment.first!.x, y: size.height - padBottom))
                            area.closeSubpath()
                            let wash = Gradient(colors: [
                                baseInk.opacity(highlight == nil ? 0.11 : 0.05),
                                baseInk.opacity(0)
                            ])
                            context.fill(area, with: .linearGradient(wash, startPoint: CGPoint(x: 0, y: padTop), endPoint: CGPoint(x: 0, y: size.height)))
                        }

                        context.stroke(
                            line,
                            with: .color(baseInk.opacity(lineAlpha)),
                            style: StrokeStyle(lineWidth: dashed ? 1.3 : 1.6, lineCap: .round, lineJoin: .round, dash: dashed ? [4, 2.5] : [])
                        )
                    }
                }

                // 实测散点（锁定时高亮时段内实测，弱化时段外）
                for point in points {
                    let pos = position(point)
                    guard pos.x >= -4, pos.x <= size.width + 4 else { continue }
                    let inSpan = highlight.map { $0.start <= point.date && point.date < $0.end } ?? true
                    let accented = highlight != nil && inSpan
                    let dotAlpha: Double = inSpan ? (dashed ? 0.72 : 1.0) : 0.24

                    if point.metric == .hrv {
                        let r: CGFloat = accented ? 3.2 : 2.5
                        let ring = Path(ellipseIn: CGRect(x: pos.x - r, y: pos.y - r, width: r * 2, height: r * 2))
                        context.fill(ring, with: .color(FGTheme.canvas.opacity(inSpan ? 0.85 : 0.3)))
                        context.stroke(ring, with: .color(baseInk.opacity(dotAlpha)), lineWidth: accented ? 1.8 : 1.45)
                    } else {
                        let r: CGFloat = accented ? 3.0 : 1.9
                        if accented {
                            let halo = Path(ellipseIn: CGRect(x: pos.x - 5.5, y: pos.y - 5.5, width: 11, height: 11))
                            context.fill(halo, with: .color(baseInk.opacity(0.16)))
                        }
                        let dot = Path(ellipseIn: CGRect(x: pos.x - r, y: pos.y - r, width: r * 2, height: r * 2))
                        context.fill(dot, with: .color(baseInk.opacity(dotAlpha)))
                    }
                }
            }
            .clipped()

            if showGuides, !dashed, let low, let high {
                VStack {
                    HStack {
                        Spacer()
                        Text("\(Int(high.rounded()))")
                    }
                    Spacer()
                    HStack {
                        Spacer()
                        Text("\(Int(low.rounded()))")
                    }
                }
                .font(.system(size: 9.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(FGTheme.inkTertiary)
                .padding(.vertical, 2)
                .allowsHitTesting(false)
            }
        }
    }
}

struct SleepNightChart: View {
    let night: SleepNight
    let data: ReviewData
    let date: Date
    @Binding var selected: DateInterval?
    let showSegments: () -> Void
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var focus: SleepPhase?
    @State private var readings: NightReadings?
    @State private var metric = HealthMetric.heartRate
    @State private var optional: SleepVital?
    @State private var series: SleepVitals?
    @State private var unavailable = false
    @State private var zoom = false
    @State private var position = 0.5
    @ScaledMetric private var readHeight = 62.0

    private var range: DateInterval {
        guard zoom else { return night.interval }
        let width = night.interval.duration / 2
        return DateInterval(start: night.interval.start.addingTimeInterval(width * position), duration: width)
    }

    private func hit(_ date: Date) -> DateInterval? {
        if let gap = night.gaps.first(where: { $0.start <= date && date < $0.end }) { return gap }
        guard let row = night.summary.samples.first(where: { $0.start <= date && date < $0.end }) else { return nil }
        return DateInterval(start: row.start, end: row.end)
    }

    private func phase(for span: DateInterval) -> SleepPhase? {
        night.summary.samples.first(where: { $0.start <= span.start && span.start < $0.end })?.phase
    }

    private func title(_ span: DateInterval) -> String {
        phase(for: span)?.sleepLabel ?? "记录空缺"
    }

    private func reading(_ span: DateInterval) -> String {
        if night.gaps.contains(span) { return "缺少睡眠记录，未计入清醒，不吸附相邻数据" }
        if let optional {
            guard series?.metric == optional, let points = series?.samples(in: span), !points.isEmpty else { return "时段内暂无实测" }
            return points.prefix(2).map { $0.date.sleepTime + " " + $0.value.formatted(.number.precision(.fractionLength(1))) + optional.unit }.joined(separator: " · ")
        }
        guard let readings else { return "正在读取夜间测量" }
        if readings.failed.contains(metric) { return "读取失败，请下拉重试" }
        let points = readings.points(metric, in: span)
        guard let low = points.map(\.value).min(), let high = points.map(\.value).max() else {
            if metric == .hrv, let nearby = readings.points(.hrv).min(by: {
                abs($0.date.timeIntervalSince(span.start)) < abs($1.date.timeIntervalSince(span.start))
            }) {
                return "无 HRV 实测 · 相邻参考 \(nearby.date.sleepTime) \(Int(nearby.value.rounded())) ms"
            }
            return metric == .hrv ? "该时段无 HRV 实测" : "该时段无心率实测"
        }
        let times = points.prefix(2).map { $0.date.sleepTime }.joined(separator: "、")
        let values = low == high ? "\(Int(low.rounded()))" : "\(Int(low.rounded()))–\(Int(high.rounded()))"
        return "\(metric.title) \(values) \(metric.unit)（\(times)" + (points.count > 2 ? " 等 \(points.count) 次）" : "）")
    }

    var body: some View {
        VStack(spacing: 14) {
            FGCard(padding: 18) {
                VStack(alignment: .leading, spacing: 12) {
                    chartHeader
                    readout
                    plot
                    if zoom { zoomBar }
                    legend

                    Rectangle()
                        .fill(FGTheme.hairline)
                        .frame(height: 0.5)
                        .padding(.top, 2)

                    cardFooter
                }
            }
            events
        }
        .sensoryFeedback(.selection, trigger: selected)
        .sensoryFeedback(.selection, trigger: focus)
        .onChange(of: selected) {
            if let selected, !range.intersects(selected) { center() }
        }
        .task { readings = await data.nightReadings(on: date, calendar: calendar) }
        .task(id: optional) {
            series = nil
            if let optional { await load(optional) }
        }
    }

    // MARK: - 卡 ① 顶栏控制条

    private var chartHeader: some View {
        HStack(spacing: 8) {
            Text("整晚过程")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(FGTheme.brand)
                .lineLimit(1)

            Spacer(minLength: 4)

            if optional == nil {
                FGSegmentedControl(
                    items: [HealthMetric.heartRate, .hrv],
                    selection: $metric,
                    title: { $0 == .heartRate ? "心率" : "HRV" },
                    fullWidth: false,
                    compact: true
                )
            } else if let optional {
                Button {
                    withAnimation(reduceMotion ? nil : FGMotion.snappy) { self.optional = nil }
                } label: {
                    HStack(spacing: 4) {
                        Text(optional.rawValue)
                            .font(.system(size: 12, weight: .semibold))
                        Image(systemName: "xmark")
                            .font(.system(size: 9.5, weight: .bold))
                    }
                    .foregroundStyle(FGTheme.onBrand)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(FGTheme.brand))
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.94))
                .accessibilityLabel("切回心率与 HRV，当前 \(optional.rawValue)")
            }

            Menu {
                Section("核心夜间指标") {
                    ForEach([HealthMetric.heartRate, .hrv]) { option in
                        Button {
                            optional = nil
                            metric = option
                        } label: {
                            if optional == nil && metric == option {
                                Label(option.title, systemImage: "checkmark")
                            } else {
                                Text(option.title)
                            }
                        }
                    }
                }
                Section("按需读取苹果健康") {
                    ForEach(SleepVital.allCases, id: \.self) { option in
                        Button {
                            optional = option
                        } label: {
                            if optional == option {
                                Label(option.rawValue, systemImage: "checkmark")
                            } else {
                                Text(option.rawValue)
                            }
                        }
                    }
                }
            } label: {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(optional == nil ? FGTheme.inkSecondary : FGTheme.brand)
                    .frame(width: 30, height: 30)
                    .background(Circle().fill(FGTheme.recessFill))
                    .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                    .contentShape(Circle())
            }
            .accessibilityLabel("切换夜间身体指标")

            Button {
                withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                    zoom.toggle()
                    center()
                }
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: zoom ? "minus.magnifyingglass" : "plus.magnifyingglass")
                        .font(.system(size: 11, weight: .semibold))
                    Text(zoom ? "还原" : "2×")
                        .font(.system(size: 12, weight: .semibold))
                        .monospacedDigit()
                }
                .foregroundStyle(zoom ? FGTheme.onBrand : FGTheme.inkSecondary)
                .padding(.horizontal, 9)
                .frame(height: 30)
                .background(Capsule().fill(zoom ? FGTheme.brand : FGTheme.recessFill))
                .overlay(Capsule().strokeBorder(zoom ? Color.clear : FGTheme.hairline, lineWidth: 0.5))
            }
            .buttonStyle(FGPressButtonStyle(scale: 0.94))
            .accessibilityLabel(zoom ? "还原时间轴缩放" : "放大时间轴 2 倍")
        }
    }

    // MARK: - ADR-0002 固定高度读数槽（零高度跳动）

    private var readout: some View {
        let locked = selected != nil
        return HStack(spacing: 10) {
            if let selected {
                let matchedPhase = phase(for: selected)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        SleepStageSwatch(phase: matchedPhase, isGap: matchedPhase == nil, size: 8.5)
                        Text(title(selected))
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                        Text(selected.sleepRange)
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .monospacedDigit()
                        Text(DurationFormat.text(selected.duration))
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                            .monospacedDigit()
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.84)

                    Text(reading(selected))
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkSecondary)
                        .monospacedDigit()
                        .lineLimit(2)
                }

                Spacer(minLength: 4)

                Button {
                    withAnimation(reduceMotion ? nil : FGMotion.snappy) { self.selected = nil }
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(FGTheme.inkSecondary)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(FGTheme.recessFill))
                        .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                        .frame(width: 36, height: 36)
                        .contentShape(Circle())
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.90))
                .accessibilityLabel("清除选点")
            } else {
                HStack(spacing: 7) {
                    Image(systemName: "hand.point.up.left")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkTertiary)
                    Text("轻点或横拖追溯时段，松手保留")
                        .font(.system(size: 12))
                        .foregroundStyle(FGTheme.inkSecondary)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: readHeight)
        .background(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(locked ? FGTheme.pillFill : FGTheme.recessFill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(locked ? FGTheme.hairlineStrong : FGTheme.hairline, lineWidth: 0.5)
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: locked)
    }

    // MARK: - 双图共轴绘区

    private var activeUnitLabel: String {
        if let optional { return "\(optional.rawValue) · \(optional.unit)" }
        return metric == .hrv ? "HRV · ms" : "心率 · 次/分"
    }

    private var plot: some View {
        VStack(spacing: 6) {
            VStack(spacing: 8) {
                SleepTrack(night: night, range: range, focus: focus)
                    .frame(height: 112)

                HStack(spacing: 6) {
                    Rectangle()
                        .fill(FGTheme.hairline)
                        .frame(height: 0.5)
                    Text(activeUnitLabel)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(FGTheme.inkTertiary)
                        .fixedSize()
                }

                if let optional {
                    VitalDots(
                        points: series?.metric == optional ? series?.samples(in: range) ?? [] : [],
                        range: range,
                        highlight: selected
                    )
                    .frame(height: 66)
                } else {
                    NightCurve(
                        points: readings?.points(metric) ?? [],
                        range: range,
                        gaps: night.gaps,
                        highlight: selected
                    )
                    .frame(height: 66)
                }
            }
            .overlay {
                GeometryReader { geo in
                    if range.duration > 0, let span = selected?.intersection(with: range) {
                        let x = geo.size.width * span.start.timeIntervalSince(range.start) / range.duration
                        let w = max(2, geo.size.width * span.duration / range.duration)
                        ZStack(alignment: .leading) {
                            Rectangle()
                                .fill(FGTheme.brand.opacity(0.085))
                                .frame(width: w)
                                .overlay(alignment: .leading) {
                                    Rectangle().fill(FGTheme.brand.opacity(0.32)).frame(width: 0.8)
                                }
                                .overlay(alignment: .trailing) {
                                    Rectangle().fill(FGTheme.brand.opacity(0.32)).frame(width: 0.8)
                                }
                                .offset(x: x)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    }
                }
                .allowsHitTesting(false)
            }
            .overlay {
                TrendScrubOverlay(selection: $selected) { point, geo in
                    let ratio = max(0, min(0.999999, point.x / max(1, geo.size.width)))
                    return hit(range.start.addingTimeInterval(range.duration * ratio))
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("睡眠和身体测量时间轴")
            .accessibilityValue(selected.map { "\(title($0))，\($0.sleepRange)，\(reading($0))" } ?? "上下轻扫查看")
            .accessibilityAdjustableAction { direction in
                let spans = (night.summary.samples.map { DateInterval(start: $0.start, end: $0.end) } + night.gaps).sorted()
                guard !spans.isEmpty else { return }
                let i = selected.flatMap { spans.firstIndex(of: $0) } ?? -1
                selected = spans[max(0, min(spans.count - 1, i + (direction == .increment ? 1 : -1)))]
                center()
            }

            HStack {
                Text(range.start.sleepTime)
                Spacer()
                Text(range.start.addingTimeInterval(range.duration / 2).sleepTime)
                Spacer()
                Text(range.end.sleepTime)
            }
            .font(.system(size: 10.5, weight: .medium))
            .monospacedDigit()
            .foregroundStyle(FGTheme.inkTertiary)
        }
    }

    private var zoomBar: some View {
        HStack(spacing: 10) {
            Text(range.sleepRange)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(FGTheme.inkSecondary)
                .fixedSize()
            Slider(value: $position, in: 0...1)
                .tint(FGTheme.brand)
                .accessibilityLabel("调整时间窗口")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(FGRecess(cornerRadius: 11))
    }

    // MARK: - 无边框纯文字交互图例

    private var legend: some View {
        let phases: [SleepPhase] = [.deep, .core, .rem, .awake, .asleep]
        return LazyVGrid(
            columns: [GridItem(.adaptive(minimum: 100), alignment: .leading)],
            alignment: .leading,
            spacing: 8
        ) {
            ForEach(phases, id: \.self) { phase in
                let runs = night.runs(for: phase)
                if !runs.isEmpty {
                    let active = focus == phase
                    let dimmed = focus != nil && !active
                    Button {
                        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                            focus = active ? nil : phase
                        }
                    } label: {
                        HStack(spacing: 5) {
                            SleepStageSwatch(phase: phase, size: 8)
                            Text(phase.sleepLabel)
                                .foregroundStyle(active ? FGTheme.brand : FGTheme.inkSecondary)
                            Text(FGCompactFormat.duration(runs.reduce(0) { $0 + $1.duration }))
                                .foregroundStyle(active ? FGTheme.brand : FGTheme.inkTertiary)
                                .monospacedDigit()
                        }
                        .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                        .opacity(dimmed ? 0.34 : 1)
                        .padding(.vertical, 3)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }

            if !night.gaps.isEmpty {
                HStack(spacing: 5) {
                    SleepStageSwatch(phase: nil, isGap: true, size: 8)
                    Text("空缺")
                        .foregroundStyle(FGTheme.inkSecondary)
                    Text(FGCompactFormat.duration(night.gaps.reduce(0) { $0 + $1.duration }))
                        .foregroundStyle(FGTheme.inkTertiary)
                        .monospacedDigit()
                }
                .font(.system(size: 11.5, weight: .medium))
                .opacity(focus == nil ? 1 : 0.34)
                .padding(.vertical, 3)
            }
        }
    }

    // MARK: - 卡 ① 底部汇总与深度解读入口

    @ViewBuilder
    private var cardFooter: some View {
        if let optional {
            VStack(alignment: .leading, spacing: 10) {
                if unavailable {
                    HStack {
                        Text("\(optional.rawValue)读取失败")
                            .font(.system(size: 12))
                            .foregroundStyle(FGTheme.feelingAmber)
                        Spacer()
                        Button("重试") { Task { await load(optional) } }
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                    }
                } else if let series, series.metric == optional {
                    VitalSummary(series: series, night: night, data: data, date: date)
                } else {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.85).tint(FGTheme.brand)
                        Text("正在读取\(optional.rawValue)…")
                            .font(.system(size: 12))
                            .foregroundStyle(FGTheme.inkSecondary)
                    }
                }

                HStack {
                    Spacer()
                    deepAnalysisLink
                }
            }
        } else {
            HStack(alignment: .center, spacing: 10) {
                Text(measurementSummary)
                    .font(.system(size: 12))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .monospacedDigit()
                    .lineLimit(2)
                Spacer(minLength: 8)
                deepAnalysisLink
            }
        }
    }

    private var deepAnalysisLink: some View {
        NavigationLink {
            NightAnalysis(night: night, readings: readings, date: date, data: data)
        } label: {
            HStack(spacing: 3) {
                Text("深度解读")
                Image(systemName: "chevron.right")
                    .font(.system(size: 10.5, weight: .semibold))
            }
            .font(.system(size: 12.5, weight: .semibold))
            .foregroundStyle(FGTheme.brand)
            .fixedSize()
        }
    }

    private func load(_ option: SleepVital) async {
        unavailable = false
        let start = calendar.date(byAdding: .day, value: -29, to: date) ?? night.interval.start
        do {
            let result = try await data.vital(option, range: DateInterval(start: start, end: night.interval.end))
            if !Task.isCancelled, optional == option { series = result }
        } catch { if !Task.isCancelled, optional == option { unavailable = true } }
    }

    private var measurementSummary: String {
        guard let readings else { return "正在读取夜间测量" }
        if readings.failed.contains(metric) { return "读取失败，请下拉重试" }
        guard let stats = metric == .hrv ? readings.hrv : readings.heart else { return "暂无该指标的夜间测量" }
        return "\(metric == .hrv ? "HRV" : "心率")均 \(Int(stats.average.rounded())) · 最低 \(Int(stats.minimum.value.rounded()))（\(stats.minimum.date.sleepTime)）"
    }

    private func center() {
        guard let selected, night.interval.duration > 0 else { position = 0.5; return }
        let middle = selected.start.timeIntervalSince(night.interval.start) + selected.duration / 2
        position = max(0, min(1, middle * 2 / night.interval.duration - 0.5))
    }

    // MARK: - 卡 ② 值得回看（单卡内极细分割线原生列表）

    private struct HighlightRowItem: Identifiable {
        let id: String
        let title: String
        let detail: String
        let time: String
        let span: DateInterval
        let phase: SleepPhase?
        let isGap: Bool
        let isPulse: Bool
    }

    private var highlightItems: [HighlightRowItem] {
        var items: [HighlightRowItem] = []
        if let gap = night.gaps.first {
            items.append(HighlightRowItem(
                id: "gap-\(gap.start.timeIntervalSince1970)",
                title: "记录空缺",
                detail: "持续 \(DurationFormat.text(gap.duration)) · 未计入清醒",
                time: gap.start.sleepTime,
                span: gap,
                phase: nil,
                isGap: true,
                isPulse: false
            ))
        }
        let picks = night.highlights.filter { [.longestAwake, .longestDeep, .longestREM].contains($0.kind) }
        for item in picks.prefix(night.gaps.isEmpty ? 2 : 1) {
            let p = phase(for: item.interval)
            let heading: String = switch item.kind {
            case .longestAwake: "最长夜间清醒"
            case .longestDeep: "最长深度睡眠"
            case .longestREM: "最长快速眼动"
            default: title(item.interval)
            }
            items.append(HighlightRowItem(
                id: "hl-\(item.interval.start.timeIntervalSince1970)",
                title: heading,
                detail: "\(item.interval.sleepRange) · \(DurationFormat.text(item.interval.duration))",
                time: item.interval.start.sleepTime,
                span: item.interval,
                phase: p,
                isGap: false,
                isPulse: false
            ))
        }
        if let low = readings?.heart?.minimum, let span = hit(low.date), !night.gaps.contains(span) {
            items.append(HighlightRowItem(
                id: "pulse-\(low.date.timeIntervalSince1970)",
                title: "最低心率 \(Int(low.value.rounded())) 次/分",
                detail: "出现于\(title(span))阶段",
                time: low.date.sleepTime,
                span: span,
                phase: nil,
                isGap: false,
                isPulse: true
            ))
        }
        return items
    }

    private var events: some View {
        let rows = highlightItems
        return FGCard(padding: 18) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("值得回看")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                    Spacer()
                    Text("点按定位时间轴")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
                .padding(.bottom, 6)

                ForEach(Array(rows.enumerated()), id: \.element.id) { idx, item in
                    let active = selected == item.span
                    Button {
                        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                            selected = item.span
                            focus = nil
                            if item.isPulse {
                                optional = nil
                                metric = .heartRate
                            }
                            center()
                        }
                    } label: {
                        HStack(spacing: 11) {
                            if item.isPulse {
                                Image(systemName: "heart.fill")
                                    .font(.system(size: 9))
                                    .foregroundStyle(active ? FGTheme.brand : FGTheme.inkSecondary)
                                    .frame(width: 10, height: 10)
                            } else {
                                SleepStageSwatch(phase: item.phase, isGap: item.isGap, size: 9)
                            }

                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.title)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(FGTheme.brand)
                                Text(item.detail)
                                    .font(.system(size: 12))
                                    .foregroundStyle(FGTheme.inkSecondary)
                                    .monospacedDigit()
                            }

                            Spacer(minLength: 8)

                            Text(item.time)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(active ? FGTheme.brand : FGTheme.inkTertiary)
                                .monospacedDigit()

                            Image(systemName: "scope")
                                .font(.system(size: 12.5, weight: active ? .semibold : .regular))
                                .foregroundStyle(active ? FGTheme.brand : FGTheme.inkTertiary)
                        }
                        .padding(.vertical, 11)
                        .overlay(alignment: .leading) {
                            if active {
                                Capsule()
                                    .fill(FGTheme.brand)
                                    .frame(width: 3)
                                    .padding(.vertical, 9)
                                    .offset(x: -18)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)

                    if idx < rows.count - 1 {
                        Rectangle()
                            .fill(FGTheme.hairline)
                            .frame(height: 0.5)
                    }
                }

                Rectangle()
                    .fill(FGTheme.hairline)
                    .frame(height: 0.5)
                    .padding(.top, rows.isEmpty ? 0 : 2)

                Button(action: showSegments) {
                    HStack {
                        Text("查看整晚全部时段")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(FGTheme.inkSecondary)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                    .padding(.top, 10)
                    .padding(.bottom, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - 深度解读二级页

private struct NightAnalysis: View {
    let night: SleepNight
    let readings: NightReadings?
    let date: Date
    let data: ReviewData

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                SleepTrendsView(date: date, data: data)
                continuityCard
                if let readings {
                    readingsCard(readings)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .fgSoftScrollEdges()
        .background(FGSatinBackdrop())
        .tint(FGTheme.brand)
        .navigationTitle("深度解读")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var continuityCard: some View {
        let totalGap = night.gaps.reduce(0) { $0 + $1.duration }
        var cells: [FGStatFooterGrid.Cell] = [
            .init(label: "最长连续睡眠", value: FGCompactFormat.duration(night.longestSleep.duration)),
            .init(label: "睡眠中点", value: night.midpoint.sleepTime)
        ]
        if let latency = night.latency {
            cells.append(.init(label: "入睡耗时", value: FGCompactFormat.duration(latency)))
        } else if !night.gaps.isEmpty {
            cells.append(.init(label: "记录空缺", value: FGCompactFormat.duration(totalGap), tint: FGTheme.inkSecondary))
        }

        let stages: [SleepPhase] = [.deep, .core, .rem, .awake, .asleep]
        let activeStages = stages.filter { !night.runs(for: $0).isEmpty }

        return FGCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                Text("睡眠连续性与分期")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)

                FGStatFooterGrid(cells: cells, topBordered: false)

                if let bed = night.bed {
                    HStack {
                        Text("卧床区间")
                            .foregroundStyle(FGTheme.inkSecondary)
                        Spacer()
                        Text("\(bed.sleepRange) · \(DurationFormat.text(bed.duration))")
                            .foregroundStyle(FGTheme.brand)
                            .monospacedDigit()
                    }
                    .font(.system(size: 12.5))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(FGRecess(cornerRadius: 12))
                }

                if !night.gaps.isEmpty {
                    HStack(spacing: 8) {
                        SleepStageSwatch(phase: nil, isGap: true, size: 9)
                        Text("记录空缺 \(DurationFormat.text(totalGap)) 未计入实睡或清醒，连续睡眠在空缺处中断。")
                            .font(.system(size: 12))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(FGRecess(cornerRadius: 12))
                }

                VStack(spacing: 0) {
                    ForEach(Array(activeStages.enumerated()), id: \.element) { idx, phase in
                        let spans = night.runs(for: phase)
                        if let longest = spans.max(by: { $0.duration < $1.duration }) {
                            let total = spans.reduce(0) { $0 + $1.duration }
                            let share = night.share(of: phase)
                            let ratio = share ?? min(1, total / max(1, night.interval.duration))
                            let firstHalf = DateInterval(start: night.interval.start, end: night.midpoint)
                            let early = spans.compactMap { $0.intersection(with: firstHalf) }.reduce(0) { $0 + $1.duration }
                            let late = max(0, total - early)

                            VStack(alignment: .leading, spacing: 7) {
                                HStack(alignment: .firstTextBaseline, spacing: 7) {
                                    SleepStageSwatch(phase: phase, size: 9)
                                    Text(phase.sleepLabel)
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundStyle(FGTheme.brand)
                                    if let share {
                                        Text(share.formatted(.percent))
                                            .font(.system(size: 12, weight: .medium))
                                            .foregroundStyle(FGTheme.inkSecondary)
                                            .monospacedDigit()
                                    }
                                    Spacer()
                                    Text(DurationFormat.text(total))
                                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                                        .foregroundStyle(FGTheme.brand)
                                        .monospacedDigit()
                                }

                                GeometryReader { geo in
                                    ZStack(alignment: .leading) {
                                        Capsule().fill(FGTheme.recessFill)
                                        Capsule()
                                            .fill(phase.tint)
                                            .frame(width: max(4, geo.size.width * min(1, max(0, ratio))))
                                    }
                                }
                                .frame(height: 4.5)

                                HStack(spacing: 8) {
                                    Text("\(spans.count) 段 · 最长 \(longest.sleepRange)")
                                    Spacer(minLength: 4)
                                    Text("前半夜 \(FGCompactFormat.duration(early)) · 后半夜 \(FGCompactFormat.duration(late))")
                                }
                                .font(.system(size: 11.5))
                                .foregroundStyle(FGTheme.inkTertiary)
                                .monospacedDigit()
                                .lineLimit(2)

                                if phase == .asleep {
                                    Text("已计入实际睡眠时长，具体分期未知。")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(FGTheme.inkSecondary)
                                }
                            }
                            .padding(.vertical, 12)

                            if idx < activeStages.count - 1 {
                                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                            }
                        }
                    }
                }
            }
        }
    }

    private func readingsCard(_ readings: NightReadings) -> some View {
        let metrics: [HealthMetric] = [.heartRate, .hrv].filter {
            ($0 == .hrv ? readings.hrv : readings.heart) != nil
        }
        return Group {
            if !metrics.isEmpty {
                FGCard(padding: 18) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("夜间身体测量")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)

                        ForEach(Array(metrics.enumerated()), id: \.element) { idx, metric in
                            if let stats = metric == .hrv ? readings.hrv : readings.heart {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(metric.title)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(FGTheme.brand)
                                        SemanticBadge(text: "\(stats.count) 次实测")
                                        Spacer()
                                        Text("均 \(Int(stats.average.rounded())) \(metric.unit)")
                                            .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                            .foregroundStyle(metric == .hrv ? FGTheme.feelingGreen : FGTheme.brand)
                                            .monospacedDigit()
                                    }

                                    Text("范围 \(Int(stats.minimum.value.rounded())) – \(Int(stats.maximum.value.rounded())) \(metric.unit)（最低 \(stats.minimum.date.sleepTime)）")
                                        .font(.system(size: 12))
                                        .foregroundStyle(FGTheme.inkSecondary)
                                        .monospacedDigit()

                                    let beforeItems = readings.before.filter { $0.metric == metric }
                                    let afterItems = readings.after.filter { $0.metric == metric }
                                    if !beforeItems.isEmpty || !afterItems.isEmpty {
                                        HStack(spacing: 8) {
                                            if !beforeItems.isEmpty {
                                                let avg = beforeItems.reduce(0) { $0 + $1.value } / Double(beforeItems.count)
                                                windowStatPill(title: "入睡前 30 分", value: "\(Int(avg.rounded())) \(metric.unit)", count: beforeItems.count)
                                            }
                                            if !afterItems.isEmpty {
                                                let avg = afterItems.reduce(0) { $0 + $1.value } / Double(afterItems.count)
                                                windowStatPill(title: "醒来后 30 分", value: "\(Int(avg.rounded())) \(metric.unit)", count: afterItems.count)
                                            }
                                        }
                                    }
                                }

                                if idx < metrics.count - 1 {
                                    Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func windowStatPill(title: String, value: String, count: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 11))
                .foregroundStyle(FGTheme.inkTertiary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value)
                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                    .foregroundStyle(FGTheme.brand)
                Text("(\(count)次)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(FGTheme.inkTertiary)
            }
            .monospacedDigit()
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(FGRecess(cornerRadius: 11))
    }
}
#endif
