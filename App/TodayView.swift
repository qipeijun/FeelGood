#if os(iOS)
import SwiftUI
import UserNotifications
import FeelingJournal

struct TodayView: View {
    let today: Date
    let data: ReviewData
    let entries: [FeelingEntry]
    let stressJournal: StressJournal
    let stressRefreshFailed: Bool
    let journalFailed: Bool
    let reloadJournal: () -> Void
    let reloadHealth: () async -> Void
    let authorizeHealth: () async -> Void
    let confirmNap: (Nap) -> Void
    let openDay: (Date) -> Void
    let openTrend: (TrendAxis) -> Void
    let openQuickLog: (FeelingKind) -> Void
    let openStressSettings: () -> Void
    let openEvidence: (StressAssessment) -> Void
    let openRelaxation: (Relaxation.Kind) -> Void
    let openMeasurement: () -> Void
    let openCalibration: () -> Void
    let openWeeklyInsights: () -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var napConfirmTick = 0
    @State private var notificationsDenied = false

    private let updates = VersionCheck.shared

    private var referenceNow: Date {
        calendar.isDateInToday(today) ? Date() : today
    }

    private var analysis: ReviewAnalysis? {
        guard let result = data.analysis,
              calendar.isDate(result.index.now, inSameDayAs: referenceNow),
              calendar.timeZone == result.index.calendar.timeZone else { return nil }
        return result
    }

    private var hasAnyHealthSample: Bool {
        !data.health.sleep.isEmpty || !data.health.readings.isEmpty || !data.health.workouts.isEmpty
    }

    private var shouldShowHealthConnect: Bool {
        guard data.canReadHealth else { return false }
        if data.needsHealthAuthorization || data.authorizationError != nil { return true }
        return !hasAnyHealthSample && !data.healthFailed && !data.loading && data.hasCompletedInitialLoad
    }

    private var bentoRow: AnyLayout {
        typeSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
    }

