#if os(iOS)
import SwiftUI
import FeelingJournal

/// iPhone 应用根壳：三标签原生导航、跨页统一单日时间线推入、全局悬浮快记与数据同步编排。
struct JournalView: View {
    let journal: FeelingJournal
    let data: ReviewData
    let watch: WatchLink
    let history: ReportHistory

    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var tab: Tab = .today
    @State private var todayPath = NavigationPath()
    @State private var trendsPath = NavigationPath()
    @State private var insightsPath = NavigationPath()

    @State private var trendAxis: TrendAxis = .weight
    @State private var trendWindow: TrendWindow = .month
    @State private var trendAnchorDate = Date()

    @State private var reportDate = Date()
    @State private var reportPeriod: InsightPeriod = .week
    @State private var activeDayDate = Date()

    @State private var sheet: Editor?
    @State private var deletion: Deletion?
    @State private var entries: [FeelingEntry] = []
    @State private var journalFailed = false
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
        case insights // 日报、周报与月报
    }

    private enum Editor: Identifiable {
        case feeling(Date, FeelingKind, FeelingEntry?) // 新记或更正感受
        case nap(Date)                                 // 手工补记午睡
        case measurement(Date)                         // 手工补记体重或体脂

        var id: String {
            switch self {
            case .feeling(_, _, let entry): entry?.id.uuidString ?? "feeling"
            case .nap: "nap"
            case .measurement: "measurement"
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
        ZStack(alignment: .bottomTrailing) {
            TabView(selection: $tab) {
                NavigationStack(path: $todayPath) {
                    TodayView(
                        data: data,
                        entries: entries,
                        journalFailed: journalFailed,
                        reloadJournal: reloadJournal,
                        reloadHealth: reloadHealth,
                        authorizeHealth: { await data.authorize(calendar: calendar); publishSleep() },
                        confirmNap: confirmNap,
                        openDay: { pushDay($0, on: .today) },
                        openTrend: { axis in
                            trendAxis = axis
                            tab = .trends
                        },
                        openQuickLog: { kind in sheet = .feeling(Date(), kind, nil) }
                    )
                    .navigationDestination(for: Date.self) { target in
                        dayTimelineDestination(initial: target)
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
                        reloadHealth: reloadHealth,
                        openDay: { pushDay($0, on: .trends) },
                        addMeasurement: { sheet = .measurement($0) }
                    )
                    .navigationDestination(for: Date.self) { target in
                        dayTimelineDestination(initial: target)
                    }
                }
                .tabItem { Label("趋势", systemImage: "chart.xyaxis.line") }
                .tag(Tab.trends)

                NavigationStack(path: $insightsPath) {
                    InsightsView(
                        period: $reportPeriod,
                        reportDate: $reportDate,
                        data: data,
                        entries: entries,
                        revision: reportRevision,
                        reloadHealth: reloadHealth,
                        openDay: { pushDay($0, on: .insights) },
                        confirmNap: confirmNap,
                        addFeeling: { sheet = .feeling($0, .pressure, nil) },
                        editFeeling: { sheet = .feeling($0.occurredAt, $0.feeling.descriptor.kind, $0) },
                        deleteFeeling: { deletion = .feeling($0) },
                        addNap: { sheet = .nap($0) },
                        deleteNap: { deletion = .nap($0) },
                        addMeasurement: { sheet = .measurement($0) },
                        deleteMeasurement: { deletion = .measurement($0) }
                    )
                    .navigationDestination(for: Date.self) { target in
                        dayTimelineDestination(initial: target)
                    }
                }
                .tabItem { Label("洞察", systemImage: "lightbulb") }
                .tag(Tab.insights)
            }
            .fgAdaptiveTabBarMinimize()

            if isOnRootTab {
                QuickLogFloatingButton {
                    sheet = .feeling(Date(), .pressure, nil)
                }
                .padding(.trailing, 18)
                .padding(.bottom, 68)
                .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
            }
        }
        .animation(reduceMotion ? nil : FGMotion.snappy, value: isOnRootTab)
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
        .sheet(item: $sheet, content: editor)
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
        .task {
            reloadJournal()
            watch.activate()
            data.observe(calendar: calendar)
            await reloadHealth()
        }
        .task(id: trendAnchorDate) { await data.refresh(around: trendAnchorDate, calendar: calendar) }
        .task(id: reportDate) { await data.refresh(around: reportDate, calendar: calendar) }
        .task(id: activeDayDate) { await data.refresh(around: activeDayDate, calendar: calendar) }
        .task(id: tab == .insights ? generation : nil) {
            guard tab == .insights, !data.loading, !data.healthFailed, !journalFailed else { return }
            updateRevision()
        }
        .onChange(of: watch.revision) { _, _ in reloadJournal() }
        .onChange(of: watchTotal) { _, _ in publishSleep() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                reloadJournal()
                Task { await reloadHealth() }
            }
        }
    }

    private var isOnRootTab: Bool {
        switch tab {
        case .today: todayPath.isEmpty
        case .trends: trendsPath.isEmpty
        case .insights: insightsPath.isEmpty
        }
    }

    private func pushDay(_ date: Date, on targetTab: Tab) {
        let clamped = min(date, Date())
        activeDayDate = clamped
        switch targetTab {
        case .today: todayPath.append(clamped)
        case .trends: trendsPath.append(clamped)
        case .insights: insightsPath.append(clamped)
        }
    }

    private func dayTimelineDestination(initial: Date) -> some View {
        DayTimelineView(
            selectedDate: $activeDayDate,
            data: data,
            entries: entries,
            confirmNap: confirmNap,
            addFeeling: { sheet = .feeling($0, .pressure, nil) },
            editFeeling: { sheet = .feeling($0.occurredAt, $0.feeling.descriptor.kind, $0) },
            deleteFeeling: { deletion = .feeling($0) },
            addNap: { sheet = .nap($0) },
            deleteNap: { deletion = .nap($0) },
            addMeasurement: { sheet = .measurement($0) },
            deleteMeasurement: { deletion = .measurement($0) }
        )
        .onAppear {
            if !calendar.isDate(activeDayDate, inSameDayAs: initial) {
                activeDayDate = initial
            }
        }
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
                presentToast("已补记午睡并同步手表", icon: "moon.zzz.fill")
            }
        case .measurement(let date):
            MeasurementEditor(date: calendar.isDateInToday(date) ? Date() : date) { reading in
                try data.saveReading(reading)
                presentToast("已保存\(reading.metric.title)记录")
            }
        }
    }

    private var week: WeeklyPressureReview {
        WeeklyPressureReview(containing: reportDate, calendar: calendar, entries: entries) {
            data.sleep(on: $0, calendar: calendar).mainDuration
        }
    }

    private func dates(_ component: Calendar.Component, containing date: Date) -> [Date] {
        guard let interval = calendar.dateInterval(of: component, for: date) else { return [] }
        let count = calendar.dateComponents([.day], from: interval.start, to: interval.end).day ?? 0
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: interval.start) }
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

    private func reloadHealth() async {
        let earliest = min(trendAnchorDate, min(reportDate, activeDayDate))
        await data.refresh(around: earliest, calendar: calendar)
        publishSleep()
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

    private func presentToast(_ message: String, icon: String = "checkmark.circle.fill") {
        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
            toast = ToastNotice(message: message, icon: icon)
        }
    }

    private var generation: Generation {
        let selection: [Date]
        switch reportPeriod {
        case .day: selection = [calendar.startOfDay(for: reportDate)]
        case .week: selection = week.days
        case .month: selection = dates(.month, containing: reportDate)
        }
        let allHealth = data.allHealth
        let previousDay = selection.first.flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }
        let prior = reportPeriod == .month ? previousDay.map { dates(.month, containing: $0) } ?? [] : []
        let relevant = Set(prior + selection)
        return Generation(
            key: "\(reportPeriod.rawValue)-\(selection.first?.timeIntervalSinceReferenceDate ?? 0)",
            entries: entries.filter { relevant.contains(calendar.startOfDay(for: $0.occurredAt)) }.sorted { $0.id.uuidString < $1.id.uuidString },
            sleep: relevant.sorted().map { data.sleep(on: $0, calendar: calendar) },
            metrics: allHealth.readings.filter { relevant.contains(calendar.startOfDay(for: $0.date)) }.sorted { $0.id < $1.id },
            workouts: allHealth.workouts.filter { relevant.contains(calendar.startOfDay(for: $0.start)) }.sorted { $0.id.uuidString < $1.id.uuidString },
            readingInProgress: data.loading
        )
    }

    private func updateRevision() {
        let input = generation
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

    private struct Generation: Equatable, Encodable {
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
