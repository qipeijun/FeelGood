#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

/// 「趋势」一级页的五大健康维度。
enum TrendAxis: String, CaseIterable, Identifiable {
    case weight = "体重"
    case sleep = "睡眠"
    case mood = "情绪"
    case pressure = "压力与心脏"
    case activity = "活动"

    var id: Self { self }
}

/// 趋势周期窗口。
enum TrendWindow: Int, CaseIterable, Identifiable {
    case week = 7
    case month = 30
    case quarter = 90
    case year = 365

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .week: "周"
        case .month: "月"
        case .quarter: "季"
        case .year: "年"
        }
    }
}

/// 「趋势」一级页：多周期分桶图表（周/月按日、季按周、年按月）+ 隔离拖选交互 + 情绪月历 + 近期回顾。
struct TrendsView: View {
    @Binding var axis: TrendAxis
    @Binding var window: TrendWindow
    @Binding var anchorDate: Date
    let data: ReviewData
    let entries: [FeelingEntry]
    let reloadHealth: () async -> Void
    let openDay: (Date) -> Void
    let addMeasurement: (Date) -> Void
    let openQuickLog: () -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cardiacMetric: HealthMetric = .hrv
    @State private var showDateJump = false
    @State private var selectionTick = 0

    private var granularity: TrendGranularity {
        TrendGranularity.recommended(forWindowDays: window.rawValue)
    }

    private var canStepNextMonth: Bool {
        guard let currentMonth = calendar.dateInterval(of: .month, for: Date()),
              let anchorMonth = calendar.dateInterval(of: .month, for: anchorDate) else { return false }
        return anchorMonth.start < currentMonth.start
    }

    private var days: [Date] {
        let endpoint = calendar.startOfDay(for: anchorDate)
        return (0..<window.rawValue).reversed().compactMap {
            calendar.date(byAdding: .day, value: -$0, to: endpoint)
        }
    }

