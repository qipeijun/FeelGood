import SwiftUI
import FeelingJournal

struct JournalView: View {
    let journal: FeelingJournal
    let data: ReviewData
    let watch: WatchLink
    let history: ReportHistory

    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: Tab = .today
    @State private var selectedDate = Date()
    @State private var reportDate = Date()
    @State private var reportPeriod: ReportPeriod = .week
    @State private var sheet: Editor?
    @State private var deletion: Deletion?
    @State private var entries: [FeelingEntry] = []
    @State private var journalFailed = false
    @State private var saveFailed = false
    @State private var reportRevision: ReportRevision?

    private enum Tab: Hashable {
        case today    // 今天的摘要与快记
        case trends   // 趋势日历与单日回顾
        case insights // 日报、周报、月报
    }

    private enum ReportPeriod: String, CaseIterable, Identifiable {
        case day = "日报"      // 当日事件回顾
        case week = "周报"     // 一周的配对与趋势
        case month = "月报"    // 按月比较五维变化
        var id: Self { self }
    }

    private enum Editor: Identifiable {
        case feeling(Date, FeelingEntry?) // 新记或更正感受
        case nap(Date)                    // 手工补记午睡
        case measurement(Date)            // 手工补记体重或体脂

        var id: String {
            switch self {
            case .feeling(_, let entry): entry?.id.uuidString ?? "feeling"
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
        TabView(selection: $tab) {
            NavigationStack {
                List {
                    Section {
                        Button { sheet = .feeling(Date(), nil) } label: {
                            Label("记录感受", systemImage: "square.and.pencil").font(.headline)
                        }
                        if data.canReadHealth {
                            Button("连接苹果健康") { Task { await data.authorize(calendar: calendar) } }
                        }
                    }
                    dataStatus
                    PeriodSections(current: period([calendar.startOfDay(for: Date())]), previous: nil, select: select)
                }
                .navigationTitle("今天")
                .modifier(UpdateToolbar())
                .refreshable { await reloadHealth() }
            }
            .tabItem { Label("今天", systemImage: "sun.max") }
            .tag(Tab.today)

            NavigationStack {
                List {
                    Section("选择日期") {
                        DatePicker("回顾日期", selection: $selectedDate, in: ...Date(), displayedComponents: .date)
                            .datePickerStyle(.graphical)
                    }
                    dataStatus
                    NavigationLink("查看趋势") {
                        TrendView(date: selectedDate, data: data, entries: entries, select: select)
                    }
                    dailySections(selectedDate)
                }
                .navigationTitle("趋势")
                .toolbar {
                    Button { sheet = .feeling(selectedDate, nil) } label: {
                        Label("记录感受", systemImage: "square.and.pencil")
                    }
                }
                .refreshable { await reloadHealth() }
            }
            .tabItem { Label("趋势", systemImage: "chart.xyaxis.line") }
            .tag(Tab.trends)

            NavigationStack {
                List {
                    Section {
                        Picker("报告周期", selection: $reportPeriod) {
                            ForEach(ReportPeriod.allCases) { Text($0.rawValue).tag($0) }
                        }
                        DatePicker("报告日期", selection: $reportDate, in: ...Date(), displayedComponents: .date)
                    }
                    dataStatus
                    reportSections
                    ReportRevisionView(metadata: reportRevision)
                }
                .navigationTitle("洞察")
                .refreshable { await reloadHealth() }
            }
            .tabItem { Label("洞察", systemImage: "list.bullet.rectangle") }
            .tag(Tab.insights)
        }
        .sheet(item: $sheet, content: editor)
        .alert("删除这条记录？", isPresented: Binding(
            get: { deletion != nil }, set: { if !$0 { deletion = nil } }
        ), presenting: deletion) { item in
            Button("删除", role: .destructive) { delete(item) }
            Button("取消", role: .cancel) {}
        } message: { _ in
            Text("删除会同时更新回顾与报告。")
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
        .task(id: selectedDate) { await data.refresh(around: selectedDate, calendar: calendar) }
        .task(id: reportDate) { await data.refresh(around: reportDate, calendar: calendar) }
        .task(id: tab == .insights ? generation : nil) {
            guard tab == .insights, !data.loading, !data.healthFailed, !journalFailed else { return }
            updateRevision()
        }
        .onChange(of: watch.revision) { _, _ in reloadJournal() }
        .onChange(of: watchTotal) { _, _ in publishSleep() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                reloadJournal()
                awaitRefresh()
            }
        }
    }

    @ViewBuilder private var dataStatus: some View {
        if data.loading { ProgressView("读取健康记录") }
        if data.healthFailed {
            Button("健康数据暂时无法读取，重试") { awaitRefresh() }
        }
        if journalFailed {
            Button("感受记录暂时无法读取，重试", action: reloadJournal)
        }
        if data.storageFailed {
            Text("部分本地资料暂时无法读取").foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private func dailySections(_ day: Date) -> some View {
        let sleep = data.sleep(on: day, calendar: calendar)
        let health = data.allHealth
        let feedback = entries.filter { calendar.isDate($0.occurredAt, inSameDayAs: day) }
        let readings = health.readings.filter {
            $0.metric != .steps && calendar.isDate($0.date, inSameDayAs: day)
        }
        let workouts = health.workouts.filter { calendar.isDate($0.start, inSameDayAs: day) }
        let sleepEvents = sleep.samples.filter {
            $0.phase != .inBed && $0.phase != .awake
        }
        let events: [DayEvent] = feedback.map(DayEvent.feeling) + readings.map(DayEvent.measurement) +
            workouts.map(DayEvent.workout) + sleep.naps.map(DayEvent.nap) + sleepEvents.map(DayEvent.sleep)
        Section("当日时间线") {
            if events.isEmpty && !journalFailed {
                Text("当天暂无记录").foregroundStyle(.secondary)
            }
            ForEach(events.sorted { $0.date < $1.date }) { event in
                eventRow(event)
            }
        }
        SleepSection(day: sleep, confirm: confirmNap, addNap: { sheet = .nap(day) })
        MetricSections(data: data.allHealth, date: day, calendar: calendar,
                       addMeasurement: { sheet = .measurement(day) },
                       askDelete: { deletion = .measurement($0) })
    }

    @ViewBuilder private func eventRow(_ event: DayEvent) -> some View {
        switch event {
        case .feeling(let entry):
            FeelingRow(entry: entry)
                .swipeActions {
                    Button("更正") { sheet = .feeling(entry.occurredAt, entry) }.tint(.accentColor)
                    Button("删除", role: .destructive) { deletion = .feeling(entry) }
                }
                .accessibilityAction(named: "更正") { sheet = .feeling(entry.occurredAt, entry) }
                .accessibilityAction(named: "删除") { deletion = .feeling(entry) }
        case .measurement(let entry):
            eventLabel(date: entry.date, title: "\(entry.metric.title) · \(entry.value.formatted(.number.precision(.fractionLength(0...2)))) \(entry.metric.unit)", source: entry.source)
        case .workout(let entry):
            eventLabel(date: entry.start, title: "\(entry.title) · \(Int(entry.duration / 60)) 分钟", source: entry.source)
        case .nap(let entry):
            eventLabel(date: entry.start, title: entry.status == .pending ? "午睡待确认" : "午睡已确认", source: entry.source)
                .swipeActions {
                    if entry.status == .confirmed {
                        Button("删除本人记录", role: .destructive) { deletion = .nap(entry) }
                    }
                }
        case .sleep(let entry):
            eventLabel(date: entry.end, title: entry.phase.title, source: entry.source)
        }
    }

    private func eventLabel(date: Date, title: String, source: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(date, format: .dateTime.hour().minute()).monospacedDigit().font(.caption)
            Text(title).font(.headline)
            Text(source).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var reportSections: some View {
        switch reportPeriod {
        case .day:
            dailySections(reportDate)
        case .week:
            PressureWeekSection(review: week, select: select)
            PeriodSections(current: period(week.days), previous: nil, select: select)
        case .month:
            let current = dates(.month, containing: reportDate)
            let previous = current.first.flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }
            PeriodSections(current: period(current),
                           previous: previous.map { period(dates(.month, containing: $0)) }, select: select)
        }
    }

    @ViewBuilder private func editor(_ item: Editor) -> some View {
        switch item {
        case .feeling(let date, let original):
            FeelingEditor(initialDate: date, isBackdated: !calendar.isDateInToday(date), original: original) { entry in
                if original == nil { try journal.save(entry) } else { try journal.correct(entry) }
                reloadJournal()
                select(entry.occurredAt)
                sheet = nil
            }
        case .nap(let date):
            NapEditor(date: date) { start, end in
                try data.saveNap(Nap(start: start, end: end, source: "本人补记", status: .confirmed))
                publishSleep()
            }
        case .measurement(let date):
            MeasurementEditor(date: calendar.isDateInToday(date) ? Date() : date) { try data.saveReading($0) }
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

    private func period(_ days: [Date]) -> PeriodReview {
        PeriodReview(days: days, health: data.allHealth, naps: data.naps, entries: entries, calendar: calendar)
    }

    private func select(_ date: Date) {
        guard date <= Date() else { return }
        selectedDate = date
        tab = .trends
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
        await data.refresh(around: min(selectedDate, reportDate), calendar: calendar)
        publishSleep()
    }

    private func awaitRefresh() { Task { await reloadHealth() } }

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
        } catch { saveFailed = true }
    }

    private func delete(_ item: Deletion) {
        do {
            switch item {
            case .feeling(let entry): try journal.delete(entry.id)
            case .measurement(let entry): try data.deleteReading(entry.id)
            case .nap(let entry): try data.deleteNap(entry.id); publishSleep()
            }
            reloadJournal()
        } catch {
            Diagnostics.failure("删除记录失败", batch: UUID(), error: error)
            saveFailed = true
        }
    }

    private enum DayEvent: Identifiable {
        case feeling(FeelingEntry)      // 本人填报的感受
        case measurement(HealthReading) // 身体测量值
        case workout(WorkoutReading)   // 有起止时间的训练
        case nap(Nap)                  // 本人记录或待确认的午睡
        case sleep(SleepSample)         // 来源记录的睡眠片段

        var id: String {
            switch self {
            case .feeling(let entry): "feeling-\(entry.id)"
            case .measurement(let entry): "measurement-\(entry.id)"
            case .workout(let entry): "workout-\(entry.id)"
            case .nap(let entry): "nap-\(entry.id)"
            case .sleep(let entry): "sleep-\(entry.id)"
            }
        }

        var date: Date {
            switch self {
            case .feeling(let entry): entry.occurredAt
            case .measurement(let entry): entry.date
            case .workout(let entry): entry.start
            case .nap(let entry): entry.start
            case .sleep(let entry): entry.end
            }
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
        // 月报同时使用上月，指纹随比较期的订正和删除更新。
        let previousDay = selection.first.flatMap { calendar.date(byAdding: .day, value: -1, to: $0) }
        let prior = reportPeriod == .month ? previousDay.map { dates(.month, containing: $0) } ?? [] : []
        let relevant = Set(prior + selection)
        return Generation(
            key: "\(reportPeriod.rawValue)-\(selection.first?.timeIntervalSinceReferenceDate ?? 0)",
            entries: entries.filter { relevant.contains(calendar.startOfDay(for: $0.occurredAt)) }.sorted { $0.id.uuidString < $1.id.uuidString },
            sleep: allHealth.sleep.filter { relevant.contains(calendar.startOfDay(for: $0.end)) }.sorted { $0.id.uuidString < $1.id.uuidString },
            naps: data.naps.filter { relevant.contains(calendar.startOfDay(for: $0.end)) }.sorted { $0.id.uuidString < $1.id.uuidString },
            metrics: allHealth.readings.filter { relevant.contains(calendar.startOfDay(for: $0.date)) }.sorted { $0.id < $1.id },
            workouts: allHealth.workouts.filter { relevant.contains(calendar.startOfDay(for: $0.start)) }.sorted { $0.id.uuidString < $1.id.uuidString },
            readingInProgress: data.loading
        )
    }

    private func updateRevision() {
        let input = generation
        do {
            reportRevision = try history.reconcile(key: input.key,
                version: WeeklyPressureReview.ruleVersion, count: input.count, input: input)
        } catch {
            reportRevision = nil
            Diagnostics.failure("报告生成信息保存失败", batch: UUID(), error: error)
        }
    }

    private struct Generation: Equatable, Encodable {
        let key: String
        let entries: [FeelingEntry]
        let sleep: [SleepSample]
        let naps: [Nap]
        let metrics: [HealthReading]
        let workouts: [WorkoutReading]
        let readingInProgress: Bool

        var count: Int { entries.count + sleep.count + naps.count + metrics.count + workouts.count }
    }
}

private struct FeelingRow: View {
    let entry: FeelingEntry

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Label {
                Text(entry.occurredAt, format: .dateTime.hour().minute()).monospacedDigit()
            } icon: {
                Image(systemName: "circle.fill").imageScale(.small).foregroundStyle(Color.accentColor)
            }
            .font(.caption.weight(.semibold))
            Text("\(entry.allDay == true ? "全天心情" : entry.feeling.descriptor.kind.title) · \(entry.feeling.descriptor.title)")
                .font(.headline)
            if !entry.note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Text(entry.note) }
            Text(entry.source.title).font(.caption).foregroundStyle(.secondary)
            Text("填写于 \(entry.recordedAt.formatted(.dateTime.year().month().day().hour().minute()))")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
