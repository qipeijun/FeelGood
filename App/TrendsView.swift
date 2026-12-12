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

    var tint: Color {
        switch self {
        case .weight: return FGTheme.brand
        case .sleep: return FGTheme.sleepCore
        case .mood: return FGTheme.feelingGreen
        case .pressure: return FGTheme.cardiacRose
        case .activity: return FGTheme.feelingGreen
        }
    }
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
        case .week: return "周"
        case .month: return "月"
        case .quarter: return "季"
        case .year: return "年"
        }
    }
}

/// 「趋势」一级页：多周期分桶图表 + 轻点锁定与不抢滚横拖 + 固定顶部读数槽 + 全量绘区防越界裁切（ADR-0002）。
struct TrendsView: View {
    @Binding var axis: TrendAxis
    @Binding var window: TrendWindow
    @Binding var anchorDate: Date
    let data: ReviewData
    let entries: [FeelingEntry]
    let stressJournal: StressJournal
    let reloadHealth: () async -> Void
    let openDay: (Date) -> Void
    let openEvidence: (StressAssessment) -> Void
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

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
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
                        data: data,
                        calendar: calendar,
                        openDay: openDay
                    )
                case .mood:
                    moodCalendarCard
                    moodDistributionCard
                case .pressure:
                    StressDayChartCard(
                        selectedDate: $anchorDate,
                        journal: stressJournal,
                        entries: entries,
                        openEvidence: openEvidence,
                        openDay: openDay
                    )
                    CardiacTrendChartCard(
                        cardiacMetric: $cardiacMetric,
                        days: days,
                        granularity: granularity,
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
            .padding(.bottom, 36)
        }
        .background(FGSatinBackdrop())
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
            FGSheetContainer(title: "选择历史日期", detentStyle: .comfortable) {
                FGCard(padding: 10, cornerRadius: 22) {
                    DatePicker("跳转到日期", selection: $anchorDate, in: ...Date(), displayedComponents: .date)
                        .datePickerStyle(.graphical)
                }
            } footer: {
                FGSheetPrimaryButton(title: "打开这一天的时间线") {
                    showDateJump = false
                    openDay(anchorDate)
                }
                FGSheetSecondaryButton(title: "仅切换趋势日期") {
                    showDateJump = false
                }
            }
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

        return FGCard(padding: 16, cornerRadius: 20) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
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

        return FGCard(padding: 18, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 14) {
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
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()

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
                        .monospacedDigit()
                        .foregroundStyle(FGTheme.brand)
                }

                let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 7)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) { label in
                        Text(label)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }

                    ForEach(0..<firstWeekdayOffset, id: \.self) { _ in
                        Color.clear.frame(height: 34)
                    }

                    ForEach(monthDays) { cell in
                        Button { openDay(cell.date) } label: {
                            if let feeling = cell.feeling {
                                Text("\(cell.dayNumber)")
                                    .font(.system(size: 13, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundStyle(feeling == .happy ? FGTheme.onBrand : Color.white)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(Circle().fill(FGTheme.color(for: feeling)))
                            } else {
                                Text("\(cell.dayNumber)")
                                    .font(.system(size: 13, weight: .medium))
                                    .monospacedDigit()
                                    .foregroundStyle(.tertiary)
                                    .frame(maxWidth: .infinity)
                                    .frame(height: 34)
                                    .background(Circle().fill(FGTheme.surfaceSubtle))
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.secondary.opacity(0.28), style: StrokeStyle(lineWidth: 1, dash: [2.5, 2.5]))
                                    )
                            }
                        }
                        .buttonStyle(FGPressButtonStyle())
                        .accessibilityLabel("\(cell.date.formatted(.dateTime.month().day()))，\(cell.feeling?.descriptor.title ?? "未填写")")
                    }
                }

                Divider().opacity(0.45)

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

        return FGCard(padding: 16, cornerRadius: 20) {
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
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        Text("全天 \(allDayDays) 天")
                            .font(.caption)
                            .monospacedDigit()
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

        return FGCard(padding: 16, cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("训练记录")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(workouts.count) 次")
                        .font(.caption2)
                        .monospacedDigit()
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
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        if item.id != workouts.prefix(5).last?.id {
                            Divider().opacity(0.45)
                        }
                    }
                }
            }
        }
    }

    // MARK: - 近期状态分组列表

    private var recentDaysSection: some View {
        let recent = Array(days.suffix(7).reversed())
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("近期状态记录")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("点按查看单日")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 4)
            .padding(.top, 4)

            FGCard(padding: 0, cornerRadius: 22) {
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
                                    .monospacedDigit()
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
                            .padding(.horizontal, 16)
                            .padding(.vertical, 13)
                        }
                        if idx < recent.count - 1 {
                            Divider().opacity(0.45).padding(.leading, 38)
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

// MARK: - 1. 体重趋势卡（零越界面积基线 + 轻点锁定 + 固定顶部槽）

private struct WeightTrendChartCard: View {
    let days: [Date]
    let granularity: TrendGranularity
    let anchorDate: Date
    let data: ReviewData
    let calendar: Calendar
    let addMeasurement: (Date) -> Void
    let openDay: (Date) -> Void

    @State private var lockedBucketID: Date?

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
        let xDomain = lineChartDomain(days: days, granularity: granularity, calendar: calendar)
        let activeBucket = lockedBucketID.flatMap { id in aggregated.buckets.first { $0.id == id } }
        let highlightedReading = activeBucket.flatMap { bucket in
            readings.last { calendar.isDate($0.date, inSameDayAs: bucket.start) }
        } ?? readings.last

        // 显式计算带留白的 Y 轴域，用于 AreaMark yStart 锚定，彻底防止向 0 填充溢出。
        let yBounds: (min: Double, max: Double) = {
            var allValues = readings.map(\.value) + means.map(\.average)
            allValues += aggregated.buckets.flatMap { [$0.minValue, $0.maxValue] }
            let lo = allValues.min() ?? 50
            let hi = allValues.max() ?? 80
            let pad = max(0.5, (hi - lo) * 0.16)
            return (lo - pad, hi + pad)
        }()

        return FGCard(padding: 18, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 12) {
                TrendFixedHeaderRow(
                    defaultSubtitle: granularity == .day ? "体重 · 原始点与分来源 7 日均线" : "体重 · \(granularity.label)与波动范围",
                    granularity: granularity,
                    tint: FGTheme.brand,
                    activeBucket: activeBucket,
                    onOpenDay: { openDay($0.end) },
                    onClear: { lockedBucketID = nil }
                )

                HStack(alignment: .firstTextBaseline) {
                    if let bucket = activeBucket {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(bucket.value.formatted(.number.precision(.fractionLength(1))))
                                .font(.system(size: 30, weight: .semibold))
                                .tracking(-0.7)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                            Text("kg")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            if granularity != .day {
                                Text("\(bucket.minValue.formatted(.number.precision(.fractionLength(1))))–\(bucket.maxValue.formatted(.number.precision(.fractionLength(1))))")
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            } else if let r = highlightedReading {
                                Text("· \(r.source)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        }
                    } else if let current = highlightedReading {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(current.value.formatted(.number.precision(.fractionLength(1))))
                                .font(.system(size: 30, weight: .semibold))
                                .tracking(-0.7)
                                .monospacedDigit()
                                .contentTransition(.numericText())
                            Text("kg")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.secondary)
                            Text("最近")
                                .font(.caption)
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
                .frame(height: 36)

                if readings.isEmpty && means.isEmpty {
                    TrendEmptyHint("连接苹果健康或点补记体重，同来源按当日首次有效称量计算 7 日均线。")
                } else {
                    Chart {
                        if granularity == .day {
                            ForEach(segments, id: \.key) { segment in
                                ForEach(segment.points, id: \.day) { point in
                                    AreaMark(
                                        x: .value("日期", point.day),
                                        yStart: .value("下界", yBounds.min),
                                        yEnd: .value("七日均线", point.average),
                                        series: .value("均线阴影", segment.key)
                                    )
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [FGTheme.brand.opacity(0.14), .clear],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .interpolationMethod(.monotone)

                                    LineMark(
                                        x: .value("日期", point.day),
                                        y: .value("七日均线", point.average),
                                        series: .value("均线", segment.key)
                                    )
                                    .foregroundStyle(by: .value("来源", "\(point.source) · 7日均"))
                                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                    .interpolationMethod(.monotone)
                                }
                            }

                            ForEach(readings) { reading in
                                let isMatch = activeBucket.map { calendar.isDate(reading.date, inSameDayAs: $0.start) } ?? false
                                let dimmed = activeBucket != nil && !isMatch
                                PointMark(
                                    x: .value("日期", reading.date),
                                    y: .value("体重", reading.value)
                                )
                                .foregroundStyle(by: .value("来源", reading.source))
                                .opacity(dimmed ? 0.30 : 1.0)
                                .symbolSize(isMatch ? 72 : 34)
                            }
                        } else {
                            ForEach(aggregated.buckets) { bucket in
                                let isMatch = activeBucket?.id == bucket.id
                                let dimmed = activeBucket != nil && !isMatch
                                if bucket.maxValue > bucket.minValue {
                                    RuleMark(
                                        x: .value("周期", bucket.start),
                                        yStart: .value("最低", bucket.minValue),
                                        yEnd: .value("最高", bucket.maxValue)
                                    )
                                    .foregroundStyle(FGTheme.brand.opacity(dimmed ? 0.14 : 0.30))
                                    .lineStyle(StrokeStyle(lineWidth: 6, lineCap: .round))
                                }

                                LineMark(
                                    x: .value("周期", bucket.start),
                                    y: .value("均值", bucket.value)
                                )
                                .foregroundStyle(FGTheme.brand.opacity(activeBucket == nil ? 0.9 : 0.45))
                                .lineStyle(StrokeStyle(lineWidth: 2.0, lineCap: .round))
                                .interpolationMethod(.monotone)

                                PointMark(
                                    x: .value("周期", bucket.start),
                                    y: .value("均值", bucket.value)
                                )
                                .foregroundStyle(FGTheme.brand)
                                .opacity(dimmed ? 0.32 : 1.0)
                                .symbolSize(isMatch ? 76 : 38)
                            }
                        }

                        if let activeBucket {
                            RuleMark(x: .value("选中", activeBucket.start))
                                .foregroundStyle(FGTheme.brand.opacity(0.45))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        }
                    }
                    .chartXScale(domain: xDomain)
                    .chartYScale(domain: yBounds.min...yBounds.max)
                    .chartPlotStyle { $0.clipped() }
                    .chartOverlay { proxy in
                        ChartScrubOverlay(proxy: proxy, buckets: aggregated.buckets, lockedBucketID: $lockedBucketID)
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing) { _ in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2.5, 2.5]))
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 178)

                    if let stats = aggregated.stats {
                        TrendStatsStrip(
                            averageText: "\(stats.average.formatted(.number.precision(.fractionLength(1)))) kg",
                            maxText: "\(stats.maxValue.formatted(.number.precision(.fractionLength(1))))",
                            minText: "\(stats.minValue.formatted(.number.precision(.fractionLength(1))))",
                            coverageText: "\(stats.validDays)/\(stats.totalDays)天",
                            tint: FGTheme.brand
                        )
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: lockedBucketID)
        .onChange(of: granularity) { _, _ in lockedBucketID = nil }
        .onChange(of: anchorDate) { _, _ in lockedBucketID = nil }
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

// MARK: - 2. 睡眠柱状图（首尾桶域对齐 + 零基比例尺 + 轻点锁定）

private struct SleepTrendChartCard: View {
    let days: [Date]
    let granularity: TrendGranularity
    let data: ReviewData
    let calendar: Calendar
    let openDay: (Date) -> Void

    @State private var lockedBucketID: Date?

    private struct SleepBarSlice: Identifiable {
        let id: String
        let bucketID: Date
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
        let xDomain = barChartDomain(days: days, granularity: granularity, calendar: calendar)
        let slices: [SleepBarSlice] = aggregated.buckets.flatMap { bucket -> [SleepBarSlice] in
            var result: [SleepBarSlice] = []
            if bucket.value > 0 {
                result.append(SleepBarSlice(id: "m-\(bucket.id.timeIntervalSinceReferenceDate)", bucketID: bucket.id, start: bucket.start, hours: bucket.value, category: "夜间主睡眠"))
            }
            if bucket.secondaryValue > 0 {
                result.append(SleepBarSlice(id: "n-\(bucket.id.timeIntervalSinceReferenceDate)", bucketID: bucket.id, start: bucket.start, hours: bucket.secondaryValue, category: "已确认午睡"))
            }
            return result
        }
        let activeBucket = lockedBucketID.flatMap { id in aggregated.buckets.first { $0.id == id } }
        let headerDuration: TimeInterval? = activeBucket.map { ($0.value + $0.secondaryValue) * 3600 }
            ?? aggregated.stats.map { $0.average * 3600 }
        let maxHour = max(8.0, ((aggregated.buckets.map { $0.value + $0.secondaryValue }.max() ?? 8.0) * 1.12).rounded(.up))

        return FGCard(padding: 18, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 12) {
                TrendFixedHeaderRow(
                    defaultSubtitle: "全天睡眠（零基比例尺）",
                    granularity: granularity,
                    tint: FGTheme.sleepCore,
                    activeBucket: activeBucket,
                    onOpenDay: { openDay($0.end) },
                    onClear: { lockedBucketID = nil }
                )

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(DurationFormat.text(headerDuration))
                        .font(.system(size: 30, weight: .semibold))
                        .tracking(-0.7)
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    if let activeBucket {
                        Text(granularity == .day ? "全天总时长" : "日均 · \(activeBucket.validDays) 天")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if aggregated.stats != nil {
                        Text("有效日均")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .frame(height: 36)

                if slices.isEmpty {
                    TrendEmptyHint("这段时间暂无睡眠记录，跨午夜样本按起床日归档。")
                } else {
                    Chart(slices) { item in
                        let dimmed = activeBucket != nil && activeBucket?.id != item.bucketID
                        BarMark(
                            x: .value("日期", item.start, unit: chartUnit),
                            y: .value("小时", item.hours)
                        )
                        .foregroundStyle(by: .value("类型", item.category))
                        .opacity(dimmed ? 0.30 : 1.0)
                        .cornerRadius(granularity == .day ? 4 : 6)
                    }
                    .chartForegroundStyleScale([
                        "夜间主睡眠": FGTheme.sleepCore,
                        "已确认午睡": FGTheme.brand
                    ])
                    .chartXScale(domain: xDomain)
                    .chartYScale(domain: 0...maxHour)
                    .chartPlotStyle { $0.clipped() }
                    .chartOverlay { proxy in
                        ChartScrubOverlay(proxy: proxy, buckets: aggregated.buckets, lockedBucketID: $lockedBucketID)
                    }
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
                    .frame(height: 178)

                    if let stats = aggregated.stats {
                        TrendStatsStrip(
                            averageText: DurationFormat.text(stats.average * 3600),
                            maxText: DurationFormat.text(stats.maxValue * 3600),
                            minText: DurationFormat.text(stats.minValue * 3600),
                            coverageText: "\(stats.validDays)/\(stats.totalDays)天",
                            tint: FGTheme.sleepCore
                        )
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: lockedBucketID)
        .onChange(of: granularity) { _, _ in lockedBucketID = nil }
    }
}

// MARK: - 3. 压力与心脏（严格分轨 + 个人参考带 + 轻点锁定）

private struct CardiacTrendChartCard: View {
    @Binding var cardiacMetric: HealthMetric
    let days: [Date]
    let granularity: TrendGranularity
    let anchorDate: Date
    let data: ReviewData
    let entries: [FeelingEntry]
    let calendar: Calendar
    let openDay: (Date) -> Void

    @State private var lockedBucketID: Date?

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
        let xDomain = lineChartDomain(days: days, granularity: granularity, calendar: calendar)
        let band = CardiacRangeBand.build(metric: cardiacMetric, endingOn: anchorDate, readings: cardiacPool, calendar: calendar)
        let pressureEntries = entries.filter {
            $0.feeling.descriptor.kind == .pressure && validDays.contains(calendar.startOfDay(for: $0.occurredAt))
        }.sorted { $0.occurredAt < $1.occurredAt }
        let activeBucket = lockedBucketID.flatMap { id in aggregated.buckets.first { $0.id == id } }
        let displayValue = activeBucket?.value ?? aggregated.buckets.last?.value

        let yBounds: (min: Double, max: Double) = {
            var vals = aggregated.buckets.flatMap { [$0.minValue, $0.maxValue] }
            if let band { vals += [band.lower, band.upper] }
            let lo = vals.min() ?? 30
            let hi = vals.max() ?? 80
            let pad = max(3.0, (hi - lo) * 0.16)
            return (max(0, lo - pad), hi + pad)
        }()

        return FGCard(padding: 18, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Picker("心脏指标", selection: $cardiacMetric) {
                        Text("HRV · SDNN").tag(HealthMetric.hrv)
                        Text("静息心率").tag(HealthMetric.restingHeartRate)
                    }
                    .pickerStyle(.segmented)
                    .frame(maxWidth: 204)

                    Spacer()

                    if let band {
                        Text("参考 \(Int(band.lower.rounded()))–\(Int(band.upper.rounded()))")
                            .font(.caption2.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.cardiacRose)
                    }
                }

                TrendFixedHeaderRow(
                    defaultSubtitle: "\(cardiacMetric.title) · 个人 28 天参考对照",
                    granularity: granularity,
                    tint: FGTheme.cardiacRose,
                    activeBucket: activeBucket,
                    onOpenDay: { openDay($0.end) },
                    onClear: { lockedBucketID = nil }
                )

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if let value = displayValue {
                        Text(value.formatted(.number.precision(.fractionLength(0...1))))
                            .font(.system(size: 30, weight: .semibold))
                            .tracking(-0.7)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(cardiacMetric.unit)
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                        if let activeBucket, granularity != .day {
                            Text("\(Int(activeBucket.minValue.rounded()))–\(Int(activeBucket.maxValue.rounded()))")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text("暂无样本")
                            .font(.headline)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                }
                .frame(height: 36)

                if aggregated.buckets.isEmpty {
                    TrendEmptyHint("暂无 \(cardiacMetric.title) 样本，个人基线不足时仍保留原始记录与本人自觉压力。")
                } else {
                    Chart {
                        if let band {
                            RectangleMark(
                                xStart: .value("起点", xDomain.lowerBound),
                                xEnd: .value("终点", xDomain.upperBound),
                                yStart: .value("下限", band.lower),
                                yEnd: .value("上限", band.upper)
                            )
                            .foregroundStyle(FGTheme.cardiacRose.opacity(0.10))
                        }

                        if granularity == .day {
                            ForEach(bucketSegments(aggregated.buckets), id: \.key) { segment in
                                ForEach(segment.points) { bucket in
                                    LineMark(
                                        x: .value("日期", bucket.start),
                                        y: .value(cardiacMetric.title, bucket.value),
                                        series: .value("曲线", segment.key)
                                    )
                                    .foregroundStyle(FGTheme.cardiacRose.opacity(activeBucket == nil ? 0.85 : 0.40))
                                    .lineStyle(StrokeStyle(lineWidth: 2.1, lineCap: .round))
                                    .interpolationMethod(.monotone)
                                }
                            }
                        } else {
                            ForEach(aggregated.buckets) { bucket in
                                let dimmed = activeBucket != nil && activeBucket?.id != bucket.id
                                if bucket.maxValue > bucket.minValue {
                                    RuleMark(
                                        x: .value("周期", bucket.start),
                                        yStart: .value("最低", bucket.minValue),
                                        yEnd: .value("最高", bucket.maxValue)
                                    )
                                    .foregroundStyle(FGTheme.cardiacRose.opacity(dimmed ? 0.14 : 0.28))
                                    .lineStyle(StrokeStyle(lineWidth: 6, lineCap: .round))
                                }
                            }
                        }

                        ForEach(aggregated.buckets) { bucket in
                            let isMatch = activeBucket?.id == bucket.id
                            let dimmed = activeBucket != nil && !isMatch
                            PointMark(
                                x: .value("日期", bucket.start),
                                y: .value(cardiacMetric.title, bucket.value)
                            )
                            .foregroundStyle(FGTheme.cardiacRose)
                            .opacity(dimmed ? 0.30 : 1.0)
                            .symbolSize(isMatch ? 74 : 38)
                        }

                        if let activeBucket {
                            RuleMark(x: .value("选中", activeBucket.start))
                                .foregroundStyle(FGTheme.cardiacRose.opacity(0.45))
                                .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
                        }
                    }
                    .chartXScale(domain: xDomain)
                    .chartYScale(domain: yBounds.min...yBounds.max)
                    .chartPlotStyle { $0.clipped() }
                    .chartOverlay { proxy in
                        ChartScrubOverlay(proxy: proxy, buckets: aggregated.buckets, lockedBucketID: $lockedBucketID)
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing) { _ in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2.5, 2.5]))
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 152)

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

                Divider().opacity(0.45)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("本人自觉压力（独立记录，不与 HRV 混算）")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text("\(pressureEntries.count) 条")
                            .font(.caption2)
                            .monospacedDigit()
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
                            .symbolSize(50)
                        }
                        .chartXScale(domain: xDomain)
                        .chartYScale(domain: ["较低", "一般", "偏高"])
                        .chartPlotStyle { $0.clipped() }
                        .chartYAxis {
                            AxisMarks(position: .trailing)
                        }
                        .frame(height: 76)
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: lockedBucketID)
        .onChange(of: cardiacMetric) { _, _ in lockedBucketID = nil }
        .onChange(of: granularity) { _, _ in lockedBucketID = nil }
        .onChange(of: anchorDate) { _, _ in lockedBucketID = nil }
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

// MARK: - 4. 活动步数柱状图（首尾桶域对齐 + 轻点锁定 + 固定顶部槽）

private struct ActivityStepsChartCard: View {
    let days: [Date]
    let granularity: TrendGranularity
    let data: ReviewData
    let calendar: Calendar
    let openDay: (Date) -> Void

    @State private var lockedBucketID: Date?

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
        let xDomain = barChartDomain(days: days, granularity: granularity, calendar: calendar)
        let activeBucket = lockedBucketID.flatMap { id in aggregated.buckets.first { $0.id == id } }
        let displaySteps = activeBucket?.value ?? aggregated.stats?.average
        let maxY = max(2000.0, (aggregated.buckets.map(\.value).max() ?? 5000.0) * 1.12)

        return FGCard(padding: 18, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 12) {
                TrendFixedHeaderRow(
                    defaultSubtitle: "每日步数（未佩戴留空不归零）",
                    granularity: granularity,
                    tint: FGTheme.feelingGreen,
                    activeBucket: activeBucket,
                    onOpenDay: { openDay($0.end) },
                    onClear: { lockedBucketID = nil }
                )

                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    if let steps = displaySteps {
                        Text(Int(steps.rounded()).formatted())
                            .font(.system(size: 30, weight: .semibold))
                            .tracking(-0.7)
                            .monospacedDigit()
                            .contentTransition(.numericText())
                        Text(activeBucket == nil ? "步 / 有效日均" : (granularity == .day ? "步" : "步 / 日均"))
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    } else {
                        Text("暂无步数记录")
                            .font(.headline)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                }
                .frame(height: 36)

                if aggregated.buckets.isEmpty {
                    TrendEmptyHint("这段时间暂无可读步数样本。")
                } else {
                    Chart(aggregated.buckets) { bucket in
                        let dimmed = activeBucket != nil && activeBucket?.id != bucket.id
                        BarMark(
                            x: .value("日期", bucket.start, unit: chartUnit),
                            y: .value("步数", bucket.value)
                        )
                        .foregroundStyle(FGTheme.feelingGreen.gradient)
                        .opacity(dimmed ? 0.30 : 1.0)
                        .cornerRadius(granularity == .day ? 4 : 6)
                    }
                    .chartXScale(domain: xDomain)
                    .chartYScale(domain: 0...maxY)
                    .chartPlotStyle { $0.clipped() }
                    .chartOverlay { proxy in
                        ChartScrubOverlay(proxy: proxy, buckets: aggregated.buckets, lockedBucketID: $lockedBucketID)
                    }
                    .chartYAxis {
                        AxisMarks(position: .trailing) { _ in
                            AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [2.5, 2.5]))
                            AxisValueLabel()
                        }
                    }
                    .frame(height: 172)

                    if let stats = aggregated.stats {
                        TrendStatsStrip(
                            averageText: "\(Int(stats.average.rounded()).formatted())",
                            maxText: "\(Int(stats.maxValue.rounded()).formatted())",
                            minText: "\(Int(stats.minValue.rounded()).formatted())",
                            coverageText: "\(stats.validDays)/\(stats.totalDays)天",
                            tint: FGTheme.feelingGreen
                        )
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: lockedBucketID)
        .onChange(of: granularity) { _, _ in lockedBucketID = nil }
    }
}

// MARK: - 趋势图表共用交互与固定槽组件（ADR-0002）

/// 固定高度顶部读数槽：常态显示维度与粒度，选中后原地切换为日期范围 + 看当日 + 清除（卡片高度零跳动）。
private struct TrendFixedHeaderRow: View {
    let defaultSubtitle: String
    let granularity: TrendGranularity
    let tint: Color
    let activeBucket: TrendBucket?
    let onOpenDay: (TrendBucket) -> Void
    let onClear: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            if let bucket = activeBucket {
                Text(bucketRangeLabel(bucket, granularity: granularity))
                    .font(.caption.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(tint)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Button {
                    onOpenDay(bucket)
                } label: {
                    Text("看当日 ›")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FGTheme.brand)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 3.5)
                        .background(Capsule().fill(FGTheme.brandSoft))
                }
                .buttonStyle(FGPressButtonStyle())

                Button(action: onClear) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.tertiary)
                }
                .accessibilityLabel("恢复周期总览")
            } else {
                Text(defaultSubtitle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 4)
                SemanticBadge(text: granularity.label, tint: tint, isEmphasized: granularity != .day)
            }
        }
        .frame(height: 24)
    }
}