    private var chartDomain: ClosedRange<Date> {
        let first = days.first ?? calendar.startOfDay(for: anchorDate)
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: anchorDate)) ?? anchorDate
        return first...end
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("时间范围", selection: $window) {
                    ForEach(TrendWindow.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)

                metricChipBar

                switch axis {
                case .weight:
                    WeightTrendChartCard(
                        days: days,
                        granularity: granularity,
                        chartDomain: chartDomain,
                        anchorDate: anchorDate,
                        data: data,
                        calendar: calendar,
                        addMeasurement: addMeasurement,
                        openDay: openDay
                    )
                    bodyFatCard
                case .sleep:
                    SleepTrendChartCard(
                        days: days,
                        granularity: granularity,
                        chartDomain: chartDomain,
                        data: data,
                        calendar: calendar,
                        openDay: openDay
                    )
                case .mood:
                    moodCalendarCard
                    moodDistributionCard
                case .pressure:
                    CardiacTrendChartCard(
                        cardiacMetric: $cardiacMetric,
                        days: days,
                        granularity: granularity,
                        chartDomain: chartDomain,
                        anchorDate: anchorDate,
                        data: data,
                        entries: entries,
                        calendar: calendar,
                        openDay: openDay
                    )
                case .activity:
                    ActivityStepsChartCard(
                        days: days,
                        granularity: granularity,
                        chartDomain: chartDomain,
                        data: data,
                        calendar: calendar,
                        openDay: openDay
                    )
                    recentWorkoutsCard
                }

                recentDaysSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 32)
        }
        .background(FGTheme.canvas.ignoresSafeArea())
        .navigationTitle("趋势")
        .navigationBarTitleDisplayMode(.large)
        .sensoryFeedback(.selection, trigger: selectionTick)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showDateJump = true } label: {
                    Image(systemName: "calendar")
                }
                .accessibilityLabel("按日历选择历史日期")

                Button(action: openQuickLog) {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                }
                .accessibilityLabel("记录此刻感受")
            }
        }
        .sheet(isPresented: $showDateJump) {
            NavigationStack {
                VStack {
                    DatePicker("跳转到日期", selection: $anchorDate, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                        .padding()
                    Button("打开这一天的时间线") {
                        showDateJump = false
                        openDay(anchorDate)
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                    .background(Capsule().fill(FGTheme.brand))
                    Spacer()
                }
                .navigationTitle("选择历史日期")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("完成") { showDateJump = false }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .presentationCornerRadius(28)
        }
        .refreshable { await reloadHealth() }
    }

    private var metricChipBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(TrendAxis.allCases) { item in
                    let isSelected = axis == item
                    Button {
                        selectionTick += 1
                        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                            axis = item
                        }
                    } label: {
                        Text(item.rawValue)
                            .font(.subheadline.weight(isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? FGTheme.surface : Color.secondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(
                                Capsule()
                                    .fill(isSelected ? Color.primary : FGTheme.surface)
                            )
                            .overlay(
                                Capsule()
                                    .strokeBorder(isSelected ? Color.clear : FGTheme.cardStroke, lineWidth: 0.5)
                            )
                    }
                    .buttonStyle(FGPressButtonStyle())
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: - 体脂率独立卡片

    private var bodyFatCard: some View {
        let validDays = Set(days)
        let fatReadings = data.dayIndex.readings(for: .bodyFat).filter {
            validDays.contains(calendar.startOfDay(for: $0.date))
        }.sorted { $0.date < $1.date }

        return FGCard(padding: 14, cornerRadius: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text("体脂率（独立记录）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let latest = fatReadings.last {
                        Text("\(latest.value.formatted(.number.precision(.fractionLength(1)))) % · \(latest.source)")
                            .font(.subheadline.weight(.semibold))
                            .monospacedDigit()
                    } else {
                        Text("这段时间暂无体脂率样本")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                if !fatReadings.isEmpty {
                    Text("\(Set(fatReadings.map { calendar.startOfDay(for: $0.date) }).count) 天有效")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: - 情绪圆形月历与分布

    private var moodCalendarCard: some View {
        let monthDays = MoodCalendarDay.buildMonth(containing: anchorDate, entries: entries, calendar: calendar)
        let firstWeekdayOffset: Int = {
            guard let first = monthDays.first?.date else { return 0 }
            let weekday = calendar.component(.weekday, from: first)
            return (weekday + 5) % 7
        }()
        let filledCount = monthDays.count { $0.feeling != nil }

        return FGCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button { stepMonth(by: -1) } label: {
                        Image(systemName: "chevron.left")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(FGTheme.surfaceSubtle))
                    }
                    .accessibilityLabel("上个月")

                    Text(anchorDate, format: .dateTime.year().month())
                        .font(.subheadline.weight(.bold))

                    Button { stepMonth(by: 1) } label: {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(FGTheme.surfaceSubtle))
                    }
                    .disabled(!canStepNextMonth)
                    .opacity(canStepNextMonth ? 1 : 0.3)
                    .accessibilityLabel("下个月")

                    Spacer()
                    Text("已填 \(filledCount)/\(monthDays.count) 天")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FGTheme.brand)
                }

                let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
                LazyVGrid(columns: columns, spacing: 7) {
                    ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { label in
                        Text(label)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }

                    ForEach(0..<firstWeekdayOffset, id: \.self) { _ in
                        Color.clear.frame(height: 32)
                    }

                    ForEach(monthDays) { cell in
                        Button { openDay(cell.date) } label: {
                            if let feeling = cell.feeling {
                                Text("\(cell.dayNumber)")
                                    .font(.system(size: 13, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(Circle().fill(FGTheme.color(for: feeling)))
                            } else {
                                Text("\(cell.dayNumber)")
                                    .font(.system(size: 13, weight: .medium, design: .rounded))
                                    .foregroundStyle(.tertiary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(Circle().fill(FGTheme.surfaceSubtle))
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.secondary.opacity(0.32), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
                                    )
                            }
                        }
                        .buttonStyle(FGPressButtonStyle())
                        .accessibilityLabel("\(cell.date.formatted(.dateTime.month().day()))，\(cell.feeling?.descriptor.title ?? "未填写")")
                    }
                }

                Divider().opacity(0.6)

                HStack(spacing: 10) {
                    ForEach([Feeling.veryLowMood, .lowMood, .calm, .happy, .veryHappy]) { item in
                        HStack(spacing: 4) {
                            Circle().fill(FGTheme.color(for: item)).frame(width: 7, height: 7)
                            Text(item.descriptor.title)
                        }
                    }
                    HStack(spacing: 4) {
                        Circle()
                            .strokeBorder(Color.secondary.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                            .frame(width: 7, height: 7)
                        Text("未填")
                    }
                }
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var moodDistributionCard: some View {
        let review = PeriodReview(
            days: days,
            health: data.allHealth,
            naps: data.naps,
            entries: entries,
            calendar: calendar,
            sleepIndex: data.sleepIndex
        )
        let instantTotal = review.feedbackDates(.mood, allDay: false).count
        let allDayTotal = review.feedbackDates(.mood, allDay: true).count
        let moods = Feeling.allCases.filter { $0.descriptor.kind == .mood }

        return FGCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("心情分布（按有效日期计）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("即时 \(instantTotal) 天 · 全天 \(allDayTotal) 天")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                ForEach(moods) { item in
                    let instantDays = review.reportedDates(item, allDay: false).count
                    let allDayDays = review.reportedDates(item, allDay: true).count
                    HStack(spacing: 8) {
                        Circle()
                            .fill(FGTheme.color(for: item))
                            .frame(width: 8, height: 8)
                        Text(item.descriptor.title)
                            .font(.subheadline.weight(.medium))
                        Spacer()
                        Text("即时 \(instantDays) 天")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text("全天 \(allDayDays) 天")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    // MARK: - 训练记录列表

    private var recentWorkoutsCard: some View {
        let workouts = days
            .flatMap { data.dayIndex.workouts(on: $0, calendar: calendar) }
            .sorted { $0.start > $1.start }

        return FGCard(padding: 14, cornerRadius: 18) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("训练记录")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(workouts.count) 次")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if workouts.isEmpty {
                    Text("这段时间暂无训练记录。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(workouts.prefix(5)) { item in
                        Button { openDay(item.start) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(item.title) · \(DurationFormat.text(item.duration))")
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(.primary)
                                    Text("\(item.start.formatted(.dateTime.month().day().hour().minute())) · \(item.source)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        if item.id != workouts.prefix(5).last?.id {
                            Divider()
                        }
                    }
                }
            }
        }
    }

    // MARK: - 近期状态分组列表

    private var recentDaysSection: some View {
        let recent = Array(days.suffix(7).reversed())
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("近期状态记录")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("点按查看单日")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)

            FGCard(padding: 0, cornerRadius: 20) {
                VStack(spacing: 0) {
                    ForEach(Array(recent.enumerated()), id: \.element) { idx, day in
                        let hasFeeling = entries.contains { calendar.isDate($0.occurredAt, inSameDayAs: day) }
                        let sleepText = data.sleep(on: day, calendar: calendar).totalDuration.map { DurationFormat.text($0) }
                        let pressure = entries
                            .filter { $0.feeling.descriptor.kind == .pressure && calendar.isDate($0.occurredAt, inSameDayAs: day) }
                            .max { $0.occurredAt < $1.occurredAt }

                        Button { openDay(day) } label: {
                            HStack(spacing: 10) {
                                DualTrackNode(track: hasFeeling ? .feeling : .measurement)
                                Text(day, format: .dateTime.month().day().weekday())
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .frame(width: 92, alignment: .leading)
                                Text(compactSummary(sleepText: sleepText, pressure: pressure))
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 13)
                        }
                        if idx < recent.count - 1 {
                            Divider().padding(.leading, 36)
                        }
                    }
                }
            }
        }
    }

    private func compactSummary(sleepText: String?, pressure: FeelingEntry?) -> String {
        var parts: [String] = []
        if let sleepText { parts.append(sleepText) }
        if let pressure { parts.append("压力\(pressure.feeling.descriptor.title)") }
        return parts.isEmpty ? "暂无记录" : parts.joined(separator: " · ")
    }

    private func stepMonth(by delta: Int) {
        guard let next = calendar.date(byAdding: .month, value: delta, to: anchorDate) else { return }
        selectionTick += 1
        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
            anchorDate = min(next, Date())
        }
    }
}

// MARK: - 独立隔离图表卡片：拖选仅重绘自身，保障 120Hz 丝滑

private struct WeightTrendChartCard: View {
    let days: [Date]
    let granularity: TrendGranularity
    let chartDomain: ClosedRange<Date>
    let anchorDate: Date
    let data: ReviewData
    let calendar: Calendar
    let addMeasurement: (Date) -> Void
    let openDay: (Date) -> Void

    @State private var inspectedDate: Date?

    var body: some View {
        let validDays = Set(days)
        let weightPool = data.dayIndex.readings(for: .weight)
        let readings = weightPool.filter {
            validDays.contains(calendar.startOfDay(for: $0.date))
        }.sorted { $0.date < $1.date }
        let aggregated = TrendAggregation.metricSeries(
            metric: .weight,
            days: days,
            granularity: granularity,
            readings: weightPool,
            calendar: calendar
        )
        let means = data.allHealth.weightAverages(on: days, calendar: calendar)
        let segments = weightSegments(means)
        let activeBucket = inspectedDate.flatMap { nearestBucket(to: $0, in: aggregated.buckets) }
        let activeDay = inspectedDate.map { calendar.startOfDay(for: $0) }
        let highlightedReading = activeDay.flatMap { day in
            readings.last { calendar.isDate($0.date, inSameDayAs: day) }
        } ?? readings.last

        return FGCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(granularity == .day ? "体重 · 原始点与分来源 7 日均线" : "体重 · \(granularity.label)与范围")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    SemanticBadge(text: granularity.label, tint: FGTheme.brand, isEmphasized: granularity != .day)
                }

                HStack(alignment: .firstTextBaseline) {
                    if let bucket = activeBucket, granularity != .day {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(bucket.value.formatted(.number.precision(.fractionLength(1))))
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                            Text("kg")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text("(\(bucket.minValue.formatted(.number.precision(.fractionLength(1))))–\(bucket.maxValue.formatted(.number.precision(.fractionLength(1)))))")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    } else if let current = highlightedReading {
                        HStack(alignment: .firstTextBaseline, spacing: 3) {
                            Text(current.value.formatted(.number.precision(.fractionLength(1))))
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .contentTransition(.numericText())
                            Text("kg")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("暂无称重记录")
                            .font(.headline)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    Button("补记") { addMeasurement(anchorDate) }
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FGTheme.brand)
                }

                if readings.isEmpty && means.isEmpty {
                    TrendEmptyHint("连接苹果健康或点补记体重，同来源按当日首次有效称量计算 7 日均线。")
                } else {
                    Chart {
                        if granularity == .day {
                            ForEach(segments, id: \.key) { segment in
                                ForEach(segment.points, id: \.day) { point in
                                    AreaMark(
                                        x: .value("日期", point.day),
                                        y: .value("七日均线", point.average),
                                        series: .value("均线阴影", segment.key)
                                    )
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [FGTheme.brand.opacity(0.14), .clear],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .interpolationMethod(.catmullRom)

                                    LineMark(
                                        x: .value("日期", point.day),
                                        y: .value("七日均线", point.average),
                                        series: .value("均线", segment.key)
                                    )
                                    .foregroundStyle(by: .value("来源", "\(point.source) · 7日均"))
                                    .lineStyle(StrokeStyle(lineWidth: 2.4, lineCap: .round))
                                    .interpolationMethod(.catmullRom)
                                }
                            }

                            ForEach(readings) { reading in
                                let isHighlighted = activeDay.map { calendar.isDate(reading.date, inSameDayAs: $0) } ?? false
                                PointMark(
                                    x: .value("日期", reading.date),
                                    y: .value("体重", reading.value)
                                )
                                .foregroundStyle(by: .value("来源", reading.source))
                                .symbolSize(isHighlighted ? 72 : 34)
                            }
                        } else {
                            ForEach(aggregated.buckets) { bucket in
                                if bucket.maxValue > bucket.minValue {
                                    RuleMark(
                                        x: .value("周期", bucket.start),
                                        yStart: .value("最低", bucket.minValue),
                                        yEnd: .value("最高", bucket.maxValue)
                                    )
                                    .foregroundStyle(FGTheme.brand.opacity(0.28))
                                    .lineStyle(StrokeStyle(lineWidth: 6, lineCap: .round))
                                }

                                LineMark(
                                    x: .value("周期", bucket.start),
                                    y: .value("均值", bucket.value)
                                )
                                .foregroundStyle(FGTheme.brand)
                                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                .interpolationMethod(.catmullRom)

                                PointMark(
                                    x: .value("周期", bucket.start),
                                    y: .value("均值", bucket.value)
                                )
                                .foregroundStyle(FGTheme.brand)
                                .symbolSize(activeBucket?.id == bucket.id ? 74 : 38)
                            }
                        }

                        if let marker = (granularity == .day ? activeDay : activeBucket?.start) {
                            RuleMark(x: .value("选中", marker))
                                .foregroundStyle(FGTheme.brand.opacity(0.45))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        }
                    }
                    .chartXScale(domain: chartDomain)
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXSelection(value: $inspectedDate)
                    .chartYAxis {
                        AxisMarks(position: .trailing) { _ in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2.5, 2.5]))
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 176)

                    if let stats = aggregated.stats {
                        TrendStatsStrip(
                            averageText: "\(stats.average.formatted(.number.precision(.fractionLength(1)))) kg",
                            maxText: "\(stats.maxValue.formatted(.number.precision(.fractionLength(1))))",
                            minText: "\(stats.minValue.formatted(.number.precision(.fractionLength(1))))",
                            coverageText: "\(stats.validDays)/\(stats.totalDays)天",
                            tint: FGTheme.brand
                        )
                    }

                    if let activeBucket {
                        let targetDay = granularity == .day ? (activeDay ?? activeBucket.end) : activeBucket.end
                        let detail = granularity == .day
                            ? (highlightedReading.map { "\($0.source) · \($0.value.formatted(.number.precision(.fractionLength(1)))) kg" } ?? "当日暂无称重")
                            : "均值 \(activeBucket.value.formatted(.number.precision(.fractionLength(1)))) kg · 有效 \(activeBucket.validDays) 天"
                        TrendInspectFooter(
                            label: bucketRangeLabel(activeBucket, granularity: granularity),
                            detail: detail,
                            onOpen: { openDay(targetDay) }
                        )
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: activeBucket?.id)
        .onChange(of: granularity) { _, _ in inspectedDate = nil }
    }

    private func weightSegments(_ points: [WeightAveragePoint]) -> [(key: String, points: [WeightAveragePoint])] {
        let bySource = Dictionary(grouping: points, by: \.sourceKey)
        return bySource.keys.sorted().flatMap { source -> [(key: String, points: [WeightAveragePoint])] in
            var segments: [(key: String, points: [WeightAveragePoint])] = []
            for point in bySource[source, default: []] {
                if let last = segments.last?.points.last,
                   calendar.date(byAdding: .day, value: 1, to: last.day) == point.day {
                    segments[segments.count - 1].points.append(point)
                } else {
                    segments.append((key: "\(source)-\(point.day.timeIntervalSinceReferenceDate)", points: [point]))
                }
            }
            return segments
        }
    }
}

private struct SleepTrendChartCard: View {
    let days: [Date]
    let granularity: TrendGranularity
    let chartDomain: ClosedRange<Date>
    let data: ReviewData
    let calendar: Calendar
    let openDay: (Date) -> Void

    @State private var inspectedDate: Date?

    private struct SleepBarSlice: Identifiable {
        let id: String
        let start: Date
        let hours: Double
        let category: String
    }

    private var chartUnit: Calendar.Component {
        switch granularity {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        }
    }

    var body: some View {
        let aggregated = TrendAggregation.sleepSeries(
            days: days,
            granularity: granularity,
            sleepOn: { data.sleep(on: $0, calendar: calendar) },
            calendar: calendar
        )
        let slices: [SleepBarSlice] = aggregated.buckets.flatMap { bucket -> [SleepBarSlice] in
            var result: [SleepBarSlice] = []
            if bucket.value > 0 {
                result.append(SleepBarSlice(id: "m-\(bucket.id.timeIntervalSinceReferenceDate)", start: bucket.start, hours: bucket.value, category: "夜间主睡眠"))
            }
            if bucket.secondaryValue > 0 {
                result.append(SleepBarSlice(id: "n-\(bucket.id.timeIntervalSinceReferenceDate)", start: bucket.start, hours: bucket.secondaryValue, category: "已确认午睡"))
            }
            return result
        }
        let activeBucket = inspectedDate.flatMap { nearestBucket(to: $0, in: aggregated.buckets) }
        let headerDuration: TimeInterval? = activeBucket.map { ($0.value + $0.secondaryValue) * 3600 }
            ?? aggregated.stats.map { $0.average * 3600 }

        return FGCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("全天睡眠（零基比例尺）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    SemanticBadge(text: granularity.label, tint: FGTheme.sleepCore, isEmphasized: granularity != .day)
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(DurationFormat.text(headerDuration))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    if let activeBucket {
                        Text(bucketRangeLabel(activeBucket, granularity: granularity))
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                    } else if aggregated.stats != nil {
                        Text("有效日均")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                if slices.isEmpty {
                    TrendEmptyHint("这段时间暂无睡眠记录，跨午夜样本按起床日归档。")
                } else {
                    Chart(slices) { item in
                        BarMark(
                            x: .value("日期", item.start, unit: chartUnit),
                            y: .value("小时", item.hours)
                        )
                        .foregroundStyle(by: .value("类型", item.category))
                        .cornerRadius(granularity == .day ? 4 : 6)
                    }
                    .chartForegroundStyleScale([
                        "夜间主睡眠": FGTheme.sleepCore,
                        "已确认午睡": FGTheme.brand
                    ])
                    .chartXScale(domain: chartDomain)
                    .chartXSelection(value: $inspectedDate)
                    .chartYAxis {
                        AxisMarks(position: .trailing) { value in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2.5, 2.5]))
                            AxisValueLabel {
                                if let h = value.as(Double.self) {
                                    Text("\(Int(h))h")
                                }
                            }
                        }
                    }
                    .frame(height: 176)

                    if let stats = aggregated.stats {
                        TrendStatsStrip(
                            averageText: DurationFormat.text(stats.average * 3600),
                            maxText: DurationFormat.text(stats.maxValue * 3600),
                            minText: DurationFormat.text(stats.minValue * 3600),
                            coverageText: "\(stats.validDays)/\(stats.totalDays)天",
                            tint: FGTheme.sleepCore
                        )
                    }

                    if let activeBucket {
                        let totalText = DurationFormat.text((activeBucket.value + activeBucket.secondaryValue) * 3600)
                        let detail = granularity == .day
                            ? "全天 \(totalText)"
                            : "日均 \(totalText) · 有效 \(activeBucket.validDays) 天"
                        TrendInspectFooter(
                            label: bucketRangeLabel(activeBucket, granularity: granularity),
                            detail: detail,
                            onOpen: { openDay(activeBucket.end) }
                        )
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: activeBucket?.id)
        .onChange(of: granularity) { _, _ in inspectedDate = nil }
    }
}

private struct CardiacTrendChartCard: View {
    @Binding var cardiacMetric: HealthMetric
    let days: [Date]
    let granularity: TrendGranularity
    let chartDomain: ClosedRange<Date>
    let anchorDate: Date
    let data: ReviewData
    let entries: [FeelingEntry]
    let calendar: Calendar
    let openDay: (Date) -> Void

    @State private var inspectedDate: Date?

    var body: some View {
        let validDays = Set(days)
        let cardiacPool = data.dayIndex.readings(for: cardiacMetric)
        let aggregated = TrendAggregation.metricSeries(
            metric: cardiacMetric,
            days: days,
            granularity: granularity,
            readings: cardiacPool,
            calendar: calendar
        )
        let band = CardiacRangeBand.build(metric: cardiacMetric, endingOn: anchorDate, readings: cardiacPool, calendar: calendar)
        let pressureEntries = entries.filter {
            $0.feeling.descriptor.kind == .pressure && validDays.contains(calendar.startOfDay(for: $0.occurredAt))
        }.sorted { $0.occurredAt < $1.occurredAt }
        let activeBucket = inspectedDate.flatMap { nearestBucket(to: $0, in: aggregated.buckets) }
        let displayValue = activeBucket?.value ?? aggregated.buckets.last?.value

        return FGCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Picker("心脏指标", selection: $cardiacMetric) {
                        Text("HRV · SDNN").tag(HealthMetric.hrv)
                        Text("静息心率").tag(HealthMetric.restingHeartRate)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 210)

                    Spacer()

                    if let band {
                        Text("参考 \(Int(band.lower.rounded()))–\(Int(band.upper.rounded()))")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(FGTheme.cardiacRose)
                    }
                }

                if let value = displayValue {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(value.formatted(.number.precision(.fractionLength(0...1))))
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(cardiacMetric.unit)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        SemanticBadge(text: granularity.label, tint: FGTheme.cardiacRose, isEmphasized: granularity != .day)
                    }
                }

                if aggregated.buckets.isEmpty {
                    TrendEmptyHint("暂无 \(cardiacMetric.title) 样本，个人基线不足时仍保留原始记录与本人自觉压力。")
                } else {
                    Chart {
                        if let band {
                            RectangleMark(
                                xStart: .value("起点", chartDomain.lowerBound),
                                xEnd: .value("终点", chartDomain.upperBound),
                                yStart: .value("下限", band.lower),
                                yEnd: .value("上限", band.upper)
                            )
                            .foregroundStyle(FGTheme.cardiacRose.opacity(0.11))
                        }

                        if granularity == .day {
                            ForEach(bucketSegments(aggregated.buckets), id: \.key) { segment in
                                ForEach(segment.points) { bucket in
                                    LineMark(
                                        x: .value("日期", bucket.start),
                                        y: .value(cardiacMetric.title, bucket.value),
                                        series: .value("曲线", segment.key)
                                    )
                                    .foregroundStyle(FGTheme.cardiacRose.opacity(0.85))
                                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                    .interpolationMethod(.catmullRom)
                                }
                            }
                        } else {
                            ForEach(aggregated.buckets) { bucket in
                                if bucket.maxValue > bucket.minValue {
                                    RuleMark(
                                        x: .value("周期", bucket.start),
                                        yStart: .value("最低", bucket.minValue),
                                        yEnd: .value("最高", bucket.maxValue)
                                    )
                                    .foregroundStyle(FGTheme.cardiacRose.opacity(0.28))
                                    .lineStyle(StrokeStyle(lineWidth: 6, lineCap: .round))
                                }
                            }
                        }

                        ForEach(aggregated.buckets) { bucket in
                            PointMark(
                                x: .value("日期", bucket.start),
                                y: .value(cardiacMetric.title, bucket.value)
                            )
                            .foregroundStyle(FGTheme.cardiacRose)
                            .symbolSize(activeBucket?.id == bucket.id ? 74 : 38)
                        }

                        if let activeBucket {
                            RuleMark(x: .value("选中", activeBucket.start))
                                .foregroundStyle(FGTheme.cardiacRose.opacity(0.45))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        }
                    }
                    .chartXScale(domain: chartDomain)
                    .chartYScale(domain: .automatic(includesZero: false))
                    .chartXSelection(value: $inspectedDate)
                    .chartYAxis {
                        AxisMarks(position: .trailing) { _ in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2.5, 2.5]))
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 150)

                    if let stats = aggregated.stats {
                        TrendStatsStrip(
                            averageText: "\(Int(stats.average.rounded())) \(cardiacMetric.unit)",
                            maxText: "\(Int(stats.maxValue.rounded()))",
                            minText: "\(Int(stats.minValue.rounded()))",
                            coverageText: "\(stats.validDays)/\(stats.totalDays)天",
                            tint: FGTheme.cardiacRose
                        )
                    }
                }

                Divider().opacity(0.6)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("本人自觉压力（独立分轨，不与 HRV 混算）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(pressureEntries.count) 条")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }

                    if pressureEntries.isEmpty {
                        Text("这段时间暂无自觉压力自评。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Chart(pressureEntries) { entry in
                            PointMark(
                                x: .value("日期", entry.occurredAt),
                                y: .value("档位", entry.feeling.descriptor.title)
                            )
                            .foregroundStyle(FGTheme.color(for: entry.feeling))
                            .symbolSize(52)
                        }
                        .chartXScale(domain: chartDomain)
                        .chartYScale(domain: ["较低", "一般", "偏高"])
                        .chartYAxis {
                            AxisMarks(position: .trailing)
                        }
                        .frame(height: 76)
                    }
                }

                if let activeBucket {
                    let detail = granularity == .day
                        ? "\(Int(activeBucket.value.rounded())) \(cardiacMetric.unit) · 查看当日记录"
                        : "均值 \(Int(activeBucket.value.rounded()))（\(Int(activeBucket.minValue.rounded()))–\(Int(activeBucket.maxValue.rounded()))）\(cardiacMetric.unit)"
                    TrendInspectFooter(
                        label: bucketRangeLabel(activeBucket, granularity: granularity),
                        detail: detail,
                        onOpen: { openDay(activeBucket.end) }
                    )
                }
            }
        }
        .sensoryFeedback(.selection, trigger: activeBucket?.id)
        .onChange(of: cardiacMetric) { _, _ in inspectedDate = nil }
        .onChange(of: granularity) { _, _ in inspectedDate = nil }
    }

    private func bucketSegments(_ buckets: [TrendBucket]) -> [(key: Date, points: [TrendBucket])] {
        var segments: [(key: Date, points: [TrendBucket])] = []
        for item in buckets {
            if let last = segments.last?.points.last {
                let gap = calendar.dateComponents([.day], from: last.start, to: item.start).day ?? 99
                if gap <= 1 {
                    segments[segments.count - 1].points.append(item)
                    continue
                }
            }
            segments.append((key: item.start, points: [item]))
        }
        return segments
    }
}

