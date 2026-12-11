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

/// 「趋势」一级页：周期分段切换 + 五维专业 Swift Charts + 圆形情绪月历 + 近期双轨回顾。
struct TrendsView: View {
    @Binding var axis: TrendAxis
    @Binding var window: TrendWindow
    @Binding var anchorDate: Date
    let data: ReviewData
    let entries: [FeelingEntry]
    let reloadHealth: () async -> Void
    let openDay: (Date) -> Void
    let addMeasurement: (Date) -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var inspectedDate: Date?
    @State private var cardiacMetric: HealthMetric = .hrv
    @State private var showDateJump = false
    @State private var selectionTick = 0

    private var inspectedDay: Date? {
        inspectedDate.map { calendar.startOfDay(for: $0) }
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
                    weightTrendCard
                    bodyFatCard
                case .sleep:
                    sleepTrendCard
                case .mood:
                    moodCalendarCard
                    moodDistributionCard
                case .pressure:
                    pressureAndCardiacCard
                case .activity:
                    activityStepsCard
                    recentWorkoutsCard
                }

                recentDaysSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 114)
        }
        .background(FGTheme.canvas.ignoresSafeArea())
        .navigationTitle("趋势")
        .navigationBarTitleDisplayMode(.large)
        .sensoryFeedback(.selection, trigger: inspectedDay)
        .sensoryFeedback(.selection, trigger: selectionTick)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showDateJump = true } label: {
                    Image(systemName: "calendar")
                }
                .accessibilityLabel("按日历选择历史日期")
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
        .onChange(of: axis) { _, _ in inspectedDate = nil }
        .onChange(of: window) { _, _ in inspectedDate = nil }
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

    // MARK: - 1. 体重与体脂

    private var weightTrendCard: some View {
        let validDays = Set(days)
        let readings = data.allHealth.readings.filter {
            $0.metric == .weight && validDays.contains(calendar.startOfDay(for: $0.date))
        }.sorted { $0.date < $1.date }
        let means = data.allHealth.weightAverages(on: days, calendar: calendar)
        let segments = weightSegments(means)
        let coveredDays = Set(readings.map { calendar.startOfDay(for: $0.date) }).count
        let activeDay = inspectedDate.map { calendar.startOfDay(for: $0) }
        let highlightedReading = activeDay.flatMap { day in
            readings.last { calendar.isDate($0.date, inSameDayAs: day) }
        } ?? readings.last

        return FGCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("体重 · 原始点与分来源 7 日均线")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("有效 \(coveredDays)/\(days.count) 天")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FGTheme.brand)
                }

                HStack(alignment: .firstTextBaseline) {
                    if let current = highlightedReading {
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
                    emptyChartHint("连接苹果健康或点右上角补记体重，同来源按当日首次有效称量计算 7 日均线。")
                } else {
                    Chart {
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
                                .accessibilityLabel(point.day.formatted(.dateTime.month().day()))
                                .accessibilityValue("\(point.source) 七日均值 \(point.average.formatted(.number.precision(.fractionLength(1)))) kg，\(point.count)/7 天")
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
                            .accessibilityLabel(reading.date.formatted(.dateTime.month().day()))
                            .accessibilityValue("\(reading.source) \(reading.value.formatted(.number.precision(.fractionLength(1)))) kg")
                        }

                        if let activeDay {
                            RuleMark(x: .value("选中日期", activeDay))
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

                    if let activeDay {
                        inspectFooter(
                            day: activeDay,
                            detail: highlightedReading.map {
                                "\($0.source) · \($0.value.formatted(.number.precision(.fractionLength(1)))) kg"
                            } ?? "当日暂无称重"
                        )
                    }
                }
            }
        }
    }

    private var bodyFatCard: some View {
        let validDays = Set(days)
        let fatReadings = data.allHealth.readings.filter {
            $0.metric == .bodyFat && validDays.contains(calendar.startOfDay(for: $0.date))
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

    // MARK: - 2. 睡眠柱状图（零基比例尺）

    private var sleepTrendCard: some View {
        struct SleepSlice: Identifiable {
            let id: String
            let day: Date
            let hours: Double
            let category: String
        }

        let slices: [SleepSlice] = days.flatMap { day -> [SleepSlice] in
            let snap = data.sleep(on: day, calendar: calendar)
            var result: [SleepSlice] = []
            if let main = snap.mainDuration, main > 0 {
                result.append(SleepSlice(id: "m-\(day.timeIntervalSinceReferenceDate)", day: day, hours: main / 3600, category: "夜间主睡眠"))
            }
            if let nap = snap.observedNapDuration, nap > 0 {
                result.append(SleepSlice(id: "n-\(day.timeIntervalSinceReferenceDate)", day: day, hours: nap / 3600, category: "已确认午睡"))
            }
            return result
        }

        let totals = days.compactMap { data.sleep(on: $0, calendar: calendar).totalDuration }
        let average = totals.isEmpty ? nil : totals.reduce(0, +) / Double(totals.count)
        let activeDay = inspectedDate.map { calendar.startOfDay(for: $0) }

        return FGCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("全天睡眠（零基比例尺）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("有记录 \(totals.count)/\(days.count) 天")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FGTheme.sleepCore)
                }

                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(DurationFormat.text(average))
                        .font(.system(size: 28, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    if average != nil {
                        Text("平均")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                }

                if slices.isEmpty {
                    emptyChartHint("这段时间暂无睡眠记录，跨午夜样本按起床日归档。")
                } else {
                    Chart(slices) { item in
                        BarMark(
                            x: .value("日期", item.day, unit: .day),
                            y: .value("小时", item.hours)
                        )
                        .foregroundStyle(by: .value("类型", item.category))
                        .cornerRadius(4)
                        .accessibilityLabel(item.day.formatted(.dateTime.month().day()))
                        .accessibilityValue("\(item.category) \(DurationFormat.text(item.hours * 3600))")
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

                    if let activeDay {
                        let snap = data.sleep(on: activeDay, calendar: calendar)
                        inspectFooter(day: activeDay, detail: "全天 \(DurationFormat.text(snap.totalDuration))")
                    }
                }
            }
        }
    }

    // MARK: - 3. 情绪圆形月历与分布

    private var moodCalendarCard: some View {
        let monthDays = MoodCalendarDay.buildMonth(containing: anchorDate, entries: entries, calendar: calendar)
        let firstWeekdayOffset: Int = {
            guard let first = monthDays.first?.date else { return 0 }
            let weekday = calendar.component(.weekday, from: first) // 1=Sun, 2=Mon...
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
                                    .background(
                                        Circle()
                                            .fill(FGTheme.surfaceSubtle)
                                    )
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
        let review = PeriodReview(days: days, health: data.allHealth, naps: data.naps, entries: entries, calendar: calendar)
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

    // MARK: - 4. 压力与心脏（严格分轨）

    private var pressureAndCardiacCard: some View {
        let validDays = Set(days)
        let cardiacReadings = data.allHealth.readings.filter {
            $0.metric == cardiacMetric && validDays.contains(calendar.startOfDay(for: $0.date))
        }.sorted { $0.date < $1.date }
        let band = CardiacRangeBand.build(metric: cardiacMetric, endingOn: anchorDate, readings: data.allHealth.readings, calendar: calendar)
        let pressureEntries = entries.filter {
            $0.feeling.descriptor.kind == .pressure && validDays.contains(calendar.startOfDay(for: $0.occurredAt))
        }.sorted { $0.occurredAt < $1.occurredAt }
        let activeDay = inspectedDate.map { calendar.startOfDay(for: $0) }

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

                if let latest = cardiacReadings.last {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(latest.value.formatted(.number.precision(.fractionLength(0...1))))
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text(cardiacMetric.unit)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(latest.source)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if cardiacReadings.isEmpty {
                    emptyChartHint("暂无 \(cardiacMetric.title) 样本，个人基线不足时仍保留原始记录与本人自觉压力。")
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

                        ForEach(cardiacSegments(cardiacReadings), id: \.key) { segment in
                            ForEach(segment.points) { reading in
                                LineMark(
                                    x: .value("日期", reading.date),
                                    y: .value(cardiacMetric.title, reading.value),
                                    series: .value("曲线", segment.key)
                                )
                                .foregroundStyle(FGTheme.cardiacRose.opacity(0.85))
                                .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round))
                                .interpolationMethod(.catmullRom)
                            }
                        }

                        ForEach(cardiacReadings) { reading in
                            let isHighlighted = activeDay.map { calendar.isDate(reading.date, inSameDayAs: $0) } ?? false
                            PointMark(
                                x: .value("日期", reading.date),
                                y: .value(cardiacMetric.title, reading.value)
                            )
                            .foregroundStyle(FGTheme.cardiacRose)
                            .symbolSize(isHighlighted ? 72 : 38)
                            .accessibilityLabel(reading.date.formatted(.dateTime.month().day()))
                            .accessibilityValue("\(reading.value.formatted(.number.precision(.fractionLength(0...1)))) \(cardiacMetric.unit)")
                        }

                        if let activeDay {
                            RuleMark(x: .value("选中日期", activeDay))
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
                            .accessibilityLabel(entry.occurredAt.formatted(.dateTime.month().day().hour().minute()))
                            .accessibilityValue("自觉压力 \(entry.feeling.descriptor.title)")
                        }
                        .chartXScale(domain: chartDomain)
                        .chartYScale(domain: ["较低", "一般", "偏高"])
                        .chartYAxis {
                            AxisMarks(position: .trailing)
                        }
                        .frame(height: 76)
                    }
                }

                if let activeDay {
                    inspectFooter(day: activeDay, detail: "查看当日压力与心脏原始记录")
                }
            }
        }
    }

    // MARK: - 5. 活动与训练

    private var activityStepsCard: some View {
        struct StepBar: Identifiable {
            let day: Date
            let steps: Double
            var id: Date { day }
        }

        let bars: [StepBar] = days.compactMap { day in
            let matches = data.allHealth.readings.filter {
                $0.metric == .steps && calendar.isDate($0.date, inSameDayAs: day)
            }
            guard !matches.isEmpty else { return nil }
            return StepBar(day: day, steps: matches.reduce(0) { $0 + $1.value })
        }
        let average = bars.isEmpty ? nil : bars.reduce(0) { $0 + $1.steps } / Double(bars.count)
        let activeDay = inspectedDate.map { calendar.startOfDay(for: $0) }

        return FGCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("每日步数（未佩戴留空不归零）")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("有效 \(bars.count)/\(days.count) 天")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FGTheme.feelingGreen)
                }

                if let average {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(Int(average.rounded()).formatted())
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("步 / 有效日均")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text("暂无步数记录")
                        .font(.headline)
                        .foregroundStyle(.tertiary)
                }

                if bars.isEmpty {
                    emptyChartHint("这段时间暂无可读步数样本。")
                } else {
                    Chart(bars) { bar in
                        BarMark(
                            x: .value("日期", bar.day, unit: .day),
                            y: .value("步数", bar.steps)
                        )
                        .foregroundStyle(FGTheme.feelingGreen.gradient)
                        .cornerRadius(4)
                        .accessibilityLabel(bar.day.formatted(.dateTime.month().day()))
                        .accessibilityValue("\(Int(bar.steps)) 步")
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

                    if let activeDay {
                        let match = bars.first { calendar.isDate($0.day, inSameDayAs: activeDay) }
                        inspectFooter(
                            day: activeDay,
                            detail: match.map { "\(Int($0.steps).formatted()) 步" } ?? "当日无步数采样"
                        )
                    }
                }
            }
        }
    }

    private var recentWorkoutsCard: some View {
        let validDays = Set(days)
        let workouts = data.allHealth.workouts
            .filter { validDays.contains(calendar.startOfDay(for: $0.start)) }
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

    private func inspectFooter(day: Date, detail: String) -> some View {
        HStack {
            Text("\(day.formatted(.dateTime.month().day().weekday())) · \(detail)")
                .font(.caption.weight(.medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
            Spacer()
            Button("看当日 ›") { openDay(day) }
                .font(.caption.weight(.semibold))
                .foregroundStyle(FGTheme.brand)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(FGTheme.surfaceSubtle))
    }

    private func emptyChartHint(_ message: String) -> some View {
        Text(message)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .center)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(FGTheme.surfaceSubtle))
    }

    private func stepMonth(by delta: Int) {
        guard let next = calendar.date(byAdding: .month, value: delta, to: anchorDate) else { return }
        selectionTick += 1
        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
            anchorDate = min(next, Date())
        }
    }

    /// 心脏指标按连续日分段连线，缺测日期自动断开不错误插值。
    private func cardiacSegments(_ readings: [HealthReading]) -> [(key: String, points: [HealthReading])] {
        var segments: [(key: String, points: [HealthReading])] = []
        for item in readings {
            let itemDay = calendar.startOfDay(for: item.date)
            if let last = segments.last?.points.last {
                let lastDay = calendar.startOfDay(for: last.date)
                let gap = calendar.dateComponents([.day], from: lastDay, to: itemDay).day ?? 99
                if gap <= 1 {
                    segments[segments.count - 1].points.append(item)
                    continue
                }
            }
            segments.append((key: item.id, points: [item]))
        }
        return segments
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
#endif
