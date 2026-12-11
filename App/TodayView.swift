#if os(iOS)
import SwiftUI
import Charts
import FeelingJournal

/// 「今天」首页：首屏焦点观察、睡眠头等舱大卡、2 列 Bento 精巧网格与今日时间线入口。
struct TodayView: View {
    let data: ReviewData
    let entries: [FeelingEntry]
    let journalFailed: Bool
    let reloadJournal: () -> Void
    let reloadHealth: () async -> Void
    let authorizeHealth: () async -> Void
    let confirmNap: (Nap) -> Void
    let openDay: (Date) -> Void
    let openTrend: (TrendAxis) -> Void
    let openQuickLog: (FeelingKind) -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var napConfirmTick = 0

    private var today: Date { Date() }

    private var snapshot: TodaySnapshot {
        TodaySnapshot.build(
            today: today,
            sleep: data.sleep(on: today, calendar: calendar),
            health: data.allHealth,
            entries: entries,
            calendar: calendar,
            dayIndex: data.dayIndex,
            sleepIndex: data.sleepIndex
        )
    }

    private var recentWeights: [HealthReading] {
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        guard let start = calendar.date(byAdding: .day, value: -14, to: end) else { return [] }
        return data.dayIndex.readings(for: .weight)
            .filter { $0.date >= start && $0.date < end }
            .sorted { $0.date < $1.date }
    }

    private var recentSteps: [(day: Date, steps: Double?)] {
        let dayStart = calendar.startOfDay(for: today)
        return (0..<7).reversed().compactMap { offset -> (Date, Double?)? in
            guard let day = calendar.date(byAdding: .day, value: -offset, to: dayStart) else { return nil }
            return (day, data.dayIndex.steps(on: day, calendar: calendar))
        }
    }

    private var hasAnyHealthSample: Bool {
        !data.allHealth.sleep.isEmpty || !data.allHealth.readings.isEmpty || !data.allHealth.workouts.isEmpty
    }

    var body: some View {
        let current = snapshot
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(today, format: .dateTime.month().day().weekday(.wide))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)

                statusAlerts
                heroObservationCard(current.observation)
                quickCheckInStrip

                if data.canReadHealth && !hasAnyHealthSample && !data.loading {
                    healthConnectBanner
                }

                if let nap = current.pendingNap {
                    pendingNapBanner(nap)
                }