/// 轻点锁定 + 方向门槛横拖选点覆盖层：纵向滑动完全让给 ScrollView，松手保持锁定。
private struct ChartScrubOverlay: View {
    let proxy: ChartProxy
    let buckets: [TrendBucket]
    @Binding var lockedBucketID: Date?

    var body: some View {
        GeometryReader { geometry in
            Color.clear
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            guard let match = resolveBucket(at: value.location, in: geometry) else {
                                lockedBucketID = nil
                                return
                            }
                            lockedBucketID = (lockedBucketID == match.id) ? nil : match.id
                        }
                )
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12)
                        .onChanged { value in
                            // 仅当水平移动明显大于纵向移动时接管拖选，绝不劫持页面纵向滚动。
                            guard abs(value.translation.width) > abs(value.translation.height) * 1.3 else { return }
                            if let match = resolveBucket(at: value.location, in: geometry) {
                                lockedBucketID = match.id
                            }
                        }
                )
        }
    }

    private func resolveBucket(at location: CGPoint, in geometry: GeometryProxy) -> TrendBucket? {
        guard !buckets.isEmpty, let plotFrame = proxy.plotFrame else { return nil }
        let frame = geometry[plotFrame]
        guard frame.width > 0 else { return nil }
        let relX = min(max(0, location.x - frame.origin.x), frame.width)
        guard let date: Date = proxy.value(atX: relX) else { return nil }
        return nearestBucket(to: date, in: buckets)
    }
}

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
        .padding(.horizontal, 11)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(FGTheme.surfaceSubtle))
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

