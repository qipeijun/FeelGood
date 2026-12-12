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

    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var napConfirmTick = 0
    @State private var notificationsDenied = false

    private var referenceNow: Date {
        calendar.isDateInToday(today) ? Date() : today
    }

    @Environment(\.dynamicTypeSize) private var size
    private let updates = VersionCheck.shared

    private var analysis: ReviewAnalysis? {
        guard let result = data.analysis,
              calendar.isDate(result.index.now, inSameDayAs: referenceNow),
              calendar.timeZone == result.index.calendar.timeZone else { return nil }
        return result
    }

    private var hasAnyHealthSample: Bool {
        !data.allHealth.sleep.isEmpty || !data.allHealth.readings.isEmpty || !data.allHealth.workouts.isEmpty
    }

    private var row: AnyLayout {
        size >= .xxLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
    }

    var body: some View {
        let sleep = data.sleep(on: referenceNow, calendar: calendar)
        let result = analysis
        let loading = result == nil || (!data.hasLocalSnapshot && data.canReadHealth && !data.hasCompletedInitialLoad)
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(referenceNow, format: .dateTime.month().day().weekday(.wide))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                errorAlerts
                summaryCard(result?.recent, loading: loading)
                Group {
                    if result?.recent.lastNight != nil || loading { sleepCard(result) }
                    row {
                        bodyCard(result)
                        weightCard(result)
                    }
                    stepsCard(result)
                    if result?.recent.lastNight == nil && !loading { sleepCard(result) }
                }
                .redacted(reason: loading ? .placeholder : [])
                .accessibilityHidden(loading)
                .disabled(loading)

                if data.canReadHealth && !hasAnyHealthSample && !data.loading && data.hasCompletedInitialLoad {
                    healthConnectBanner
                }
                if let nap = sleep.naps.first(where: { $0.status == .pending }) {
                    pendingNapBanner(nap)
                }
                daytimeStressCard()
                if notificationsDenied { notificationDeniedBanner }
                calibrationActiveBanner
                if !loading { todayTimelinePreview(sleep) }
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 36)
        }
        .background(FGSatinBackdrop())
        .navigationTitle("今天")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { openQuickLog(.pressure) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("记录此刻感受")
                Button(action: openStressSettings) {
                    Image(systemName: "gearshape")
                        .overlay(alignment: .topTrailing) {
                            if updates.available {
                                Circle().fill(.white)
                                    .frame(width: 5, height: 5)
                                    .overlay(Circle().stroke(FGTheme.cardStroke, lineWidth: 1))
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

    private func summaryCard(_ recent: RecentSummary?, loading: Bool) -> some View {
        FGCard(padding: 18, cornerRadius: 26) {
            VStack(alignment: .leading, spacing: 14) {
                Button { openDay(referenceNow) } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        heading("近期状态 · 较上月")
                        Text(recent?.headline ?? "记录还不够，暂时无法比较")
                            .font(.title2.weight(.semibold))
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(minHeight: 54, alignment: .topLeading)
                        row {
                            ForEach([ComparisonMetric.sleep, .hrv, .steps], id: \.self) { metric in
                                let item = recent?.evidence.first { $0.comparison.metric == metric }
                                stat(item?.title ?? metric.title, item?.text ?? "暂无对比")
                            }
                        }
                    }
                    .redacted(reason: loading ? .placeholder : [])
                }
                .buttonStyle(.plain)
                .accessibilityHidden(loading)
                .disabled(loading)
                Divider()
                row {
                    ForEach(FeelingKind.allCases) { kind in
                        let feeling = recent?.checkIns[kind]?.feeling
                        let value = journalFailed ? "读取失败" : feeling?.descriptor.title ?? "未填写"
                        Button { openQuickLog(kind) } label: {
                            VStack(spacing: 5) {
                                Text(kind == .pressure ? "压力" : kind.title)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                HStack(spacing: 3) {
                                    if let feeling, kind == .mood, !journalFailed {
                                        FGMoodGlyph(feeling: feeling).frame(width: 21, height: 21)
                                    } else if feeling == nil {
                                        Image(systemName: "plus").font(.caption)
                                    }
                                    Text(value).font(.subheadline.weight(.semibold))
                                }
                                .frame(minHeight: 22)
                            }
                            .frame(maxWidth: .infinity, minHeight: 62)
                            .background(FGTheme.brandSoft, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .buttonStyle(FGPressButtonStyle())
                        .accessibilityLabel("\(kind.title)，\(value)，记录感受")
                        .redacted(reason: recent == nil ? .placeholder : [])
                        .accessibilityHidden(recent == nil)
                    }
                }
            }
        }
    }

    private func heading(_ title: String) -> some View {
        HStack {
            Text(title).font(.subheadline.weight(.semibold))
            Spacer(minLength: 2)
            Image(systemName: "chevron.right").font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(spacing: 5) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .lineLimit(1)
        .minimumScaleFactor(0.72)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private func comparisonBar(_ item: PeriodComparison?, sleep: Bool) -> some View {
        VStack(spacing: 12) {
            Divider()
            row {
                stat(sleep ? "本周夜均" : "本月日均", item?.valueText ?? "暂无记录")
                stat(sleep ? "较上周" : "较上月", item.map { $0.changeText($0.previous) } ?? "暂无对比")
                stat("较今年均", item.map { $0.changeText($0.secondary) } ?? "暂无对比")
            }
        }
    }

    private func sleepCard(_ result: ReviewAnalysis?) -> some View {
        let night = result?.recent.lastNight
        return Button { openTrend(.sleep) } label: {
            FGCard(padding: 16, cornerRadius: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    heading("昨夜睡眠 · 近 7 夜")
                    Text(night.map { DurationFormat.text($0.duration) } ?? "昨夜暂无记录")
                        .font(.title.weight(.semibold)).monospacedDigit()
                    Group {
                        if let night {
                            Text("深睡 \(night.deepPercent.map { "\($0)%" } ?? "未知") · 快速眼动 \(night.remPercent.map { "\($0)%" } ?? "未知")")
                        } else {
                            Text("仅统计主睡眠，不含午睡")
                        }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                    weekBars(result?.homeHealth.days ?? [], sleep: true)
                    comparisonBar(result?.homeHealth.sleep, sleep: true)
                }
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func stepsCard(_ result: ReviewAnalysis?) -> some View {
        let value = result?.homeHealth.days.last?.steps
        return Button { openTrend(.activity) } label: {
            FGCard(padding: 16, cornerRadius: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    heading("今日步数 · 近 7 日")
                    Text(value.map { $0.formatted(.number.precision(.fractionLength(0))) + " 步" } ?? "暂无记录")
                        .font(.title.weight(.semibold)).monospacedDigit()
                    if let cutoff = data.snapshotDate, calendar.isDate(cutoff, inSameDayAs: referenceNow) {
                        Text("截至 \(cutoff.formatted(.dateTime.hour().minute())) · 对比仅含完整日")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("对比仅含完整日").font(.caption).foregroundStyle(.secondary)
                    }
                    weekBars(result?.homeHealth.days ?? [], sleep: false)
                    comparisonBar(result?.home[.steps], sleep: false)
                }
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func weekBars(_ days: [HomeHealth.Day], sleep: Bool) -> some View {
        let peak = max(1, days.compactMap { sleep ? $0.night : $0.steps }.max() ?? 0)
        return HStack(alignment: .bottom, spacing: 6) {
            ForEach(days) { day in
                let value = sleep ? day.night : day.steps
                let ongoing = !sleep && calendar.isDate(day.id, inSameDayAs: referenceNow)
                let bar = RoundedRectangle(cornerRadius: 5)
                let weekday = ["日", "一", "二", "三", "四", "五", "六"][calendar.component(.weekday, from: day.id) - 1]
                VStack(spacing: 5) {
                    ZStack(alignment: .bottom) {
                        bar.fill(FGTheme.brandSoft)
                        if let value {
                            bar.fill(FGTheme.brand.opacity(ongoing ? 0.3 : 0.72))
                                .frame(height: max(2, 50 * CGFloat(value / peak)))
                        } else {
                            Text("–").font(.caption2).foregroundStyle(.secondary)
                        }
                        if ongoing { bar.strokeBorder(FGTheme.brand, style: StrokeStyle(lineWidth: 1, dash: [3, 3])) }
                    }
                    .frame(width: 19, height: 50)
                    Text(weekday).font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("星期\(weekday)")
                .accessibilityValue(sleep ? DurationFormat.text(value) : value.map { "\(Int($0.rounded())) 步" } ?? "暂无记录")
            }
        }
        .frame(maxWidth: .infinity, minHeight: 70)
    }

    private func bodyCard(_ result: ReviewAnalysis?) -> some View {
        let pulse = stressJournal.history.reversed().lazy
            .prefix { calendar.isDate($0.measured, inSameDayAs: referenceNow) }
            .compactMap { assessment in
                assessment.samples.last { $0.metric == .pulse && $0.context == .still &&
                    $0.measured <= referenceNow && calendar.isDate($0.measured, inSameDayAs: referenceNow) }
            }.first
        let hrv = result?.index.value(.hrv, on: referenceNow)
        let resting = result?.index.value(.restingHeartRate, on: referenceNow)
        return Button { openTrend(.pressure) } label: {
            FGCard(padding: 14, cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    heading("身体状态")
                    Text(pulse.map { "静坐心率 · \($0.measured.formatted(.dateTime.hour().minute()))" } ?? "今日静坐心率")
                        .font(.caption).foregroundStyle(.secondary)
                    primaryValue(pulse.map { String(format: "%.0f 次/分", $0.value) })
                    Divider()
                    Text(hrv.map { String(format: "恢复力 %.1f ms", $0) } ?? "恢复力 暂无记录")
                    Text(resting.map { String(format: "静息心率 %.0f 次/分", $0) } ?? "静息心率 暂无记录")
                }
                .font(.caption).monospacedDigit()
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func weightCard(_ result: ReviewAnalysis?) -> some View {
        let reading = result?.recent.latestWeight
        let item = result?.home[.weight]
        return Button { openTrend(.weight) } label: {
            FGCard(padding: 14, cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 8) {
                    heading("体重")
                    Text(reading.map(weightSource) ?? "暂无称重")
                        .font(.caption).foregroundStyle(.secondary)
                    primaryValue(reading.map { String(format: "%.1f kg", $0.value) })
                    Divider()
                    Text("月均较上月 \(item.map { $0.changeText($0.previous) } ?? "暂无对比")")
                    Text("较今年均 \(item.map { $0.changeText($0.secondary) } ?? "暂无对比")")
                }
                .font(.caption).monospacedDigit()
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func primaryValue(_ text: String?) -> some View {
        Text(text ?? "暂无记录").font(.title2.weight(.semibold))
            .lineLimit(1).minimumScaleFactor(0.7)
    }

    private func weightSource(_ reading: HealthReading) -> String {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: reading.date),
                                          to: calendar.startOfDay(for: referenceNow)).day ?? 0
        let date = days == 0 ? "今天" : "\(days)天前"
        return reading.source.isEmpty ? date : "\(date) · \(reading.source)"
    }

    @ViewBuilder
    private var errorAlerts: some View {
        if data.healthFailed {
            alertActionBanner(title: "健康数据未能刷新，以下仅显示已有记录", actionTitle: "重试") {
                Task { await reloadHealth() }
            }
        }
        if stressRefreshFailed {
            alertActionBanner(title: "日间压力记录刷新失败（已保留上次状态）", actionTitle: "重试") {
                Task { await reloadHealth() }
            }
        }
        if journalFailed {
            alertActionBanner(title: "感受记录暂时无法读取", actionTitle: "重试", action: reloadJournal)
        }
        if data.storageFailed {
            Text("部分本地资料暂时无法读取")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)
        }
    }

    private func alertActionBanner(title: String, actionTitle: String, action: @escaping () -> Void) -> some View {
        FGCard(padding: 14, cornerRadius: 20) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                Button(actionTitle, action: action)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(FGTheme.brand)
            }
        }
    }

    private var healthConnectBanner: some View {
        FGCard(padding: 16, cornerRadius: 22) {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(FGTheme.brandSoft))

                VStack(alignment: .leading, spacing: 2) {
                    Text("连接苹果健康")
                        .font(.subheadline.weight(.semibold))
                    Text("只读睡眠、体重、活动与心脏指标")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("连接") {
                    Task { await authorizeHealth() }
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(FGTheme.onBrand)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .background(Capsule().fill(FGTheme.brand))
            }
        }
    }

    private func pendingNapBanner(_ nap: Nap) -> some View {
        let minutes = max(1, Int(nap.end.timeIntervalSince(nap.start) / 60))
        return HStack(spacing: 12) {
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(FGTheme.feelingAmber)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(FGTheme.feelingAmber.opacity(0.14)))

            VStack(alignment: .leading, spacing: 2) {
                Text("待确认午睡 · \(minutes) 分钟")
                    .font(.subheadline.weight(.semibold))
                Text("\(nap.start.formatted(.dateTime.hour().minute()))–\(nap.end.formatted(.dateTime.hour().minute())) · 确认后计入全天睡眠")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("确认") {
                napConfirmTick += 1
                withAnimation(reduceMotion ? nil : FGMotion.standard) {
                    confirmNap(nap)
                }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(FGTheme.onBrand)
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(Capsule().fill(FGTheme.brand))
            .buttonStyle(FGPressButtonStyle())
        }
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(FGTheme.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(FGTheme.feelingAmber.opacity(0.35), lineWidth: 0.8)
        )
    }

    private func daytimeStressCard() -> some View {
        let summary = StressSummaryPresentation.build(
            journal: stressJournal,
            now: referenceNow,
            calendar: calendar
        )
        let latestAssessment = summary.assessmentID.flatMap { id in
            stressJournal.history.first { $0.id == id }
        }
        let tint = FGTheme.color(for: summary.badge)

        return FGCard(padding: 18, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 12) {
                // 上半区：生理估算 / 可核实记录 / 数据状态
                Button {
                    if let latestAssessment {
                        openEvidence(latestAssessment)
                    } else {
                        openTrend(.pressure)
                    }
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: summary.badge.symbolName)
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tint)
                            Text("日间压力 · 生理记录")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tint)
                            Spacer()
                            if let measured = summary.measuredAt {
                                Text(summary.isHistorical
                                     ? "历史 · \(measured.formatted(.dateTime.month().day().hour().minute()))"
                                     : measured.formatted(.dateTime.hour().minute()))
                                    .font(.caption2.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(summary.badge.title)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.primary)
                            if let bpm = summary.pulseBPM {
                                Text("\(Int(bpm.rounded())) 次/分")
                                    .font(.subheadline.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(FGTheme.cardiacRose)
                            }
                            if let hrv = summary.hrvMS {
                                Text("HRV \(Int(hrv.rounded())) ms")
                                    .font(.caption.weight(.medium))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(latestAssessment == nil ? "趋势 ›" : "依据 ›")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FGTheme.brand)
                        }

                        Text(summary.badge.summary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)

                        if let note = summary.correctionText, !note.isEmpty {
                            Text("已补充情境：\(note)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(FGTheme.brand)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                Divider().opacity(0.45)

                // 底部动作条
                row {
                    stressActionChip(title: "1分钟呼吸", icon: "wind", emphasized: true) {
                        openRelaxation(.breathing)
                    }
                    stressActionChip(title: "主动测压", icon: "applewatch.radiowaves.left.and.right", emphasized: false) {
                        openMeasurement()
                    }
                    if let latestAssessment {
                        stressActionChip(title: "纠正情境", icon: "text.badge.plus", emphasized: false) {
                            openEvidence(latestAssessment)
                        }
                    }
                }
            }
        }
    }

    private func stressActionChip(title: String, icon: String, emphasized: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                Text(title)
                    .font(.caption.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .foregroundStyle(emphasized ? FGTheme.onBrand : Color.primary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(emphasized ? FGTheme.brand : FGTheme.surfaceSubtle)
            )
        }
        .buttonStyle(FGPressButtonStyle())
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
                            .foregroundStyle(.primary)
                        Text("提醒暂不可用，但不影响查看记录、快记与随时放松")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func checkNotificationPermission() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        notificationsDenied = settings.authorizationStatus == .denied
    }

    @ViewBuilder
    private var calibrationActiveBanner: some View {
        let cal = CalibrationPresentation.build(calibration: stressJournal.calibration, now: referenceNow, calendar: calendar)
        if case .active(let day, let total) = cal.phase {
            Button(action: openCalibration) {
                FGCard(padding: 14, cornerRadius: 20) {
                    HStack(spacing: 10) {
                        Image(systemName: "slider.horizontal.3")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(FGTheme.brand)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("习惯校准计划 · 第 \(day)/\(total) 天")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text("已作答 \(cal.answered) 次 · 有效配对 \(cal.paired) 次")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
            .buttonStyle(FGPressButtonStyle())
        }
    }

    private func todayTimelinePreview(_ sleep: SleepDay) -> some View {
        let events = TimelineEvent.buildDay(
            referenceNow,
            sleep: sleep,
            health: data.allHealth,
            entries: entries,
            calendar: calendar,
            dayIndex: data.dayIndex,
            stressAssessments: stressJournal.history,
            stressCorrections: stressJournal.corrections,
            relaxations: Array(stressJournal.relaxations.values)
        )
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("今日时间线")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("情绪趋势") { openTrend(.mood) }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(FGTheme.brand)
                Button("全部记录 ›") { openDay(referenceNow) }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(FGTheme.brand)
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)

            if events.isEmpty {
                FGCard(padding: 18, cornerRadius: 22) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("今天还没有记录")
                                .font(.subheadline.weight(.semibold))
                            Text("写下第一条感受。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                }
            } else {
                Button { openDay(referenceNow) } label: {
                    FGCard(padding: 16, cornerRadius: 22) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(events.prefix(3).enumerated()), id: \.element.id) { idx, event in
                                HStack(alignment: .top, spacing: 11) {
                                    Text(event.occurredAt, format: .dateTime.hour().minute())
                                        .font(.caption.weight(.medium))
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                        .fixedSize()

                                    DualTrackNode(track: event.track, accent: accentColor(for: event))
                                        .padding(.top, 3)

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(previewTitle(for: event))
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(.primary)
                                        Text(previewSubtitle(for: event))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                }
                                if idx < min(events.count, 3) - 1 {
                                    Divider().opacity(0.45).padding(.leading, 56)
                                }
                            }
                        }
                    }
                }
                .buttonStyle(FGPressButtonStyle())
            }
        }
    }

    private func accentColor(for event: TimelineEvent) -> Color {
        switch event.payload {
        case .sleepSummary, .nap:
            return FGTheme.sleepCore
        case .feeling:
            return FGTheme.feelingCoral
        case .reading(let reading):
            return (reading.metric == .hrv || reading.metric == .restingHeartRate || reading.metric == .heartRate)
                ? FGTheme.cardiacRose : FGTheme.brand
        case .cardiacSummary:
            return FGTheme.cardiacRose
        case .workout:
            return FGTheme.feelingGreen
        case .stressAssessment(let row, _):
            if let tier = row.publishedTier { return FGTheme.color(for: tier) }
            return FGTheme.moodCalm
        case .relaxation:
            return FGTheme.brand
        }
    }

    private func previewTitle(for event: TimelineEvent) -> String {
        switch event.payload {
        case .sleepSummary(let duration, _):
            return "昨夜睡眠 · \(DurationFormat.text(duration))"
        case .nap(let nap):
            return "\(nap.status == .pending ? "待确认午睡" : "午睡") · \(DurationFormat.text(nap.end.timeIntervalSince(nap.start)))"
        case .feeling(let entry):
            return "\(entry.allDay == true ? "全天心情" : entry.feeling.descriptor.kind.title) · \(entry.feeling.descriptor.title)"
        case .reading(let reading):
            return "\(reading.metric.title) · \(reading.value.formatted(.number.precision(.fractionLength(0...2)))) \(reading.metric.unit)"
        case .cardiacSummary(let summary):
            let minText = Int(summary.minValue.rounded())
            let maxText = Int(summary.maxValue.rounded())
            return "\(summary.metric.title) · \(minText)–\(maxText) \(summary.metric.unit)"
        case .workout(let workout):
            return "\(workout.title) · \(DurationFormat.text(workout.duration))"
        case .stressAssessment(let row, _):
            let ev = StressEvidencePresentation.build(assessment: row, correction: nil, now: referenceNow, calendar: calendar)
            return "日间生理 · \(ev.badge.title)"
        case .relaxation(let item):
            return "\(item.kind.userTitle) · \(item.completed ? "已完成" : "中途退出")"
        }
    }

    private func previewSubtitle(for event: TimelineEvent) -> String {
        switch event.payload {
        case .sleepSummary(_, let summary):
            return summary.sourceLabel
        case .nap(let nap):
            return nap.source
        case .feeling(let entry):
            let note = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
            return note.isEmpty ? entry.source.title : "\(entry.source.title) · \(note)"
        case .reading(let reading):
            return reading.source
        case .cardiacSummary(let summary):
            return "均值 \(Int(summary.average.rounded())) \(summary.metric.unit) · \(summary.source)"
        case .workout(let workout):
            return workout.source
        case .stressAssessment(let row, let correction):
            let ev = StressEvidencePresentation.build(assessment: row, correction: correction, now: referenceNow, calendar: calendar)
            if let correction, !correction.isEmpty {
                return "\(ev.pulseValueText) · \(correction)"
            }
            return "心率 \(ev.pulseValueText) · HRV \(ev.hrvValueText)"
        case .relaxation(let item):
            return item.feedback.map { "主观反馈：\($0.userTitle)" } ?? "未填写主观反馈"
        }
    }
}

#endif