                sleepHeroCard(current)
                bentoWeightAndActivity(current)
                bentoPressureAndMood(current)
                todayTimelinePreview(current)
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 32)
        }
        .background(FGTheme.canvas.ignoresSafeArea())
        .navigationTitle("今天")
        .navigationBarTitleDisplayMode(.large)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    openQuickLog(.pressure)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 17, weight: .semibold))
                }
                .accessibilityLabel("记录此刻感受")
            }
        }
        .modifier(UpdateToolbar())
        .sensoryFeedback(.success, trigger: napConfirmTick)
        .refreshable { await reloadHealth() }
    }

    @ViewBuilder
    private var statusAlerts: some View {
        if data.loading {
            HStack(spacing: 10) {
                ProgressView()
                Text("正在更新健康记录")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(FGTheme.surface))
        }
        if data.healthFailed {
            alertActionBanner(title: "健康数据暂时无法读取", actionTitle: "重试") {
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
        FGCard(padding: 13, cornerRadius: 18) {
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

    private func heroObservationCard(_ observation: TodayObservation) -> some View {
        let tint: Color = observation.tone == .feelingAlert ? FGTheme.feelingCoral : FGTheme.brand
        return Button {
            if observation.tone == .empty {
                openQuickLog(.pressure)
            } else {
                openDay(today)
            }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(tint)
                            .frame(width: 6, height: 6)
                        Text("今日状态观察")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(tint)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(tint.opacity(0.12)))

                    Spacer()

                    Text(observation.tone == .empty ? "去记录 ›" : "查看当日时间线 ›")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }

                Text(observation.headline)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.leading)

                Text(observation.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)

                Divider()
                    .opacity(0.6)

                HStack {
                    Text(observation.footer)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(observation.tone == .empty ? "3 秒快记" : "回溯依据")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(FGTheme.brand)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                FGTheme.surface,
                                FGTheme.surface,
                                tint.opacity(colorScheme == .dark ? 0.12 : 0.06)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .shadow(
                        color: colorScheme == .dark ? .clear : Color.black.opacity(0.045),
                        radius: 14, x: 0, y: 5
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .strokeBorder(FGTheme.cardStroke, lineWidth: 0.5)
            )
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private var quickCheckInStrip: some View {
        HStack(spacing: 8) {
            Text("此刻状态")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            quickCheckInPill(title: "心情", icon: "face.smiling", tint: FGTheme.feelingGreen, kind: .mood)
            quickCheckInPill(title: "压力", icon: "waveform.path.ecg", tint: FGTheme.feelingCoral, kind: .pressure)
            quickCheckInPill(title: "精力", icon: "bolt.fill", tint: FGTheme.brand, kind: .energy)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(FGTheme.surface)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(FGTheme.cardStroke, lineWidth: 0.5)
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
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(Capsule().fill(tint.opacity(0.11)))
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private var healthConnectBanner: some View {
        FGCard(padding: 14, cornerRadius: 20) {
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                    .frame(width: 36, height: 36)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(FGTheme.brandSoft))

                VStack(alignment: .leading, spacing: 2) {
                    Text("连接苹果健康")
                        .font(.subheadline.weight(.semibold))
                    Text("读取睡眠、体重、活动与心脏指标")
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
                .font(.system(size: 16, weight: .semibold))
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
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(FGTheme.surface))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(FGTheme.feelingAmber.opacity(0.32), lineWidth: 0.8)
        )
    }

    private func sleepHeroCard(_ current: TodaySnapshot) -> some View {
        Button { openTrend(.sleep) } label: {
            FGCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Label("睡眠", systemImage: "moon.fill")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(FGTheme.sleepCore)
                        Spacer()
                        if let summary = current.sleepSummary {
                            Text("\(summary.start.formatted(.dateTime.hour().minute())) – \(summary.end.formatted(.dateTime.hour().minute())) ›")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text("详情 ›")
                                .font(.caption)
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
                    } else {
                        Text("暂无今日睡眠记录，连接苹果健康后自动展示夜间分期与午睡。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func bentoWeightAndActivity(_ current: TodaySnapshot) -> some View {
        HStack(spacing: 11) {
            Button { openTrend(.weight) } label: {
                FGCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("体重", systemImage: "scalemass.fill")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FGTheme.brand)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }

                        if let reading = current.latestWeight {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(reading.value.formatted(.number.precision(.fractionLength(1))))
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                Text("kg")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Spacer(minLength: 2)
                                if let delta = current.weightDeltaFromAverage {
                                    let sign = delta > 0.05 ? "+" : (delta < -0.05 ? "-" : "")
                                    let label = abs(delta) < 0.05 ? "持平" : "\(sign)\(abs(delta).formatted(.number.precision(.fractionLength(1))))"
                                    Text(label)
                                        .font(.caption2.weight(.semibold))
                                        .monospacedDigit()
                                        .foregroundStyle(abs(delta) < 0.05 ? Color.secondary : FGTheme.brand)
                                }
                            }
                            if let avg = current.latestWeightAverage {
                                Text("\(reading.source) · 7日均 \(avg.formatted(.number.precision(.fractionLength(1))))")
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
                                .font(.headline)
                                .foregroundStyle(.tertiary)
                            Text("支持 Keep / 补记")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 4)

                        if recentWeights.count >= 2 {
                            Chart(recentWeights) { item in
                                AreaMark(
                                    x: .value("日期", item.date),
                                    y: .value("体重", item.value)
                                )
                                .foregroundStyle(
                                    LinearGradient(
                                        colors: [FGTheme.brand.opacity(0.22), .clear],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .interpolationMethod(.catmullRom)

                                LineMark(
                                    x: .value("日期", item.date),
                                    y: .value("体重", item.value)
                                )
                                .foregroundStyle(FGTheme.brand)
                                .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                                .interpolationMethod(.catmullRom)
                            }
                            .chartXAxis(.hidden)
                            .chartYAxis(.hidden)
                            .chartYScale(domain: .automatic(includesZero: false))
                            .frame(height: 34)
                            .accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: 118, alignment: .topLeading)
                }
            }
            .buttonStyle(FGPressButtonStyle())

            Button { openTrend(.activity) } label: {
                FGCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("活动", systemImage: "figure.walk")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FGTheme.feelingGreen)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }

                        if let steps = current.todaySteps {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text(Int(steps).formatted())
                                    .font(.system(size: 24, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                    .minimumScaleFactor(0.75)
                                    .lineLimit(1)
                                Text("步")
                                    .font(.caption.weight(.semibold))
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
                                Text("今日累计步数")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                        } else {
                            Text("暂无")
                                .font(.headline)
                                .foregroundStyle(.tertiary)
                            Text("未佩戴留空不归零")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 4)

                        let maxSteps = max(1000, recentSteps.compactMap(\.steps).max() ?? 1000)
                        HStack(alignment: .bottom, spacing: 5) {
                            ForEach(Array(recentSteps.enumerated()), id: \.offset) { index, item in
                                if let value = item.steps {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(FGTheme.feelingGreen.opacity(index == recentSteps.count - 1 ? 1 : 0.45))
                                        .frame(maxWidth: .infinity)
                                        .frame(height: max(5, CGFloat(value / maxSteps) * 30))
                                } else {
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .fill(FGTheme.surfaceSubtle)
                                        .frame(maxWidth: .infinity)
                                        .frame(height: 4)
                                }
                            }
                        }
                        .frame(height: 34, alignment: .bottom)
                        .accessibilityHidden(true)
                    }
                    .frame(minHeight: 118, alignment: .topLeading)
                }
            }
            .buttonStyle(FGPressButtonStyle())
        }
    }

    private func bentoPressureAndMood(_ current: TodaySnapshot) -> some View {
        HStack(spacing: 11) {
            Button {
                if current.latestPressure == nil {
                    openQuickLog(.pressure)
                } else {
                    openTrend(.pressure)
                }
            } label: {
                FGCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(FGTheme.feelingCoral)
                                    .frame(width: 7, height: 7)
                                Text("自觉压力")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(FGTheme.feelingCoral)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }

                        if let entry = current.latestPressure {
                            Text(entry.feeling.descriptor.title)
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                            Text("\(entry.occurredAt.formatted(.dateTime.hour().minute())) · 本人记录")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text("未记录")
                                .font(.headline)
                                .foregroundStyle(.tertiary)
                            Text("轻点记录压力")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 4)

                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("HRV")
                                    .font(.caption2.weight(.medium))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if let hrv = current.latestHRV {
                                    Text("\(Int(hrv.value.rounded())) ms")
                                        .font(.caption.weight(.bold))
                                        .monospacedDigit()
                                        .foregroundStyle(FGTheme.cardiacRose)
                                } else {
                                    Text("—")
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            if let gauge = current.hrvBaselineGauge {
                                BaselineGaugeBar(gauge: gauge, tint: FGTheme.cardiacRose)
                            }
                        }
                        .padding(.horizontal, 9)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(FGTheme.surfaceSubtle))
                    }
                    .frame(minHeight: 118, alignment: .topLeading)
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
                FGCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            HStack(spacing: 5) {
                                Circle()
                                    .fill(FGTheme.feelingGreen)
                                    .frame(width: 7, height: 7)
                                Text("心情")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(FGTheme.feelingGreen)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }

                        if let entry = current.latestMood {
                            Text(entry.feeling.descriptor.title)
                                .font(.system(size: 24, weight: .bold, design: .rounded))
                            Text("\(entry.occurredAt.formatted(.dateTime.hour().minute())) · \(entry.allDay == true ? "全天" : "即时")")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text("未记录")
                                .font(.headline)
                                .foregroundStyle(.tertiary)
                            Text("轻点记录心情")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }

                        Spacer(minLength: 4)

                        HStack(spacing: 6) {
                            ForEach(Array(current.recentMoodStrip.enumerated()), id: \.offset) { idx, feeling in
                                if let feeling {
                                    Circle()
                                        .fill(FGTheme.color(for: feeling))
                                        .frame(width: 12, height: 12)
                                        .overlay {
                                            if idx == current.recentMoodStrip.count - 1 {
                                                Circle()
                                                    .strokeBorder(FGTheme.surface, lineWidth: 1.5)
                                            }
                                        }
                                } else {
                                    Circle()
                                        .strokeBorder(Color.secondary.opacity(0.35), style: StrokeStyle(lineWidth: 1.2, dash: [2, 2]))
                                        .frame(width: 12, height: 12)
                                }
                            }
                        }
                        .frame(height: 24, alignment: .leading)
                        .accessibilityLabel("近六日心情记录序列")
                    }
                    .frame(minHeight: 118, alignment: .topLeading)
                }
            }
            .buttonStyle(FGPressButtonStyle())
        }
    }

    @ViewBuilder
    private func todayTimelinePreview(_ current: TodaySnapshot) -> some View {
        let events = TimelineEvent.buildDay(
            today,
            sleep: current.sleep,
            health: data.allHealth,
            entries: entries,
            calendar: calendar,
            dayIndex: data.dayIndex
        )
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("今日时间线")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("全部记录 ›") { openDay(today) }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(FGTheme.brand)
            }
            .padding(.horizontal, 4)
            .padding(.top, 6)

            if events.isEmpty {
                FGCard(padding: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("今天还没有记录")
                                .font(.subheadline.weight(.semibold))
                            Text("点上方快捷状态或右上角 + 记下此刻感受。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("去记录") { openQuickLog(.pressure) }
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(FGTheme.brand)
                    }
                }
            } else {
                Button { openDay(today) } label: {
                    FGCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(Array(events.prefix(3).enumerated()), id: \.element.id) { idx, event in
                                HStack(alignment: .top, spacing: 10) {
                                    Text(event.occurredAt, format: .dateTime.hour().minute())
                                        .font(.caption.weight(.semibold))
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
                                    Divider().padding(.leading, 56)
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
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("小时")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                Text("\(parts.minutes)")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("分")
                    .font(.subheadline.weight(.semibold))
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
        }
    }

    private func previewTitle(for event: TimelineEvent) -> String {
        switch event.payload {
        case .sleepSummary(let duration, _):
            return "昨夜睡眠 · \(DurationFormat.text(duration))"
        case .nap(let nap):
            return "\(nap.status == .pending ? "疑似午睡" : "午睡") · \(DurationFormat.text(nap.end.timeIntervalSince(nap.start)))"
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
        }
    }
}

/// 首页睡眠卡片内的紧凑水平分期色带。
private struct SleepStageStripBar: View {
    let summary: SleepStageSummary

    var body: some View {
        let total = max(1, summary.end.timeIntervalSince(summary.start))
        VStack(spacing: 6) {
            GeometryReader { proxy in
                let width = proxy.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(FGTheme.surfaceSubtle)
                    ForEach(summary.samples) { sample in
                        let startFrac = max(0, sample.start.timeIntervalSince(summary.start) / total)
                        let spanFrac = max(0.015, sample.end.timeIntervalSince(sample.start) / total)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(FGTheme.color(for: sample.phase))
                            .frame(width: max(3, width * spanFrac), height: 10)
                            .offset(x: width * startFrac)
                    }
                }
            }
            .frame(height: 10)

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