private struct ActivityStepsChartCard: View {
    let days: [Date]
    let granularity: TrendGranularity
    let chartDomain: ClosedRange<Date>
    let data: ReviewData
    let calendar: Calendar
    let openDay: (Date) -> Void

    @State private var inspectedDate: Date?

    private var chartUnit: Calendar.Component {
        switch granularity {
        case .day: return .day
        case .week: return .weekOfYear
        case .month: return .month
        }
    }

    var body: some View {
        let aggregated = TrendAggregation.metricSeries(
            metric: .steps,
            days: days,
            granularity: granularity,
            readings: data.dayIndex.readings(for: .steps),
            calendar: calendar
        )
        let activeBucket = inspectedDate.flatMap { nearestBucket(to: $0, in: aggregated.buckets) }
        let displaySteps = activeBucket?.value ?? aggregated.stats?.average

        return FGCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("每日步数（未佩戴留空不归零）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    SemanticBadge(text: granularity.label, tint: FGTheme.feelingGreen, isEmphasized: granularity != .day)
                }

                if let steps = displaySteps {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Int(steps.rounded()).formatted())
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(activeBucket == nil ? "步 / 有效日均" : "步")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("暂无步数记录")
                        .font(.headline)
                        .foregroundStyle(.tertiary)
                }