    var body: some View {
        let sleep = data.sleep(on: referenceNow, calendar: calendar)
        let sleepSummary = SleepStageSummary.build(from: sleep)
        let result = analysis
        let loading = result == nil || (!data.hasLocalSnapshot && data.canReadHealth && !data.hasCompletedInitialLoad)

        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(referenceNow.formatted(.dateTime.month().day().weekday(.wide)))
                    .font(.system(size: 13, weight: .medium))
                    .tracking(0.2)
                    .foregroundStyle(FGTheme.inkSecondary)
                    .padding(.horizontal, 4)

                errorAlerts

                if shouldShowHealthConnect {
                    healthConnectBanner
                }

                summaryCard(result?.recent, loading: loading)

                Group {
                    if result?.recent.lastNight != nil || loading {
                        sleepCard(result, summary: sleepSummary)
                    }

                    bentoRow {
                        bodyCard(result)
                        weightCard(result)
                    }

                    stepsCard(result)

                    if result?.recent.lastNight == nil && !loading {
                        sleepCard(result, summary: sleepSummary)
                    }
                }
                .redacted(reason: loading ? .placeholder : [])
                .accessibilityHidden(loading)
                .disabled(loading)

                if let nap = sleep.naps.first(where: { $0.status == .pending }) {
                    pendingNapBanner(nap)
                }
                if notificationsDenied {
                    notificationDeniedBanner
                }

                quietFooter
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 24)
        }
        .fgSoftScrollEdges()
        .background(FGSatinBackdrop())
        .navigationTitle("今天")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { openQuickLog(.mood) } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("记此刻")

                Button(action: openStressSettings) {
                    Image(systemName: "gearshape")
                        .overlay(alignment: .topTrailing) {
                            if updates.available {
                                Circle()
                                    .fill(FGTheme.brand)
                                    .frame(width: 5.5, height: 5.5)
                                    .offset(x: 2, y: -1)
                            }
                        }
                }
                .accessibilityLabel(updates.available ? "设置，有新版本可下载" : "设置")
            }
        }
        .task { if !updates.checked { await updates.check() } }
        .task(id: scenePhase) {
            if scenePhase == .active { await checkNotificationPermission() }
        }
        .sensoryFeedback(.success, trigger: napConfirmTick)
        .refreshable { await reloadHealth() }
    }

    // MARK: - Card 1: 近期状态 · 较上月 + 3 主观快记槽

    private func summaryCard(_ recent: RecentSummary?, loading: Bool) -> some View {
        let items: [FGDeltaItem] = [ComparisonMetric.sleep, .hrv, .steps].map { metric in
            let item = recent?.evidence.first { $0.comparison.metric == metric }
            let tint: Color = item?.comparison.previous.difference == nil
                ? FGTheme.inkTertiary
                : (item?.comparison.previous.tint ?? FGTheme.brand)
            return FGDeltaItem(
                label: item?.title ?? metric.title,
                value: item?.text ?? "暂无",
                tint: tint
            )
        }

        return FGCard(padding: 20, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .center) {
                    Text("近期状态 · 较上月")
                        .font(.system(size: 12, weight: .medium))
                        .tracking(0.2)
                        .foregroundStyle(FGTheme.inkSecondary)
                    Spacer()
                    Button { openDay(referenceNow) } label: {
                        HStack(spacing: 2) {
                            Text("时间线")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .semibold))
                        }
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(FGTheme.inkSecondary)
                    }
                    .buttonStyle(.plain)
                }

                Text(recent?.headline ?? "记录还不够，暂时无法比较")
                    .font(.system(size: 22, weight: .bold))
                    .tracking(-0.6)
                    .lineSpacing(3)
                    .foregroundStyle(FGTheme.brand)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 11)
                    .redacted(reason: loading ? .placeholder : [])

                FGDeltaStrip(items: items, spread: true)
                    .padding(.top, 11)
                    .redacted(reason: loading ? .placeholder : [])

                Rectangle()
                    .fill(FGTheme.hairline)
                    .frame(height: 0.5)
                    .padding(.top, 14)
                    .padding(.bottom, 13)

                HStack(spacing: 8) {
                    ForEach(FeelingKind.allCases) { kind in
                        subjectiveSlot(kind: kind, entry: recent?.checkIns[kind])
                            .redacted(reason: recent == nil ? .placeholder : [])
                            .accessibilityHidden(recent == nil)
                    }
                }
            }
        }
    }

    private func subjectiveSlot(kind: FeelingKind, entry: FeelingEntry?) -> some View {
        let feeling = entry?.feeling
        let label = kind == .pressure ? "压力" : kind.title
        let valueText = journalFailed ? "失败" : (feeling?.descriptor.title ?? "+ 记")
        let isEmpty = feeling == nil && !journalFailed

        return Button { openQuickLog(kind) } label: {
            HStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(FGTheme.inkTertiary)
                    .lineLimit(1)
                Spacer(minLength: 2)
                HStack(spacing: 3) {
                    if let feeling, kind == .mood, !journalFailed {
                        FGMoodGlyph(feeling: feeling)
                            .frame(width: 15, height: 15)
                            .accessibilityHidden(true)
                    }
                    Text(valueText)
                        .font(.system(size: 11.5, weight: isEmpty ? .medium : .semibold))
                        .foregroundStyle(isEmpty ? FGTheme.inkTertiary : FGTheme.brand)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, minHeight: 38)
            .background(FGRecess(cornerRadius: 12))
        }
        .buttonStyle(FGPressButtonStyle(scale: 0.96))
        .accessibilityLabel("\(kind.title)，\(feeling?.descriptor.title ?? "未记录")，轻点记录")
    }

    // MARK: - Card 2: 昨夜睡眠（有数据置顶，未戴表自然下沉）

    private func sleepCard(_ result: ReviewAnalysis?, summary: SleepStageSummary?) -> some View {
        let night = result?.recent.lastNight
        let comparison = result?.homeHealth.sleep

        return Button { openTrend(.sleep) } label: {
            FGCard(padding: 20, cornerRadius: 24) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("昨夜睡眠")
                            .font(.system(size: 12, weight: .medium))
                            .tracking(0.2)
                            .foregroundStyle(FGTheme.inkSecondary)
                        Spacer()
                        if night != nil, let summary {
                            Text("\(summary.start.formatted(.dateTime.hour().minute())) – \(summary.end.formatted(.dateTime.hour().minute()))")
                                .font(.system(size: 11.5, weight: .medium))
                                .monospacedDigit()
                                .foregroundStyle(FGTheme.inkTertiary)
                        } else if night == nil {
                            Text("未戴表")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(FGTheme.inkTertiary)
                        }
                    }

                    if let night {
                        HStack(alignment: .bottom, spacing: 12) {
                            FGDurationHero(duration: night.duration, size: 32)
                            Spacer(minLength: 6)
                            sleepStageMiniBar(deep: night.deepPercent, rem: night.remPercent)
                        }
                        .padding(.top, 12)
                    } else {
                        HStack(alignment: .bottom, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("昨夜未佩戴")
                                    .font(.system(size: 20, weight: .semibold))
                                    .tracking(-0.4)
                                    .foregroundStyle(FGTheme.inkSecondary)
                                Text("不影响白天心率与状态记录")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(FGTheme.inkTertiary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                            }
                            Spacer(minLength: 4)
                            compactWeekBars(result?.homeHealth.days ?? [], sleep: true, width: 118, height: 42)
                        }
                        .padding(.top, 12)
                    }

                    comparisonStrip(comparison, avgLabel: "本周均", prevLabel: "较上周")
                }
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func sleepStageMiniBar(deep: Int?, rem: Int?) -> some View {
        let deepVal = max(0, min(100, deep ?? 0))
        let remVal = max(0, min(100 - deepVal, rem ?? 0))
        let coreVal = max(0, 100 - deepVal - remVal)
        let hasStages = deep != nil || rem != nil

        return VStack(alignment: .trailing, spacing: 5) {
            HStack(spacing: 8) {
                Text("深睡 \(deep.map { "\($0)%" } ?? "–")")
                Text("快速眼动 \(rem.map { "\($0)%" } ?? "–")")
            }
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(FGTheme.inkTertiary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)

            GeometryReader { geo in
                let totalW = max(1, geo.size.width - 4)
                HStack(spacing: 2) {
                    if hasStages {
                        if deepVal > 0 {
                            Capsule().fill(FGTheme.sleepDeep)
                                .frame(width: totalW * CGFloat(deepVal) / 100)
                        }
                        if coreVal > 0 {
                            Capsule().fill(FGTheme.sleepCore)
                                .frame(width: totalW * CGFloat(coreVal) / 100)
                        }
                        if remVal > 0 {
                            Capsule().fill(FGTheme.sleepREM)
                                .frame(width: totalW * CGFloat(remVal) / 100)
                        }
                    } else {
                        Capsule().fill(FGTheme.barMid)
                    }
                }
            }
            .frame(height: 6)
        }
        .frame(width: 136)
    }

    // MARK: - Card 3: 双列对称 Bento（身体状态 + 体重）

    private func bodyCard(_ result: ReviewAnalysis?) -> some View {
        let summary = StressSummaryPresentation.build(
            journal: stressJournal,
            now: referenceNow,
            calendar: calendar
        )
        let latestAssessment = summary.assessmentID.flatMap { id in
            stressJournal.history.first { $0.id == id }
        }
        let pulse = stressJournal.history.reversed().lazy
            .prefix { calendar.isDate($0.measured, inSameDayAs: referenceNow) }
            .compactMap { assessment in
                assessment.samples.last {
                    $0.metric == .pulse && $0.context == .still &&
                    $0.measured <= referenceNow && calendar.isDate($0.measured, inSameDayAs: referenceNow)
                }
            }.first

        let hrv = result?.index.value(.hrv, on: referenceNow) ?? summary.hrvMS
        let resting = result?.index.value(.restingHeartRate, on: referenceNow)
        let displayPulse = pulse?.value ?? summary.pulseBPM
        let displayTime = pulse?.measured ?? summary.measuredAt
        let hrvDelta = result?.home[.hrv]?.previous

        let pulseDiffText: String? = {
            guard let bpm = displayPulse, let ref = latestAssessment?.pulseReference?.median else { return nil }
            let diff = Int((bpm - ref).rounded())
            if diff == 0 { return "和平时相近" }
            return diff < 0 ? "↓ \(abs(diff)) 次/分" : "↑ \(diff) 次/分"
        }()

        let pulseDiffTint: Color = {
            guard let bpm = displayPulse, let ref = latestAssessment?.pulseReference?.median else { return FGTheme.brand }
            let diff = Int((bpm - ref).rounded())
            if diff < 0 { return FGTheme.feelingGreen }
            if diff > 4 { return FGTheme.feelingAmber }
            return FGTheme.brand
        }()

        return FGCard(padding: 16, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("身体状态")
                        .font(.system(size: 12, weight: .medium))
                        .tracking(0.2)
                        .foregroundStyle(FGTheme.inkSecondary)
                    Spacer(minLength: 4)
                    if let displayTime {
                        Text(displayTime.formatted(.dateTime.hour().minute()))
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                }

                Group {
                    if let displayPulse {
                        FGHeroNumber(number: String(format: "%.0f", displayPulse), unit: "次/分", size: 32)
                    } else if let resting {
                        FGHeroNumber(number: String(format: "%.0f", resting), unit: "次/分", size: 32)
                    } else {
                        Text("暂无")
                            .font(.system(size: 26, weight: .bold, design: .rounded))
                            .foregroundStyle(FGTheme.inkSecondary)
                    }
                }
                .padding(.top, 12)

                VStack(spacing: 4.5) {
                    if let pulseDiffText {
                        FGBentoDeltaRow(label: "比平时", value: pulseDiffText, tint: pulseDiffTint)
                    } else {
                        FGBentoDeltaRow(
                            label: "静息心率",
                            value: resting.map { String(format: "%.0f 次/分", $0) } ?? "暂无",
                            tint: resting == nil ? FGTheme.inkTertiary : FGTheme.brand
                        )
                    }
                    FGBentoDeltaRow(
                        label: "恢复力",
                        value: hrv.map { String(format: "%.1f ms", $0) } ?? "暂无",
                        tint: hrv == nil ? FGTheme.inkTertiary : (hrvDelta?.isImprovement == true ? FGTheme.feelingGreen : FGTheme.brand)
                    )
                }
                .padding(.top, 10)
                .overlay(alignment: .top) {
                    Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                }
                .padding(.top, 12)

                Spacer(minLength: 12)

                HStack {
                    Button {
                        openRelaxation(.breathing)
                    } label: {
                        FGGlassPillLabel(text: "1分钟呼吸", compact: true)
                    }
                    .buttonStyle(FGPressButtonStyle(scale: 0.94))

                    Spacer(minLength: 4)

                    Button {
                        if let latestAssessment {
                            openEvidence(latestAssessment)
                        } else {
                            openTrend(.pressure)
                        }
                    } label: {
                        HStack(spacing: 2) {
                            Text("说明")
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkTertiary)
                    }
                    .buttonStyle(.plain)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 162, alignment: .topLeading)
        }
        .contentShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
        .onTapGesture {
            if let latestAssessment {
                openEvidence(latestAssessment)
            } else {
                openTrend(.pressure)
            }
        }
    }

    private func weightCard(_ result: ReviewAnalysis?) -> some View {
        let reading = result?.recent.latestWeight
        let item = result?.home[.weight]
        let sparkPoints: [Double] = {
            guard let lines = result?.weightLines[.month], let lastLine = lines.last else { return [] }
            return lastLine.points.suffix(8).map(\.average)
        }()

        return Button { openTrend(.weight) } label: {
            FGCard(padding: 16, cornerRadius: 24) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 4) {
                        Text("体重")
                            .font(.system(size: 12, weight: .medium))
                            .tracking(0.2)
                            .foregroundStyle(FGTheme.inkSecondary)
                        Spacer(minLength: 2)
                        Text(reading.map(weightSource) ?? "暂无称重")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(FGTheme.inkTertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }

                    Group {
                        if let reading {
                            FGHeroNumber(number: String(format: "%.1f", reading.value), unit: "kg", size: 32)
                        } else {
                            Text("暂无")
                                .font(.system(size: 26, weight: .bold, design: .rounded))
                                .foregroundStyle(FGTheme.inkSecondary)
                        }
                    }
                    .padding(.top, 12)

                    VStack(spacing: 4.5) {
                        FGBentoDeltaRow(
                            label: "较上月",
                            value: item.map { $0.changeText($0.previous) } ?? "暂无",
                            tint: item?.previous.difference == nil ? FGTheme.inkTertiary : FGTheme.brand
                        )
                        FGBentoDeltaRow(
                            label: "较今年",
                            value: item.map { $0.changeText($0.secondary) } ?? "暂无",
                            tint: item?.secondary.difference == nil ? FGTheme.inkTertiary : FGTheme.brand
                        )
                    }
                    .padding(.top, 10)
                    .overlay(alignment: .top) {
                        Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                    }
                    .padding(.top, 12)

                    Spacer(minLength: 12)

                    weightSparkline(sparkPoints)
                        .frame(height: 22)
                }
                .frame(maxWidth: .infinity, minHeight: 162, alignment: .topLeading)
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func weightSparkline(_ values: [Double]) -> some View {
        Canvas { context, size in
            guard values.count >= 2,
                  let low = values.min(),
                  let high = values.max() else {
                var baseline = Path()
                baseline.move(to: CGPoint(x: 2, y: size.height * 0.55))
                baseline.addLine(to: CGPoint(x: size.width - 2, y: size.height * 0.55))
                context.stroke(baseline, with: .color(FGTheme.hairlineStrong), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                return
            }

            let span = max(0.2, high - low)
            let pts: [CGPoint] = values.enumerated().map { idx, val in
                let x = 3 + (size.width - 8) * CGFloat(idx) / CGFloat(values.count - 1)
                let norm = CGFloat((val - low) / span)
                let y = 4 + (size.height - 8) * (1 - norm)
                return CGPoint(x: x, y: y)
            }

            var path = Path()
            path.move(to: pts[0])
            for i in 1..<pts.count {
                let prev = pts[i - 1]
                let cur = pts[i]
                let midX = (prev.x + cur.x) / 2
                path.addCurve(to: cur, control1: CGPoint(x: midX, y: prev.y), control2: CGPoint(x: midX, y: cur.y))
            }
            context.stroke(path, with: .color(FGTheme.barHigh), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))

            if let last = pts.last {
                context.fill(Path(ellipseIn: CGRect(x: last.x - 2.8, y: last.y - 2.8, width: 5.6, height: 5.6)), with: .color(FGTheme.brand))
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: - Card 4: 今日步数 · 近 7 日

    private func stepsCard(_ result: ReviewAnalysis?) -> some View {
        let value = result?.homeHealth.days.last?.steps
        let cutoffText: String = {
            if let cutoff = data.snapshotDate, calendar.isDate(cutoff, inSameDayAs: referenceNow) {
                return "截至 \(cutoff.formatted(.dateTime.hour().minute()))"
            }
            return "按完整日对照"
        }()

        return Button { openTrend(.activity) } label: {
            FGCard(padding: 20, cornerRadius: 24) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("今日步数 · 近 7 日")
                            .font(.system(size: 12, weight: .medium))
                            .tracking(0.2)
                            .foregroundStyle(FGTheme.inkSecondary)
                        Spacer()
                        Text(cutoffText)
                            .font(.system(size: 11.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.inkTertiary)
                    }

                    HStack(alignment: .bottom, spacing: 12) {
                        if let value {
                            FGHeroNumber(
                                number: value.formatted(.number.precision(.fractionLength(0))),
                                unit: "步",
                                size: 34
                            )
                        } else {
                            Text("暂无记录")
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                                .foregroundStyle(FGTheme.inkSecondary)
                        }
                        Spacer(minLength: 4)
                        compactWeekBars(result?.homeHealth.days ?? [], sleep: false, width: 146, height: 52)
                    }
                    .padding(.top, 12)

                    comparisonStrip(result?.home[.steps], avgLabel: "本月日均", prevLabel: "较上月")
                }
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func compactWeekBars(_ days: [HomeHealth.Day], sleep: Bool, width: CGFloat, height: CGFloat) -> some View {
        let peak = max(1, days.compactMap { sleep ? $0.night : $0.steps }.max() ?? 0)
        let barAreaHeight = max(16, height - 15)

        return HStack(alignment: .bottom, spacing: 5) {
            ForEach(days) { day in
                let value = sleep ? day.night : day.steps
                let ongoing = !sleep && calendar.isDate(day.id, inSameDayAs: referenceNow)
                let weekday = ["日", "一", "二", "三", "四", "五", "六"][calendar.component(.weekday, from: day.id) - 1]
                let ratio = value.map { max(0.14, min(1.0, CGFloat($0 / peak))) } ?? 0
                let fill: Color = {
                    guard let value else { return .clear }
                    if ongoing { return .clear }
                    let r = value / peak
                    if r >= 0.80 { return FGTheme.barHigh }
                    if r >= 0.45 { return FGTheme.barMid }
                    return FGTheme.barLow
                }()

                VStack(spacing: 5) {
                    ZStack(alignment: .bottom) {
                        Color.clear.frame(height: barAreaHeight)
                        if value != nil {
                            let h = max(4, barAreaHeight * ratio)
                            RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                .fill(fill)
                                .overlay {
                                    if ongoing {
                                        RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                                            .strokeBorder(FGTheme.inkSecondary, style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2]))
                                    }
                                }
                                .frame(maxWidth: 12)
                                .frame(height: h)
                        } else {
                            RoundedRectangle(cornerRadius: 1)
                                .fill(FGTheme.inkTertiary)
                                .frame(width: 7, height: 1.5)
                                .padding(.bottom, 2)
                        }
                    }
                    Text(weekday)
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(ongoing ? FGTheme.brand : FGTheme.inkTertiary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("星期\(weekday)")
                .accessibilityValue(sleep ? DurationFormat.text(value) : value.map { "\(Int($0.rounded())) 步" } ?? "暂无记录")
            }
        }
        .frame(width: width, height: height)
    }

    private func comparisonStrip(_ comparison: PeriodComparison?, avgLabel: String, prevLabel: String) -> some View {
        let avgText = FGCompactFormat.comparisonValue(comparison)
        let prevText = comparison.map { $0.changeText($0.previous) } ?? "暂无"
        let yearText = comparison.map { $0.changeText($0.secondary) } ?? "暂无"

        let prevTint: Color = comparison?.previous.difference == nil
            ? FGTheme.inkTertiary
            : (comparison?.previous.tint ?? FGTheme.brand)
        let yearTint: Color = comparison?.secondary.difference == nil
            ? FGTheme.inkTertiary
            : (comparison?.secondary.tint ?? FGTheme.brand)

        return FGDeltaStrip(
            items: [
                FGDeltaItem(label: avgLabel, value: avgText, tint: comparison?.current.average == nil ? FGTheme.inkTertiary : FGTheme.brand),
                FGDeltaItem(label: prevLabel, value: prevText, tint: prevTint),
                FGDeltaItem(label: "较今年", value: yearText, tint: yearTint)
            ],
            topBordered: true,
            spread: true
        )
        .padding(.top, 14)
    }

    private func weightSource(_ reading: HealthReading) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: reading.date),
                                          to: calendar.startOfDay(for: referenceNow)).day ?? 0
        let date = days == 0 ? "今日" : "\(days)天前"
        return reading.source.isEmpty ? date : "\(date) · \(reading.source)"
    }

    // MARK: - 静默底部导航脚与条件提示条

    private var quietFooter: some View {
        let cal = CalibrationPresentation.build(calibration: stressJournal.calibration, now: referenceNow, calendar: calendar)
        let calText: String = {
            if case .active(let day, let total) = cal.phase {
                return "习惯校准 \(day)/\(total) 天"
            }
            return "习惯校准计划"
        }()

        return HStack(spacing: 14) {
            Button(calText, action: openCalibration)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(FGTheme.inkTertiary)
                .buttonStyle(.plain)

            Text("·")
                .font(.system(size: 11.5))
                .foregroundStyle(FGTheme.inkTertiary)

            Button(action: openWeeklyInsights) {
                HStack(spacing: 2) {
                    Text("看本周回顾")
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9.5, weight: .semibold))
                }
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(FGTheme.inkSecondary)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private var errorAlerts: some View {
        if data.healthFailed {
            alertActionBanner(title: "健康数据未能刷新，以下仅显示已有记录", actionTitle: "重试") {
                Task { await reloadHealth() }
            }
        }
        if stressRefreshFailed {
            alertActionBanner(title: "日间心率记录刷新失败，已保留上次状态", actionTitle: "重试") {
                Task { await reloadHealth() }
            }
        }
        if journalFailed {
            alertActionBanner(title: "感受记录暂时无法读取", actionTitle: "重试", action: reloadJournal)
        }
        if data.storageFailed {
            Text("部分本地资料暂时无法读取")
                .font(.footnote)
                .foregroundStyle(FGTheme.inkSecondary)
                .padding(.horizontal, 4)
        }
    }

    private func alertActionBanner(title: String, actionTitle: String, action: @escaping () -> Void) -> some View {
        FGCard(padding: 14, cornerRadius: 20) {
            HStack(spacing: 10) {
                Text(title)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(FGTheme.inkSecondary)
                Spacer()
                Button(action: action) {
                    FGGlassPillLabel(text: actionTitle, active: true, compact: true)
                }
                .buttonStyle(FGPressButtonStyle())
            }
        }
    }

    private var healthConnectBanner: some View {
        let busy = data.loading || data.requestingHealthAccess
        let request = data.canRequestHealthAccess
        return FGCard(padding: 16, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 8) {
                bentoRow {
                    HStack(spacing: 10) {
                        Image(systemName: "heart.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                            .frame(width: 34, height: 34)
                            .background(FGRecess(cornerRadius: 11))
                        Text(request ? "连接苹果健康" : "暂无可读的健康记录")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(FGTheme.brand)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        Task {
                            if request { await authorizeHealth() }
                            else { await reloadHealth() }
                        }
                    } label: {
                        Text(busy ? "处理中" : (request ? "选择项目" : "重新读取"))
                            .font(.caption.weight(.semibold))
                            .fixedSize(horizontal: true, vertical: false)
                            .foregroundStyle(FGTheme.onBrand)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(Capsule().fill(FGTheme.brand))
                    }
                    .buttonStyle(FGPressButtonStyle())
                    .disabled(busy)
                }

                if request {
                    Text("在系统弹窗中选择睡眠、步数等项目，点「允许」。好状态只读取，不写入。")
                        .font(.caption)
                        .foregroundStyle(FGTheme.inkSecondary)
                } else {
                    HealthPermissionGuide()
                }
                if let error = data.authorizationError {
                    Text("授权未完成：\(error)")
                        .font(.caption2)
                        .foregroundStyle(FGTheme.feelingAmber)
                }
            }
        }
    }

    private func pendingNapBanner(_ nap: Nap) -> some View {
        let minutes = max(1, Int(nap.end.timeIntervalSince(nap.start) / 60))
        return FGCard(padding: 16, cornerRadius: 22) {
            HStack(spacing: 12) {
                Image(systemName: "moon.zzz.fill")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(FGTheme.feelingAmber)
                    .frame(width: 34, height: 34)
                    .background(
                        RoundedRectangle(cornerRadius: 11, style: .continuous)
                            .fill(FGTheme.feelingAmber.opacity(0.14))
                    )

                VStack(alignment: .leading, spacing: 2) {
                    Text("待确认午睡 · \(minutes) 分钟")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FGTheme.brand)
                    Text("\(nap.start.formatted(.dateTime.hour().minute()))–\(nap.end.formatted(.dateTime.hour().minute())) · 确认后计入全天睡眠")
                        .font(.caption)
                        .foregroundStyle(FGTheme.inkSecondary)
                }
                Spacer()
                Button {
                    napConfirmTick += 1
                    withAnimation(reduceMotion ? nil : FGMotion.standard) {
                        confirmNap(nap)
                    }
                } label: {
                    Text("确认")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FGTheme.onBrand)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                        .background(Capsule().fill(FGTheme.brand))
                }
                .buttonStyle(FGPressButtonStyle())
            }
        }
    }

    private var notificationDeniedBanner: some View {
        Button(action: openStressSettings) {
            FGCard(padding: 14, cornerRadius: 20) {
                HStack(spacing: 10) {
                    Image(systemName: "bell.slash.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(FGTheme.feelingAmber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("系统通知未开启")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FGTheme.brand)
                        Text("提醒暂不可用，不影响记录、回顾与随时呼吸")
                            .font(.caption2)
                            .foregroundStyle(FGTheme.inkSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func checkNotificationPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationsDenied = settings.authorizationStatus == .denied
    }
}
#endif
