#if os(iOS)
import SwiftUI
import FeelingJournal

#if compiler(>=6.2)
/// 滚动方向变化只更新底栏修饰符，不让三个根页面依赖逐帧偏移。
@available(iOS 26, *)
private struct TabBarBehavior: ViewModifier {
    @Binding var policy: TabBarScrollPolicy

    func body(content: Content) -> some View {
        content.tabBarMinimizeBehavior(policy.keepExpanded ? .never : .onScrollDown)
    }
}
#endif

private extension View {
    /// 只跟踪当前根页的纵向滚动。裁掉两端回弹，避免底部回弹被当成主动回看。
    @ViewBuilder func trackTabScroll(active: Bool, policy: Binding<TabBarScrollPolicy>) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            self.onScrollGeometryChange(for: CGFloat.self) { geometry in
                let y = geometry.contentOffset.y + geometry.contentInsets.top
                let limit = geometry.contentSize.height + geometry.contentInsets.top
                    + geometry.contentInsets.bottom - geometry.containerSize.height
                return min(max(0, y), max(0, limit))
            } action: { previous, current in
                guard active else { return }
                let next = policy.wrappedValue.scrolled(from: previous, to: current)
                if next != policy.wrappedValue { policy.wrappedValue = next }
            }
            .onScrollPhaseChange { _, phase in
                // 新手势不继承上次未达阈值的位移，单纯触摸不改变底栏状态。
                guard active, phase == .tracking else { return }
                let reset = TabBarScrollPolicy(keepExpanded: policy.wrappedValue.keepExpanded)
                if reset != policy.wrappedValue { policy.wrappedValue = reset }
            }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

/// 三个独立导航栈共用原生底栏。
struct JournalView: View {
    let journal: FeelingJournal
    let data: ReviewData
    let watch: WatchLink
    let history: ReportHistory

    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @Environment(PhoneSetupService.self) private var phone
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var tab: Tab = .today
    @State private var tabScroll = TabBarScrollPolicy()
    @State private var todayPath = NavigationPath()
    @State private var trendsPath = NavigationPath()
    @State private var insightsPath = NavigationPath()

    @State private var trendAxis: TrendAxis = .weight
    @State private var trendWindow: TrendWindow = .month
    @State private var trendAnchorDate = Date()

    @State private var reportDate = Date()
    @State private var reportPeriod: InsightPeriod = .week
    @State private var dayDates: [Tab: Date] = [:]
    @State private var currentDayAnchor = Calendar.current.startOfDay(for: Date())

    private var activeDayDate: Date { dayDates[tab] ?? currentDayAnchor }

    private struct AnalysisInput: Equatable {
        let entries: [FeelingEntry]
        let assessments: [StressAssessment]
        let calendar: Calendar
        let today: Date
        let revision: Int
        let trendDate: Date
        let reportDate: Date
    }

    @State private var sheet: Editor?
    @State private var introducing = false
    @State private var openedInvitation = false
    @AppStorage(PhoneCalibrationNotifications.noticeKey) private var calibrationNotice = ""
    @State private var deletion: Deletion?
    @State private var entries: [FeelingEntry] = []
    @State private var journalFailed = false
    @State private var stressRefreshFailed = false
    @State private var stressRefreshID: UUID?
    @State private var saveFailed = false
    @State private var reportRevision: ReportRevision?
    @State private var toast: ToastNotice?

    private struct ToastNotice: Equatable {
        let id = UUID()
        let message: String
        let icon: String
    }

    private enum Tab: Hashable {
        case today    // 今天的焦点观察与五维摘要
        case trends   // 五维趋势图表与情绪月历
        case insights // 日报、周报、月报与年度总结
    }

    private enum InsightTopic: Hashable {
        case stressReport // 独立压力报告专题页
        case calibration  // 独立习惯校准计划专题页
    }

    private enum Editor: Identifiable {
        case feeling(Date, FeelingKind, FeelingEntry?) // 新记或更正感受
        case nap(Date)                                 // 手工补记午睡
        case measurement(Date)                         // 手工补记体重或体脂
        case evidence(StressAssessment)                // 生理判断依据与情境补充
        case relaxation(Relaxation.Kind)               // 专业呼吸与趣味放松
        case stressMeasurement                         // 主动测压
        case stressSettings                            // 设置、健康授权与版本更新

