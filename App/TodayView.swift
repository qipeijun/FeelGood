#if os(iOS)
import SwiftUI
import Charts
import UserNotifications
import FeelingJournal

/// 「今天」首页：零跳动快照秒开、编辑式氛围主角大卡（融合快记入口）、精简呼吸感 Bento 网格与今日时间线。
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
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var napConfirmTick = 0
    @State private var notificationsDenied = false

    private var referenceNow: Date {
        calendar.isDateInToday(today) ? Date() : today
    }

    private var snapshot: TodaySnapshot {
        TodaySnapshot.build(
            today: referenceNow,
            sleep: data.sleep(on: referenceNow, calendar: calendar),
            health: data.allHealth,
            entries: entries,
            calendar: calendar,
            dayIndex: data.dayIndex,
            sleepIndex: data.sleepIndex
        )
    }

    private var recentWeights: [HealthReading] {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: referenceNow)) ?? referenceNow
        guard let start = calendar.date(byAdding: .day, value: -14, to: end) else { return [] }
        return data.dayIndex.readings(for: .weight)
            .filter { $0.date >= start && $0.date < end }
            .sorted { $0.date < $1.date }
    }

    private var recentSteps: [(day: Date, steps: Double?)] {
        let dayStart = calendar.startOfDay(for: referenceNow)
        return (0..<7).reversed().compactMap { offset -> (Date, Double?)? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: dayStart) else { return nil }
            return (day, data.dayIndex.steps(on: day, calendar: calendar))
        }
    }

    private var hasAnyHealthSample: Bool {
        !data.allHealth.sleep.isEmpty || !data.allHealth.readings.isEmpty || !data.allHealth.workouts.isEmpty
    }

    /// 仅全新安装尚无本地快照且正在首次同步时，原位展示等高骨架屏（绝不在顶部插入推挤布局的 loading 条）。
    private var showInitialSkeleton: Bool {
        data.loading && !data.hasLocalSnapshot && !hasAnyHealthSample
    }

    var body: some View {
        let current = snapshot
        let atmosphereTint: Color = current.observation.tone == .feelingAlert ? FGTheme.feelingCoral : FGTheme.brand

        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(referenceNow, format: .dateTime.month().day().weekday(.wide))
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                errorAlerts
                heroObservationCard(current.observation)
                daytimeStressCard(current)
                if notificationsDenied {
                    notificationDeniedBanner
                }
                calibrationActiveBanner

                if data.canReadHealth && !hasAnyHealthSample && !data.loading && data.hasCompletedInitialLoad {
                    healthConnectBanner
                }

                if let nap = current.pendingNap {
                    pendingNapBanner(nap)
                }

                if showInitialSkeleton {
                    firstLaunchHealthSkeleton
                } else {
                    sleepHeroCard(current)
                    bentoWeightAndActivity(current)
                    bentoPressureAndMood(current)
                }

                todayTimelinePreview(current)
            }
            .padding(.horizontal, 16)
            .padding(.top, 2)
            .padding(.bottom, 36)
        }
        .background(FGAtmosphereBackdrop(tint: atmosphereTint))
        .navigationTitle("今天")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button(action: openStressSettings) {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "gearshape")
                            .font(.system(size: 16, weight: .medium))
                        if notificationsDenied {
                            Circle()
                                .fill(FGTheme.feelingAmber)
                                .frame(width: 7, height: 7)
                                .offset(x: 2, y: -1)
                        }
                    }
                }
                .accessibilityLabel(notificationsDenied ? "压力与提醒设置，系统通知未开启" : "压力与提醒设置")

                Button {
                    openQuickLog(.pressure)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                }
                .accessibilityLabel("记录此刻感受")
            }
        }
        .task { await checkNotificationPermission() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await checkNotificationPermission() }
            }
        }
        .modifier(UpdateToolbar())
        .sensoryFeedback(.success, trigger: napConfirmTick)
        .refreshable { await reloadHealth() }
    }

    @ViewBuilder
    private var errorAlerts: some View {
        if data.healthFailed {
            alertActionBanner(title: "健康数据暂时无法读取", actionTitle: "重试") {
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

    /// 顶部编辑式氛围主角卡：上半部点击进入当日时间线，底部内嵌同级兄弟「此刻状态」轻快记入口（无嵌套按钮冲突）。
    private func heroObservationCard(_ observation: TodayObservation) -> some View {
        let tint: Color = observation.tone == .feelingAlert ? FGTheme.feelingCoral : FGTheme.brand

        return VStack(alignment: .leading, spacing: 14) {
            Button {
                if observation.tone == .empty {
                    openQuickLog(.pressure)
                } else {
                    openDay(referenceNow)
                }
            } label: {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        HStack(spacing: 6) {
                            Circle()
                                .fill(tint)
                                .frame(width: 6, height: 6)
                            Text("今日观察")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tint)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(tint.opacity(0.11)))

                        Spacer()

                        Text(observation.tone == .empty ? "开始记录 ›" : "当日时间线 ›")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    }

                    Text(observation.headline)
                        .font(.system(size: 21, weight: .semibold))
                        .tracking(-0.3)
                        .foregroundStyle(.primary)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(2)

                    Text(observation.subtitle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.leading)
                        .lineSpacing(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Divider().opacity(0.45)

            HStack(spacing: 8) {
                Text("记下此刻")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer(minLength: 4)
                quickCheckInPill(title: "心情", icon: "face.smiling", tint: FGTheme.feelingGreen, kind: .mood)
                quickCheckInPill(title: "压力", icon: "waveform.path.ecg", tint: FGTheme.feelingCoral, kind: .pressure)
                quickCheckInPill(title: "精力", icon: "bolt.fill", tint: FGTheme.brand, kind: .energy)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            FGTheme.surface,
                            FGTheme.surface,
                            tint.opacity(colorScheme == .dark ? 0.14 : 0.065)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .shadow(
                    color: colorScheme == .dark ? .clear : Color.black.opacity(0.04),
                    radius: 14, x: 0, y: 6
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 26, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [FGTheme.cardTopHighlight, FGTheme.cardStroke],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: 0.75
                )
        )
    }

    private func quickCheckInPill(title: String, icon: String, tint: Color, kind: FeelingKind) -> some View {
        Button {
            openQuickLog(kind)
        } label: {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6.5)
            .background(Capsule().fill(tint.opacity(colorScheme == .dark ? 0.18 : 0.10)))
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private var firstLaunchHealthSkeleton: some View {
        VStack(spacing: 14) {
            FGCard(padding: 18, cornerRadius: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    FGSkeletonBlock(cornerRadius: 6).frame(width: 72, height: 14)
                    FGSkeletonBlock(cornerRadius: 8).frame(width: 156, height: 32)
                    FGSkeletonBlock(cornerRadius: 5).frame(height: 10)
                }
            }
            HStack(spacing: 12) {
                skeletonBentoTile
                skeletonBentoTile
            }
            HStack(spacing: 12) {
                skeletonBentoTile
                skeletonBentoTile
            }
        }
    }

    private var skeletonBentoTile: some View {
        FGCard(padding: 16, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 10) {
                FGSkeletonBlock(cornerRadius: 5).frame(width: 56, height: 12)
                FGSkeletonBlock(cornerRadius: 7).frame(width: 84, height: 28)
                FGSkeletonBlock(cornerRadius: 5).frame(width: 96, height: 11)
                Spacer(minLength: 4)
                FGSkeletonBlock(cornerRadius: 6).frame(height: 28)
            }
            .frame(minHeight: 124, alignment: .topLeading)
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
                .foregroundStyle(.white)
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
            .foregroundStyle(.white)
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

    /// 日间压力主卡：上半区客观生理状态（可查判断依据），下半区独立本人自觉压力（互不覆盖），底部提供放松、主动测压与纠正情境。
    private func daytimeStressCard(_ current: TodaySnapshot) -> some View {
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

                // 下半区：独立本人自觉压力（绝不与生理估算混算或互相覆盖）
                Button {
                    openQuickLog(.pressure)
                } label: {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(current.latestPressure.map { FGTheme.color(for: $0.feeling) } ?? Color.secondary.opacity(0.35))
                            .frame(width: 8, height: 8)
                        Text("本人自觉压力")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        if let entry = current.latestPressure {
                            Text(entry.feeling.descriptor.title)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                            Text(entry.occurredAt, format: .dateTime.hour().minute())
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        } else {
                            Text("未记录 · 轻点记下")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("独立记录")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .buttonStyle(.plain)

                // 底部动作条
                HStack(spacing: 8) {
                    stressActionChip(title: "放松一下", icon: "wind", emphasized: true) {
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
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .foregroundStyle(emphasized ? Color.white : Color.primary)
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
                            Text("两周校准进行中 · 第 \(day)/\(total) 天")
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

    private func sleepHeroCard(_ current: TodaySnapshot) -> some View {
        Button { openTrend(.sleep) } label: {
            if current.sleep.totalDuration == nil {
                // 上班才戴表、无昨夜睡眠时自动收紧为单行轻卡片，不阻断日间使用。
                FGCard(padding: 15, cornerRadius: 20) {
                    HStack(spacing: 10) {
                        Image(systemName: "moon.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FGTheme.sleepCore)
                        Text("暂无昨夜睡眠")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text("· 不影响日间压力与放松")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Spacer()
                        Image(systemName: "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            } else {
                FGCard(padding: 18, cornerRadius: 24) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("睡眠", systemImage: "moon.fill")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(FGTheme.sleepCore)
                            Spacer()
                            if let summary = current.sleepSummary {
                                Text("\(summary.start.formatted(.dateTime.hour().minute())) – \(summary.end.formatted(.dateTime.hour().minute()))")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }

                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            durationHeroText(current.sleep.totalDuration)
                            if let delta = current.sleepDeltaFromSevenDayMean {
                                let isPositive = delta >= 0
                                SemanticBadge(
                                    text: "较7日 \(DurationFormat.signedMinutesDelta(delta))",
                                    tint: isPositive ? FGTheme.feelingGreen : FGTheme.feelingAmber,
                                    isEmphasized: true
                                )
                            }
                            Spacer()
                            if let nap = current.sleep.observedNapDuration {
                                Text("含午睡 \(DurationFormat.text(nap))")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(FGTheme.brand)
                            } else if current.sleep.mainDuration != nil {
                                Text("夜间主睡眠")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if let summary = current.sleepSummary {
                            SleepStageStripBar(summary: summary)
                        }
                    }
                }
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func bentoWeightAndActivity(_ current: TodaySnapshot) -> some View {
        HStack(spacing: 12) {
            Button { openTrend(.weight) } label: {
                FGCard(padding: 16, cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack {
                            Label("体重", systemImage: "scalemass.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FGTheme.brand)
                            Spacer()
                            if let delta = current.weightDeltaFromAverage {
                                let sign = delta > 0.05 ? "+" : (delta < -0.05 ? "-" : "")
                                let label = abs(delta) < 0.05 ? "持平" : "\(sign)\(abs(delta).formatted(.number.precision(.fractionLength(1))))"
                                Text(label)
                                    .font(.caption2.weight(.semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(abs(delta) < 0.05 ? Color.secondary : FGTheme.brand)
                            }
                        }

                        if let reading = current.latestWeight {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(reading.value.formatted(.number.precision(.fractionLength(1))))
                                    .font(.system(size: 27, weight: .semibold))
                                    .tracking(-0.6)
                                    .monospacedDigit()
                                    .contentTransition(.numericText())
                                Text("kg")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            if let avg = current.latestWeightAverage {
                                Text("7日均 \(avg.formatted(.number.precision(.fractionLength(1)))) · \(reading.source)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            } else {
                                Text(reading.source)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        } else {
                            Text("暂无")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.tertiary)
                            Text("支持体脂秤与补记")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 6)

                        if recentWeights.count >= 2 {
                            let values = recentWeights.map(\.value)
                            let rawMin = values.min() ?? 0
                            let rawMax = values.max() ?? 1
                            let pad = max(0.3, (rawMax - rawMin) * 0.25)
                            let yMin = rawMin - pad
                            let yMax = rawMax + pad

                            Chart(recentWeights) { item in
                                AreaMark(
                                    x: .value("日期", item.date),
                                    yStart: .value("底", yMin),
                                    yEnd: .value("体重", item.value)
                                )
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [FGTheme.brand.opacity(0.20), .clear],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .interpolationMethod(.monotone)

                                LineMark(
                                    x: .value("日期", item.date),
                                    y: .value("体重", item.value)
                                )
                                .foregroundStyle(FGTheme.brand)
                                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                                .interpolationMethod(.monotone)
                            }
                            .chartXAxis(.hidden)
                            .chartYAxis(.hidden)
                            .chartYScale(domain: yMin...yMax)
                            .chartPlotStyle { $0.clipped() }
                            .frame(height: 32)
                            .clipped()
                            .accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: 126, alignment: .topLeading)
                }
            }
            .buttonStyle(FGPressButtonStyle())

            Button { openTrend(.activity) } label: {
                FGCard(padding: 16, cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 7) {
                        Label("活动", systemImage: "figure.walk")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FGTheme.feelingGreen)

                        if let steps = current.todaySteps {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(Int(steps).formatted())
                                    .font(.system(size: 27, weight: .semibold))
                                    .tracking(-0.6)
                                    .monospacedDigit()
                                    .minimumScaleFactor(0.75)
                                    .lineLimit(1)
                                    .contentTransition(.numericText())
                                Text("步")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                            }
                            if current.todayWorkoutMinutes > 0 {
                                Text("训练 \(current.todayWorkoutMinutes) 分钟")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            } else if let avgSteps = current.sevenDayStepAverage {
                                Text("7日均 \(Int(avgSteps.rounded()).formatted()) 步")
                                    .font(.caption2)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            } else {
                                Text("今日累计")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        } else {
                            Text("暂无")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.tertiary)
                            Text("未佩戴留空不归零")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 6)

                        let maxSteps = max(1000, recentSteps.compactMap(\.steps).max() ?? 1000)
                        HStack(alignment: .bottom, spacing: 5) {
                            ForEach(Array(recentSteps.enumerated()), id: \.offset) { index, item in
                                if let value = item.steps {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(FGTheme.feelingGreen.opacity(index == recentSteps.count - 1 ? 0.95 : 0.36))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: max(5, CGFloat(value / maxSteps) * 28))
                                } else {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(FGTheme.surfaceSubtle)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 4)
                                }
                            }
                        }
                        .frame(height: 32, alignment: .bottom)
                        .accessibilityHidden(true)
                    }
                    .frame(minHeight: 126, alignment: .topLeading)
                }
            }
            .buttonStyle(FGPressButtonStyle())
        }
    }

    private func bentoPressureAndMood(_ current: TodaySnapshot) -> some View {
        HStack(spacing: 12) {
            Button {
                if current.latestPressure == nil {
                    openQuickLog(.pressure)
                } else {
                    openTrend(.pressure)
                }
            } label: {
                FGCard(padding: 16, cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(FGTheme.feelingCoral)
                                .frame(width: 6.5, height: 6.5)
                            Text("自觉压力")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FGTheme.feelingCoral)
                        }

                        if let entry = current.latestPressure {
                            Text(entry.feeling.descriptor.title)
                                .font(.system(size: 25, weight: .semibold))
                                .tracking(-0.4)
                            Text(entry.occurredAt, format: .dateTime.hour().minute())
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        } else {
                            Text("未记录")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.tertiary)
                            Text("轻点记下感受")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 6)

                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text("HRV")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if let hrv = current.latestHRV {
                                    Text("\(Int(hrv.value.rounded())) ms")
                                        .font(.caption.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(FGTheme.cardiacRose)
                                } else {
                                    Text("—")
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            if let gauge = current.hrvBaselineGauge {
                                BaselineGaugeBar(gauge: gauge, tint: FGTheme.cardiacRose)
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(FGTheme.surfaceSubtle))
                    }
                    .frame(minHeight: 126, alignment: .topLeading)
                }
            }
            .buttonStyle(FGPressButtonStyle())

            Button {
                if current.latestMood == nil {
                    openQuickLog(.mood)
                } else {
                    openTrend(.mood)
                }
            } label: {
                FGCard(padding: 16, cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 7) {
                        HStack(spacing: 5) {
                            Circle()
                                .fill(FGTheme.feelingGreen)
                                .frame(width: 6.5, height: 6.5)
                            Text("心情")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FGTheme.feelingGreen)
                        }

                        if let entry = current.latestMood {
                            Text(entry.feeling.descriptor.title)
                                .font(.system(size: 25, weight: .semibold))
                                .tracking(-0.4)
                            Text("\(entry.occurredAt.formatted(.dateTime.hour().minute())) · \(entry.allDay == true ? "全天" : "即时")")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text("未记录")
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.tertiary)
                            Text("轻点记下心情")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 6)

                        HStack(spacing: 7) {
                            ForEach(Array(current.recentMoodStrip.enumerated()), id: \.offset) { idx, feeling in
                                if let feeling {
                                    Circle()
                                        .fill(FGTheme.color(for: feeling))
                                        .frame(width: 11, height: 11)
                                        .overlay {
                                            if idx == current.recentMoodStrip.count - 1 {
                                                Circle()
                                                    .strokeBorder(FGTheme.surface, lineWidth: 1.5)
                                            }
                                        }
                                } else {
                                    Circle()
                                        .strokeBorder(Color.secondary.opacity(0.32), style: StrokeStyle(lineWidth: 1.1, dash: [2, 2]))
                                        .frame(width: 11, height: 11)
                                }
                            }
                        }
                        .frame(height: 26, alignment: .leading)
                        .accessibilityLabel("近六日心情记录序列")
                    }
                    .frame(minHeight: 126, alignment: .topLeading)
                }
            }
            .buttonStyle(FGPressButtonStyle())
        }
    }

    @ViewBuilder
    private func todayTimelinePreview(_ current: TodaySnapshot) -> some View {
        let events = TimelineEvent.buildDay(
            referenceNow,
            sleep: current.sleep,
            health: data.allHealth,
            entries: entries,
            calendar: calendar,
            dayIndex: data.dayIndex,
            stressAssessments: stressJournal.history,
            stressCorrections: stressJournal.corrections,
            relaxations: Array(stressJournal.relaxations.values)
        )
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("今日时间线")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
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
                            Text("随时点上方状态胶囊或右上角 + 写下此刻感受。")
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
                                        .frame(width: 40, alignment: .trailing)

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

    @ViewBuilder
    private func durationHeroText(_ duration: TimeInterval?) -> some View {
        if let parts = DurationFormat.components(duration) {
            HStack(alignment: .firstTextBaseline, spacing: 2) {
                if parts.hours > 0 {
                    Text("\(parts.hours)")
                        .font(.system(size: 32, weight: .semibold))
                        .tracking(-0.8)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("小时")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                }
                Text("\(parts.minutes)")
                    .font(.system(size: 32, weight: .semibold))
                    .tracking(-0.8)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("分")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
            }
        } else {
            Text("暂无记录")
                .font(.title3.weight(.semibold))
                .foregroundStyle(.tertiary)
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

/// 首页睡眠卡片内的紧凑水平分期色带（严格 Capsule 裁切，绝不溢出底槽）。
private struct SleepStageStripBar: View {
    let summary: SleepStageSummary

    var body: some View {
        let total = max(1, summary.end.timeIntervalSince(summary.start))
        VStack(spacing: 6) {
            GeometryReader { proxy in
                let width = max(1, proxy.size.width)
                ZStack(alignment: .leading) {
                    Capsule().fill(FGTheme.surfaceSubtle)
                    ForEach(summary.samples) { sample in
                        let startFrac = min(1, max(0, sample.start.timeIntervalSince(summary.start) / total))
                        let spanFrac = min(1 - startFrac, max(0.012, sample.end.timeIntervalSince(sample.start) / total))
                        let segWidth = max(2.5, width * spanFrac)
                        let clampedOffset = min(max(0, width * startFrac), max(0, width - segWidth))
                        RoundedRectangle(cornerRadius: 3, style: .continuous)
                            .fill(FGTheme.color(for: sample.phase))
                            .frame(width: segWidth, height: 9)
                            .offset(x: clampedOffset)
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 9)

            HStack {
                Text(summary.start, format: .dateTime.hour().minute())
                Spacer()
                Text(summary.sourceLabel)
                Spacer()
                Text(summary.end, format: .dateTime.hour().minute())
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
    }
}
#endif