                if aggregated.buckets.isEmpty {
                    TrendEmptyHint("这段时间暂无可读步数样本。")
                } else {
                    Chart(aggregated.buckets) { bucket in
                        BarMark(
                            x: .value("日期", bucket.start, unit: chartUnit),
                            y: .value("步数", bucket.value)
                        )
                        .foregroundStyle(FGTheme.feelingGreen.gradient)
                        .cornerRadius(granularity == .day ? 4 : 6)
                    }
                    .chartXScale(domain: chartDomain)
                    .chartXSelection(value: $inspectedDate)
                    .chartYAxis {
                        AxisMarks(position: .trailing) { _ in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2.5, 2.5]))
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 170)

                    if let stats = aggregated.stats {
                        TrendStatsStrip(
                            averageText: "\(Int(stats.average.rounded()).formatted())",
                            maxText: "\(Int(stats.maxValue.rounded()).formatted())",
                            minText: "\(Int(stats.minValue.rounded()).formatted())",
                            coverageText: "\(stats.validDays)/\(stats.totalDays)天",
                            tint: FGTheme.feelingGreen
                        )
                    }

                    if let activeBucket {
                        let detail = granularity == .day
                            ? "\(Int(activeBucket.value.rounded()).formatted()) 步"
                            : "日均 \(Int(activeBucket.value.rounded()).formatted()) 步 · 有效 \(activeBucket.validDays) 天"
                        TrendInspectFooter(
                            label: bucketRangeLabel(activeBucket, granularity: granularity),
                            detail: detail,
                            onOpen: { openDay(activeBucket.end) }
                        )
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: activeBucket?.id)
        .onChange(of: granularity) { _, _ in inspectedDate = nil }
    }
}