        var id: String {
            switch self {
            case .feeling(_, _, let entry): entry?.id.uuidString ?? "feeling"
            case .nap: "nap"
            case .measurement: "measurement"
            case .evidence(let row): "evidence-\(row.id.timeIntervalSinceReferenceDate)"
            case .relaxation(let kind): "relaxation-\(kind.rawValue)"
            case .stressMeasurement: "stress-measurement"
            case .stressSettings: "stress-settings"
            }
        }
    }

    private enum Deletion: Identifiable {
        case feeling(FeelingEntry)       // 本人填写的感受
        case measurement(HealthReading)  // 在好状态填写的测量
        case nap(Nap)                    // 本人补记或确认过的午睡

        var id: String {
            switch self {
            case .feeling(let entry): entry.id.uuidString
            case .measurement(let entry): entry.id
            case .nap(let entry): entry.id.uuidString
            }
        }
    }

    var body: some View {
        nativeTabView
            .tint(FGTheme.brand)
            .overlay(alignment: .top) {
                if let toast {
                    FGToastBanner(message: toast.message, icon: toast.icon)
                        .padding(.top, 8)
                        .padding(.horizontal, 20)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                }
            }
            .task(id: toast?.id) {
                guard toast != nil else { return }
                try? await Task.sleep(for: .seconds(2.2))
                if !Task.isCancelled {
                    withAnimation(reduceMotion ? nil : FGMotion.standard) {
                        toast = nil
                    }
                }
            }
            .sheet(item: $sheet, onDismiss: openPendingCalibration, content: editor)
            .alert("删除这条记录？", isPresented: Binding(
                get: { deletion != nil },
                set: { if !$0 { deletion = nil } }
            ), presenting: deletion) { item in
                Button("删除", role: .destructive) { delete(item) }
                Button("取消", role: .cancel) {}
            } message: { _ in
                Text("删除会同时更新单日回顾与周期报告。")
            }
            .alert("未能保存更改", isPresented: $saveFailed) {
                Button("好", role: .cancel) {}
            }
            .alert("习惯校准计划", isPresented: Binding(
                get: { scenePhase == .active && sheet == nil && !calibrationNotice.isEmpty },
                set: { if !$0 { calibrationNotice = "" } }
            )) {
                Button("知道了", role: .cancel) {}
            } message: {
                Text(calibrationNotice)
            }
            .task {
                await handleLaunchTask()
            }
            .onChange(of: phone.pendingCalibration, initial: true) { _, _ in openPendingCalibration() }
            .task(id: AnalysisInput(entries: entries, assessments: watch.stress.journal.history,
                                    calendar: calendar, today: currentDayAnchor,
                                    revision: data.revision, trendDate: trendAnchorDate, reportDate: reportDate)) {
                await data.analyze(entries: entries, assessments: watch.stress.journal.history,
                                   calendar: calendar, trendDate: trendAnchorDate, reportDate: reportDate)
            }
            .task(id: trendAnchorDate) { await data.refresh(around: trendAnchorDate, calendar: calendar, force: false) }
            .task(id: reportDate) { await data.refresh(around: reportDate, calendar: calendar, force: false) }
            .task(id: activeDayDate) { await data.refresh(around: activeDayDate, calendar: calendar, force: false) }
            .task(id: revisionInput) {
                reportRevision = nil
                guard let input = revisionInput else { return }
                await updateRevision(input)
            }
            .onChange(of: watch.revision) { _, _ in reloadJournal() }
            .onChange(of: watchTotal) { _, _ in publishSleep() }
            .onChange(of: scenePhase) { _, phase in
                handleScenePhaseChange(phase)
            }
            .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged)) { _ in
                handleCalendarDayChanged()
            }
    }

    private func handleLaunchTask() async {
        reloadJournal()
        watch.activate()
        await phone.refresh()
        await data.checkAuthorizationStatus()
        if let setup = phone.setup, !journalFailed, !data.storageFailed, sheet == nil,
           !openedInvitation, phone.pendingCalibration == nil,
           setup.showIntroduction(existingRecords: !entries.isEmpty || !data.naps.isEmpty ||
                !data.manual.isEmpty || data.hasLocalSnapshot || watch.stress.journal.calibration != nil) {
            introducing = true
            sheet = .stressSettings
        }
        await reloadHealth(force: false)
    }

    private func handleScenePhaseChange(_ phase: ScenePhase) {
        guard phase == .active else { return }
        let nowDay = calendar.startOfDay(for: Date())
        if nowDay != currentDayAnchor {
            currentDayAnchor = nowDay
            trendAnchorDate = Date()
            reportDate = Date()
        }
        watch.retry()
        reloadJournal()
        Task {
            await phone.refresh()
            await data.checkAuthorizationStatus()
            await reloadHealth(force: true)
        }
    }

    private func handleCalendarDayChanged() {
        currentDayAnchor = calendar.startOfDay(for: Date())
        trendAnchorDate = Date()
        reportDate = Date()
        Task { await reloadHealth(force: true) }
    }

    @ViewBuilder
    private var nativeTabView: some View {
        let base = TabView(selection: $tab) {
            NavigationStack(path: $todayPath) {
                TodayView(
                    today: currentDayAnchor,
                    data: data,
                    entries: entries,
                    stressJournal: watch.stress.journal,
                    stressRefreshFailed: stressRefreshFailed,
                    journalFailed: journalFailed,
                    reloadJournal: reloadJournal,
                    reloadHealth: { await reloadHealth(force: true) },
                    authorizeHealth: { await data.authorize(calendar: calendar); await refreshStressOnly(); publishSleep() },
                    confirmNap: confirmNap,
                    openDay: { pushDay($0, on: .today) },
                    openTrend: { axis in
                        trendAxis = axis
                        tab = .trends
                    },
                    openQuickLog: { kind in sheet = .feeling(Date(), kind, nil) },
                    openStressSettings: { introducing = false; sheet = .stressSettings },
                    openEvidence: { sheet = .evidence($0) },
                    openRelaxation: { sheet = .relaxation($0) },
                    openMeasurement: { sheet = .stressMeasurement },
                    openCalibration: { openInsightTopic(.calibration) },
                    openWeeklyInsights: {
                        reportPeriod = .week
                        reportDate = Date()
                        tab = .insights
                    }
                )
                .trackTabScroll(active: tab == .today && todayPath.isEmpty, policy: $tabScroll)
                .navigationDestination(for: Date.self) { target in
                    dayTimelineDestination(initial: target, on: .today)
                }
            }
            .tabItem { Label("今天", systemImage: "sun.max") }
            .tag(Tab.today)

            NavigationStack(path: $trendsPath) {
                TrendsView(
                    axis: $trendAxis,
                    window: $trendWindow,
                    anchorDate: $trendAnchorDate,
                    data: data,
                    entries: entries,
                    stressJournal: watch.stress.journal,
                    reloadHealth: { await reloadHealth(force: true) },
                    openDay: { pushDay($0, on: .trends) },
                    openEvidence: { sheet = .evidence($0) },
                    addMeasurement: { sheet = .measurement($0) },
                    openQuickLog: { sheet = .feeling(Date(), .mood, nil) }
                )
                .trackTabScroll(active: tab == .trends && trendsPath.isEmpty, policy: $tabScroll)
                .navigationDestination(for: Date.self) { target in
                    dayTimelineDestination(initial: target, on: .trends)
                }
            }
            .tabItem { Label("趋势", systemImage: "chart.line.uptrend.xyaxis") }
            .tag(Tab.trends)

            NavigationStack(path: $insightsPath) {
                InsightsView(
                    period: $reportPeriod,
                    reportDate: $reportDate,
                    data: data,
                    entries: entries,
                    stressJournal: watch.stress.journal,
                    revision: reportRevision,
                    reloadHealth: { await reloadHealth(force: true) },
                    openDay: { pushDay($0, on: .insights) },
                    openStressReport: { insightsPath.append(InsightTopic.stressReport) },
                    openCalibration: { insightsPath.append(InsightTopic.calibration) },
                    openEvidence: { sheet = .evidence($0) },
                    confirmNap: confirmNap,
                    addFeeling: { sheet = .feeling($0, .pressure, nil) },
                    editFeeling: { sheet = .feeling($0.occurredAt, $0.feeling.descriptor.kind, $0) },
                    deleteFeeling: { deletion = .feeling($0) },
                    addNap: { sheet = .nap($0) },
                    deleteNap: { deletion = .nap($0) },
                    addMeasurement: { sheet = .measurement($0) },
                    deleteMeasurement: { deletion = .measurement($0) },
                    openQuickLog: { sheet = .feeling(Date(), .mood, nil) }
                )
                .trackTabScroll(active: tab == .insights && insightsPath.isEmpty, policy: $tabScroll)
                .navigationDestination(for: Date.self) { target in
                    dayTimelineDestination(initial: target, on: .insights)
                }
                .navigationDestination(for: InsightTopic.self) { topic in
                    insightTopicDestination(topic)
                }
            }
            .tabItem { Label("洞察", systemImage: "lightbulb") }
            .tag(Tab.insights)
        }

        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            base.modifier(TabBarBehavior(policy: $tabScroll))
                .onChange(of: tab) { _, _ in tabScroll = TabBarScrollPolicy(keepExpanded: true) }
        } else {
            base
        }
        #else
        base
        #endif
    }

    private func pushDay(_ date: Date, on targetTab: Tab) {
        let clamped = min(date, Date())
        dayDates[targetTab] = clamped
        switch targetTab {
        case .today: todayPath.append(clamped)
        case .trends: trendsPath.append(clamped)
        case .insights: insightsPath.append(clamped)
        }
    }

    private func openPendingCalibration() {
        guard phone.pendingCalibration != nil, sheet == nil else { return }
        openedInvitation = true
        phone.pendingCalibration = nil
        openInsightTopic(.calibration)
    }

    private func openInsightTopic(_ topic: InsightTopic) {
        tab = .insights
        insightsPath = NavigationPath()
        insightsPath.append(topic)
    }

    @ViewBuilder
    private func insightTopicDestination(_ topic: InsightTopic) -> some View {
        switch topic {
        case .stressReport:
            StressReportView(
                journal: watch.stress.journal,
                data: data,
                entries: entries,
                openDay: { pushDay($0, on: .insights) }
            )
            .toolbar(.hidden, for: .tabBar)
        case .calibration:
            StressCalibrationView(calibration: watch.stress.journal.calibration)
                .toolbar(.hidden, for: .tabBar)
        }
    }

    private func dayTimelineDestination(initial: Date, on targetTab: Tab) -> some View {
        DayTimelineView(
            selectedDate: Binding(
                get: { dayDates[targetTab] ?? initial },
                set: { dayDates[targetTab] = $0 }
            ),
            data: data,
            entries: entries,
            originDate: initial,
            stressJournal: watch.stress.journal,
            openEvidence: { sheet = .evidence($0) },
            confirmNap: confirmNap,
            addFeeling: { sheet = .feeling($0, .pressure, nil) },
            editFeeling: { sheet = .feeling($0.occurredAt, $0.feeling.descriptor.kind, $0) },
            deleteFeeling: { deletion = .feeling($0) },
            addNap: { sheet = .nap($0) },
            deleteNap: { deletion = .nap($0) },
            addMeasurement: { sheet = .measurement($0) },
            deleteMeasurement: { deletion = .measurement($0) }
        )
        .toolbar(.hidden, for: .tabBar)
    }

    @ViewBuilder
    private func editor(_ item: Editor) -> some View {
        switch item {
        case .feeling(let date, let kind, let original):
            FeelingEditor(
                initialDate: date,
                isBackdated: !calendar.isDateInToday(date),
                initialKind: kind,
                original: original
            ) { entry in
                if original == nil { try journal.save(entry) } else { try journal.correct(entry) }
                reloadJournal()
                sheet = nil
                presentToast(
                    original == nil
                        ? "已保存\(entry.feeling.descriptor.kind.title) · \(entry.feeling.descriptor.title)"
                        : "已更正记录并同步报告"
                )
            }
        case .nap(let date):
            NapEditor(date: date) { start, end in
                try data.saveNap(Nap(start: start, end: end, source: "本人补记", status: .confirmed))
                publishSleep()
                presentToast("已在本机补记午睡", icon: "moon.zzz.fill")
            }
        case .measurement(let date):
            MeasurementEditor(date: calendar.isDateInToday(date) ? Date() : date) { reading in
                try data.saveReading(reading)
                presentToast("已保存\(reading.metric.title)记录")
            }
        case .evidence(let assessment):
            StressEvidenceSheet(
                assessment: assessment,
                initialCorrection: watch.stress.journal.corrections[assessment.id],
                onSaveCorrection: { id, context in
                    try watch.updateStress { $0.correct(id, context: context) }
                    presentToast(context == nil ? "已撤销情境补充" : "已保存情境补充")
                },
                onMeasureNow: {
                    switchSheet(to: .stressMeasurement)
                },
                onQuickLogPressure: {
                    switchSheet(to: .feeling(Date(), .pressure, nil))
                }
            )
        case .relaxation(let kind):
            StressRelaxationSheet(initialKind: kind, onSave: { relaxation in
                try watch.updateStress { $0.record(relaxation) }
            }, onRemeasure: {
                switchSheet(to: .stressMeasurement)
            })
        case .stressMeasurement:
            StressMeasurementSheet(
                sourceLabel: watch.stress.journal.history.last.map { formatStressSourceName($0.source) } ?? "Apple Watch",
                supported: false
            ) {
                switchSheet(to: .relaxation(.breathing))
            }
        case .stressSettings:
            StressSettingsSheet(data: data, introducing: introducing,
                                journal: watch.stress.journal,
                                authorize: { await data.authorize(calendar: calendar); await refreshStressOnly(); publishSleep() },
                                refresh: { await reloadHealth(force: true) }) {
                openInsightTopic(.calibration)
            }
        }
    }

    private func reloadJournal() {
        do {
            entries = try journal.allEntries()
            journalFailed = false
        } catch {
            entries = []
            journalFailed = true
            Diagnostics.failure("感受读取失败", batch: UUID(), error: error)
        }
    }

    private func reloadHealth(force: Bool = false, cooldownSeconds: TimeInterval = 300) async {
        let earliest = min(trendAnchorDate, min(reportDate, activeDayDate))
        await data.refresh(around: earliest, calendar: calendar, force: force, cooldownSeconds: cooldownSeconds)
        await refreshStressOnly()
        publishSleep()
    }

    private func refreshStressOnly() async {
        guard data.canReadHealth else { return }
        let id = UUID()
        stressRefreshID = id
        do {
            try await watch.refreshStress(calendar: calendar, recovery: StressUIConfig.provisionalRecovery)
            guard stressRefreshID == id, !Task.isCancelled else { return }
            stressRefreshFailed = false
        } catch {
            if stressRefreshID == id, !Task.isCancelled {
                Diagnostics.failure("压力数据读取失败", batch: id, error: error)
                stressRefreshFailed = true
            }
        }
    }

    private var watchTotal: TimeInterval? {
        data.sleep(on: Date(), calendar: calendar).totalDuration
    }

    private func publishSleep() {
        guard !data.loading, !data.healthFailed else { return }
        watch.publishSleep(WatchSleepSummary(day: calendar.startOfDay(for: Date()), sentAt: Date(), total: watchTotal))
    }

    private func confirmNap(_ candidate: Nap) {
        var nap = candidate
        nap.status = .confirmed
        do {
            try data.saveNap(nap)
            publishSleep()
            let totalText = DurationFormat.text(data.sleep(on: Date(), calendar: calendar).totalDuration)
            presentToast("午睡已确认 · 全天 \(totalText)", icon: "moon.zzz.fill")
        } catch {
            saveFailed = true
        }
    }

    private func delete(_ item: Deletion) {
        do {
            switch item {
            case .feeling(let entry): try journal.delete(entry.id)
            case .measurement(let entry): try data.deleteReading(entry.id)
            case .nap(let entry): try data.deleteNap(entry.id); publishSleep()
            }
            reloadJournal()
            presentToast("已删除记录并同步报告", icon: "trash.circle.fill")
        } catch {
            Diagnostics.failure("删除记录失败", batch: UUID(), error: error)
            saveFailed = true
        }
    }

    private func switchSheet(to next: Editor) {
        sheet = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            sheet = next
        }
    }

    private func presentToast(_ message: String, icon: String = "checkmark.circle.fill") {
        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
            toast = ToastNotice(message: message, icon: icon)
        }
    }

    private struct RevisionInput: Equatable, Sendable {
        let period: InsightPeriod
        let date: Date
        let calendar: Calendar
        let revision: Int
        let entries: [FeelingEntry]
    }

    private var revisionInput: RevisionInput? {
        guard tab == .insights, !data.loading, !data.healthFailed, !journalFailed else { return nil }
        return RevisionInput(period: reportPeriod, date: reportDate, calendar: calendar,
                             revision: data.revision, entries: entries)
    }

    private nonisolated static func generation(
        _ request: RevisionInput, index: HealthDayIndex, sleep: SleepReview
    ) -> Generation {
        var calendar = request.calendar
        calendar.firstWeekday = 2
        let reportDate = request.date
        let reportPeriod = request.period
        func dates(_ component: Calendar.Component, containing date: Date) -> [Date] {
            guard let interval = calendar.dateInterval(of: component, for: date) else { return [] }
            let count = calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 0
            return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
        }
        let selection: [Date]
        switch reportPeriod {
        case .day: selection = [calendar.startOfDay(for: reportDate)]
        case .week: selection = dates(.weekOfYear, containing: reportDate)
        case .month: selection = dates(.month, containing: reportDate)
        case .year: selection = dates(.year, containing: reportDate)
        }
        let previousDay = selection.first.flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }
        let prior: [Date]
        switch reportPeriod {
        case .day: prior = []
        case .week: prior = previousDay.map { dates(.weekOfYear, containing: $0) } ?? []
        case .month: prior = [-1, -2].compactMap {
            calendar.date(byAdding: .month, value: $0, to: reportDate)
        }.flatMap { dates(.month, containing: $0) }
        case .year:
            if let first = selection.first, let last = selection.last {
                let end = calendar.date(byAdding: .day, value: 1, to: min(last, calendar.startOfDay(for: Date())))!
                let window = PeriodComparisonIndex.previousYear(for: first..<max(first, end), calendar: calendar)
                prior = previousDay.map { dates(.year, containing: $0).filter(window.contains) } ?? []
            } else {
                prior = []
            }
        }
        let relevantDays = Set(prior + selection).sorted()
        let relevant = Set(relevantDays)
        let metrics = relevantDays
            .flatMap { index.readings(on: $0, calendar: calendar) }
            .sorted { $0.id < $1.id }
        let workouts = relevantDays
            .flatMap { index.workouts(on: $0, calendar: calendar) }
            .sorted { $0.id.uuidString < $1.id.uuidString }
        return Generation(
            key: "\(reportPeriod.rawValue)-\(selection.first?.timeIntervalSinceReferenceDate ?? 0)",
            entries: request.entries.filter { relevant.contains(calendar.startOfDay(for: $0.occurredAt)) }.sorted { $0.id.uuidString < $1.id.uuidString },
            sleep: relevantDays.map { sleep.day($0, calendar: calendar) },
            metrics: metrics,
            workouts: workouts,
            readingInProgress: false
        )
    }

    private func updateRevision(_ request: RevisionInput) async {
        let index = data.dayIndex
        let sleep = data.sleepIndex
        let input = await Task.detached(priority: .utility) {
            Self.generation(request, index: index, sleep: sleep)
        }.value
        guard !Task.isCancelled, revisionInput == request else { return }
        do {
            reportRevision = try history.reconcile(
                key: input.key,
                version: WeeklyPressureReview.ruleVersion,
                count: input.count,
                input: input
            )
        } catch {
            reportRevision = nil
            Diagnostics.failure("报告生成信息保存失败", batch: UUID(), error: error)
        }
    }

    private struct Generation: Sendable, Encodable {
        let key: String
        let entries: [FeelingEntry]
        let sleep: [SleepDay]
        let metrics: [HealthReading]
        let workouts: [WorkoutReading]
        let readingInProgress: Bool

        var count: Int {
            let sleepRecords = sleep.reduce(0) { $0 + $1.samples.count + $1.naps.count }
            return entries.count + sleepRecords + metrics.count + workouts.count
        }
    }
}
#endif