private struct TrendEmptyHint: View {
    let message: String
    init(_ message: String) { self.message = message }

    var body: some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.vertical, 20)
            .frame(maxWidth: .infinity, alignment: .center)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(FGTheme.surfaceSubtle))
    }
}

/// 柱状图 X 轴域：按日/周/月粒度对齐首尾桶完整起止范围，防止首尾宽柱被裁半或溢出。
private func barChartDomain(days: [Date], granularity: TrendGranularity, calendar: Calendar) -> ClosedRange<Date> {
    let first = days.first ?? calendar.startOfDay(for: Date())
    let last = days.last ?? first
    switch granularity {
    case .day:
        let start = calendar.startOfDay(for: first)
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: last)) ?? last
        return start...end
    case .week:
        var weekCal = calendar
        weekCal.firstWeekday = 2
        let start = weekCal.dateInterval(of: .weekOfYear, for: first)?.start ?? calendar.startOfDay(for: first)
        let end = weekCal.dateInterval(of: .weekOfYear, for: last)?.end ?? last
        return start...end
    case .month:
        let start = calendar.dateInterval(of: .month, for: first)?.start ?? calendar.startOfDay(for: first)
        let end = calendar.dateInterval(of: .month, for: last)?.end ?? last
        return start...end
    }
}

/// 线/点/范围图 X 轴域：在首尾各补足半个粒度留白，确保边缘散点与竖条完整留在绘区内。
private func lineChartDomain(days: [Date], granularity: TrendGranularity, calendar: Calendar) -> ClosedRange<Date> {
    let first = calendar.startOfDay(for: days.first ?? Date())
    let last = calendar.startOfDay(for: days.last ?? first)
    let padSeconds: TimeInterval
    switch granularity {
    case .day:
        padSeconds = 12 * 3600
    case .week:
        padSeconds = 4 * 24 * 3600
    case .month:
        padSeconds = 16 * 24 * 3600
    }
    return first.addingTimeInterval(-padSeconds)...last.addingTimeInterval(padSeconds)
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