// MARK: - 趋势图表共用轻量组件

private struct TrendStatsStrip: View {
    let averageText: String
    let maxText: String
    let minText: String
    let coverageText: String
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            statCell(title: "均值", value: averageText, emphasized: true)
            statCell(title: "最高", value: maxText)
            statCell(title: "最低", value: minText)
            statCell(title: "覆盖", value: coverageText)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(FGTheme.surfaceSubtle))
    }

    private func statCell(title: String, value: String, emphasized: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(emphasized ? tint : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct TrendInspectFooter: View {
    let label: String
    let detail: String
    let onOpen: () -> Void

    var body: some View {
        HStack {
            Text("\(label) · \(detail)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer()
            Button("看当日 ›", action: onOpen)
                .font(.caption.weight(.semibold))
                .foregroundStyle(FGTheme.brand)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(FGTheme.surfaceSubtle))
    }
}

private struct TrendEmptyHint: View {
    let message: String
    init(_ message: String) { self.message = message }

    var body: some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .center)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(FGTheme.surfaceSubtle))
    }
}

private func nearestBucket(to date: Date, in buckets: [TrendBucket]) -> TrendBucket? {
    buckets.min { lhs, rhs in
        let lMid = lhs.start.addingTimeInterval(lhs.end.timeIntervalSince(lhs.start) / 2)
        let rMid = rhs.start.addingTimeInterval(rhs.end.timeIntervalSince(rhs.start) / 2)
        return abs(lMid.timeIntervalSince(date)) < abs(rMid.timeIntervalSince(date))
    }
}

private func bucketRangeLabel(_ bucket: TrendBucket, granularity: TrendGranularity) -> String {
    switch granularity {
    case .day:
        return bucket.start.formatted(.dateTime.month().day().weekday())
    case .week:
        return "\(bucket.start.formatted(.dateTime.month().day()))–\(bucket.end.formatted(.dateTime.month().day()))"
    case .month:
        return bucket.start.formatted(.dateTime.year().month())
    }
}
#endif
