#if os(iOS)
import SwiftUI
import FeelingJournal

extension Date {
    var sleepTime: String { formatted(.dateTime.hour().minute()) }
    var sleepDate: String { formatted(.dateTime.month().day().weekday()) }
}

extension DateInterval {
    var sleepRange: String { "\(start.sleepTime) – \(end.sleepTime)" }
}

/// 睡眠概览：在「今天」卡片中为紧凑态，在睡眠详情页为无外框裸排 Hero。
struct SleepOverview: View {
    let night: SleepNight
    let data: ReviewData
    let date: Date
    var compact = false
    @Environment(\.calendar) private var calendar
    @State private var difference: Double?

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 10 : 11) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    FGDurationHero(duration: night.duration, size: compact ? 32 : 40)
                    Spacer(minLength: 8)
                    delta
                }
                VStack(alignment: .leading, spacing: 6) {
                    FGDurationHero(duration: night.duration, size: compact ? 30 : 38)
                    delta
                }
            }

            HStack(spacing: 6) {
                Text(night.interval.sleepRange)
                    .monospacedDigit()
                if let efficiency = night.efficiency {
                    metaDot
                    Text("效率 \(efficiency.formatted(.percent))")
                        .monospacedDigit()
                }
                if !compact, let nap = data.sleep(on: date, calendar: calendar).observedNapDuration {
                    metaDot
                    Text("含午睡全天 \(FGCompactFormat.duration(night.duration + nap))")
                        .monospacedDigit()
                }
            }
            .font(.system(size: compact ? 12.5 : 13.5, weight: .medium))
            .foregroundStyle(FGTheme.inkSecondary)
            .lineLimit(2)

            if compact {
                SleepTrack(night: night, range: night.interval, focus: nil, showLaneGuides: false)
                    .frame(height: 36)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(FGRecess(cornerRadius: 12))
                    .accessibilityHidden(true)
            }

            summaryLine
        }
        .padding(.horizontal, compact ? 0 : 4)
        .padding(.top, compact ? 0 : 2)
        .task(id: SleepRequest(day: calendar.startOfDay(for: date), revision: data.revision)) {
            difference = nil
            let history = SleepHistory(index: data.sleepIndex, calendar: calendar)
            let row = await Task.detached {
                history.compare(date, against: .mean28).rows[.sleep]
            }.value
            guard !Task.isCancelled, let row, row.referenceCount >= 7 else { return }
            difference = row.difference
        }
    }

    private var metaDot: some View {
        Circle()
            .fill(FGTheme.inkTertiary)
            .frame(width: 3, height: 3)
            .accessibilityHidden(true)
    }

    @ViewBuilder private var summaryLine: some View {
        if data.sleepReadFailed {
            HStack(spacing: 5) {
                Image(systemName: "exclamationmark.triangle")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(FGTheme.feelingAmber)
                Text("读取失败，显示上次同步记录")
                    .foregroundStyle(FGTheme.inkSecondary)
            }
            .font(.system(size: 12.5))
        } else if !night.gaps.isEmpty {
            HStack(spacing: 5) {
                Image(systemName: "circle.dashed")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(FGTheme.inkTertiary)
                Text("记录中有 \(DurationFormat.text(night.gaps.reduce(0) { $0 + $1.duration })) 空缺，未计入睡眠")
                    .foregroundStyle(FGTheme.inkSecondary)
            }
            .font(.system(size: 12.5))
        } else if !night.summary.hasDetailedStages {
            Text("已记录睡眠时长，暂无详细分期")
                .font(.system(size: 12.5))
                .foregroundStyle(FGTheme.inkSecondary)
        } else {
            Text("最长连续睡眠 \(DurationFormat.text(night.longestSleep.duration))")
                .font(.system(size: 12.5))
                .foregroundStyle(FGTheme.inkSecondary)
                .monospacedDigit()
        }
    }

    @ViewBuilder private var delta: some View {
        if let difference {
            let minutes = Int((difference / 60).rounded())
            HStack(spacing: 3) {
                if minutes == 0 {
                    Text("与近 28 天持平")
                        .foregroundStyle(FGTheme.inkSecondary)
                } else {
                    Text("较平时")
                        .foregroundStyle(FGTheme.inkTertiary)
                    Text("\(minutes > 0 ? "↑" : "↓") \(abs(minutes)) 分")
                        .fontWeight(.semibold)
                        .foregroundStyle(minutes > 0 ? FGTheme.feelingGreen : FGTheme.inkSecondary)
                }
            }
            .font(.system(size: 12, weight: .medium))
            .monospacedDigit()
            .lineLimit(1)
        }
    }
}

struct SleepRequest: Hashable {
    let day: Date
    let revision: Int
}

struct SleepDetailView: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selected: Date?
    @State private var selectedSpan: DateInterval?
    @State private var sheet: Panel?

    private enum Panel: String, Identifiable {
        case calendar = "睡眠月历" // 按起床日选夜
        case segments = "整晚时段" // 查看分期和空缺
        case sources = "记录来源" // 查看重叠取舍
        case correction = "修正本晚记录" // 仅在本机修改
        case goals = "睡眠目标与日程" // 起床日目标、调休与累计缺口
        case share = "分享睡眠报告" // 筛选隐私信息并预览
        case naps = "午睡管理与补记" // 查看并确认午睡
        var id: Self { self }

        var detentStyle: FGSheetDetentStyle {
            switch self {
            case .calendar: .compact
            default: .comfortable
            }
        }
    }

    private var day: Date { calendar.startOfDay(for: selected ?? date) }
    private var sleep: SleepDay { data.sleep(on: day, calendar: calendar) }
    private var isEditedDay: Bool { data.sleepIndex.editedDays.contains(day) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                dateBar
                statusNotices

                if let night = sleep.night {
                    SleepOverview(night: night, data: data, date: day)
                    SleepNightChart(night: night, data: data, date: day, selected: $selectedSpan) {
                        sheet = .segments
                    }
                    .id(SleepRequest(day: day, revision: data.revision))
                } else if !data.sleepReadFailed && !data.loading && !sourceRows.isEmpty {
                    conflictCard
                } else {
                    empty
                }

                MorningCheckIn(date: day, journal: data.wakingJournal)
                    .id(day)

                if sleep.observedNapDuration != nil || !sleep.naps.isEmpty {
                    napEntryRow
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 32)
        }
        .fgSoftScrollEdges()
        .background(FGSatinBackdrop())
        .tint(FGTheme.brand)
        .navigationTitle("睡眠")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                NavigationLink {
                    SleepComparisonView(date: day, data: data)
                } label: {
                    Text("对比")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(FGTheme.brand)
                }

                Menu {
                    Button { sheet = .segments } label: {
                        Label("整晚时段", systemImage: "list.bullet.rectangle")
                    }
                    Button { sheet = .sources } label: {
                        Label("记录来源", systemImage: "doc.text.magnifyingglass")
                    }
                    Divider()
                    Button { sheet = .correction } label: {
                        Label("修正本晚记录", systemImage: "slider.horizontal.3")
                    }
                    Button { sheet = .naps } label: {
                        Label("午睡管理与补记", systemImage: "sun.haze")
                    }
                    Button { sheet = .goals } label: {
                        Label("睡眠目标与日程", systemImage: "target")
                    }
                    Button { sheet = .share } label: {
                        Label("分享睡眠报告", systemImage: "square.and.arrow.up")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(FGTheme.brand)
                        .accessibilityLabel("更多睡眠信息")
                }
            }
        }
        .refreshable { await data.refresh(around: day, calendar: calendar, force: true) }
        .sensoryFeedback(.selection, trigger: day)
        .onChange(of: SleepRequest(day: day, revision: data.revision)) { selectedSpan = nil }
        .task(id: day) { await data.refresh(around: day, calendar: calendar) }
        .sheet(item: $sheet) { panel in
            switch panel {
            case .correction:
                SleepCorrection(date: day, data: data, selected: selectedSpan)
            case .goals:
                SleepGoals(date: day, data: data)
            default:
                FGSheetContainer(title: panel.rawValue, detentStyle: panel.detentStyle) {
                    panelContent(panel)
                } footer: { EmptyView() }
            }
        }
    }

    // MARK: - 顶部日期导航

    private var dateBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                Button { move(-1) } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                        .frame(width: 44, height: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.90))
                .accessibilityLabel("前一天")

                Spacer(minLength: 4)

                Button { sheet = .calendar } label: {
                    HStack(spacing: 6) {
                        Text(day.sleepDate)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                            .monospacedDigit()
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                    .padding(.horizontal, 12)
                    .frame(minHeight: 42)
                    .contentShape(Capsule())
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.96))
                .accessibilityLabel("选择睡眠日期，当前 \(day.sleepDate)")

                Spacer(minLength: 4)

                let isToday = calendar.isDateInToday(day)
                Button { move(1) } label: {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(isToday ? FGTheme.inkTertiary.opacity(0.45) : FGTheme.brand)
                        .frame(width: 44, height: 42)
                        .contentShape(Rectangle())
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.90))
                .disabled(isToday)
                .accessibilityLabel("后一天")
            }
            .background(Capsule().fill(FGTheme.recessFill))
            .overlay(Capsule().strokeBorder(FGTheme.hairline, lineWidth: 0.5))

            let awayFromEntry = !calendar.isDate(day, inSameDayAs: date)
            let awayFromToday = !calendar.isDateInToday(day)
            if awayFromEntry || awayFromToday {
                HStack(spacing: 8) {
                    if awayFromEntry {
                        Button {
                            withAnimation(reduceMotion ? nil : FGMotion.snappy) { selected = date }
                        } label: {
                            FGGlassPillLabel(text: "回到原进入日", icon: "arrow.uturn.backward", compact: true)
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.96))
                    }
                    if awayFromToday {
                        Button {
                            withAnimation(reduceMotion ? nil : FGMotion.snappy) { selected = Date() }
                        } label: {
                            FGGlassPillLabel(text: "回到昨晚", icon: "moon.stars", compact: true)
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.96))
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: - 条件轻提示条（平时完全隐藏）

    @ViewBuilder private var statusNotices: some View {
        if let change = data.sleepChanges[day] {
            HStack(spacing: 9) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(FGTheme.feelingGreen)
                Text(change.summary)
                    .font(.system(size: 12.5))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(FGRecess(cornerRadius: 14))
        }

        if isEditedDay {
            HStack(spacing: 9) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(FGTheme.feelingGreen)
                Text("已应用本机修正 · 不改写苹果健康")
                    .font(.system(size: 12.5))
                    .foregroundStyle(FGTheme.inkSecondary)
                Spacer(minLength: 6)
                Button {
                    sheet = .correction
                } label: {
                    Text("管理")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(FGTheme.brand)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(FGTheme.pillFill))
                        .overlay(Capsule().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.95))
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(FGRecess(cornerRadius: 14))
        }
    }

    // MARK: - 冲突态与空态

    private var conflictCard: some View {
        FGCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(FGTheme.feelingAmber)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(FGTheme.feelingAmber.opacity(0.14)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("睡眠记录有冲突")
                            .font(.system(size: 15.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                        Text("不同来源对同一时段的判断不一致，暂未计入睡眠。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(FGTheme.inkSecondary)
                    }
                }

                HStack(spacing: 10) {
                    Button { sheet = .correction } label: {
                        Text("修正本晚记录")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(FGTheme.onBrand)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(FGTheme.brand))
                    }
                    .buttonStyle(FGPressButtonStyle(scale: 0.97))

                    Button { sheet = .sources } label: {
                        Text("查看冲突来源")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(FGTheme.brand)
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(FGRecess(cornerRadius: 12))
                    }
                    .buttonStyle(FGPressButtonStyle(scale: 0.97))
                }
            }
        }
    }

    private var empty: some View {
        FGCard(padding: 20) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: data.sleepReadFailed ? "exclamationmark.icloud" : "moon.zzz")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(data.sleepReadFailed ? FGTheme.feelingAmber : FGTheme.inkSecondary)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(FGTheme.recessFill))
                        .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(data.sleepReadFailed ? "睡眠读取失败" : "暂无当晚睡眠记录")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                        Text("请在苹果健康中核对该日期的记录和好状态的睡眠读取权限。")
                            .font(.system(size: 12.5))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if data.loading {
                    HStack(spacing: 10) {
                        ProgressView()
                            .tint(FGTheme.brand)
                        Text("正在读取苹果健康记录…")
                            .font(.system(size: 12.5))
                            .foregroundStyle(FGTheme.inkSecondary)
                    }
                    .padding(.vertical, 6)
                } else {
                    HStack(spacing: 10) {
                        Button {
                            Task {
                                if data.canRequestHealthAccess { await data.authorize(calendar: calendar) }
                                else { await data.refresh(around: day, calendar: calendar, force: true) }
                            }
                        } label: {
                            Text(data.canRequestHealthAccess ? "检查苹果健康权限" : "重新读取")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(data.canReadHealth ? FGTheme.onBrand : FGTheme.inkTertiary)
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(data.canReadHealth ? FGTheme.brand : FGTheme.recessFill)
                                )
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.97))
                        .disabled(!data.canReadHealth)

                        Button { sheet = .correction } label: {
                            Text("手动补记")
                                .font(.system(size: 13.5, weight: .medium))
                                .foregroundStyle(FGTheme.brand)
                                .frame(minWidth: 96, minHeight: 42)
                                .padding(.horizontal, 12)
                                .background(FGRecess(cornerRadius: 12))
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.97))
                    }

                    if let error = data.authorizationError {
                        Text(error)
                            .font(.system(size: 12))
                            .foregroundStyle(FGTheme.feelingCoral)
                    }
                }
            }
        }
    }

    // MARK: - 午睡单行轻入口

    private var hasPendingNap: Bool {
        sleep.naps.contains { $0.status == .pending }
    }

    private var napEntryRow: some View {
        Button { sheet = .naps } label: {
            FGCard(padding: 15) {
                HStack(spacing: 12) {
                    Image(systemName: "sun.haze.fill")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(hasPendingNap ? FGTheme.feelingAmber : FGTheme.inkSecondary)
                        .frame(width: 32, height: 32)
                        .background(Circle().fill(FGTheme.recessFill))
                        .overlay(Circle().strokeBorder(FGTheme.hairline, lineWidth: 0.5))

                    VStack(alignment: .leading, spacing: 2) {
                        Text("日间午睡")
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                        Text(napText)
                            .font(.system(size: 12))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .monospacedDigit()
                    }

                    Spacer(minLength: 6)

                    if hasPendingNap {
                        SemanticBadge(text: "待确认", tint: FGTheme.feelingAmber, isEmphasized: true)
                    }

                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(FGTheme.inkTertiary)
                }
            }
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private func move(_ days: Int) {
        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
            selected = calendar.date(byAdding: .day, value: days, to: day)
        }
    }

    private var sourceRows: [SleepResolution] {
        data.sleepIndex.sourceRows(on: day, calendar: calendar)
    }

    private var napText: String {
        if let duration = sleep.observedNapDuration {
            return "午睡 \(DurationFormat.text(duration)) · 全天 \(DurationFormat.text(sleep.totalDuration))"
        }
        return hasPendingNap ? "检测到白天卧床，点此确认是否睡着" : "查看或管理午睡记录"
    }

    // MARK: - 底部工具 Sheet 内容

    @ViewBuilder private func panelContent(_ panel: Panel) -> some View {
        switch panel {
        case .calendar:
            SleepCalendar(date: day, data: data) {
                selected = $0
                sheet = nil
            }

        case .segments:
            if let night = sleep.night {
                let rows = night.summary.samples.map { DateInterval(start: $0.start, end: $0.end) }
                let spans = (rows + night.gaps).sorted()
                VStack(spacing: 0) {
                    ForEach(Array(spans.enumerated()), id: \.element) { idx, span in
                        let sample = night.summary.samples.first { $0.start == span.start }
                        let isSelected = selectedSpan == span
                        Button {
                            selectedSpan = span
                            sheet = nil
                        } label: {
                            HStack(spacing: 11) {
                                SleepStageSwatch(phase: sample?.phase, isGap: sample == nil, size: 10)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(sample?.phase.sleepLabel ?? "记录空缺")
                                        .font(.system(size: 14, weight: isSelected ? .bold : .semibold))
                                        .foregroundStyle(FGTheme.brand)
                                    Text(span.sleepRange)
                                        .font(.system(size: 12))
                                        .foregroundStyle(FGTheme.inkSecondary)
                                        .monospacedDigit()
                                }
                                Spacer(minLength: 8)
                                Text(DurationFormat.text(span.duration))
                                    .font(.system(size: 13.5, weight: .semibold, design: .rounded))
                                    .foregroundStyle(isSelected ? FGTheme.brand : FGTheme.inkSecondary)
                                    .monospacedDigit()
                                Image(systemName: "scope")
                                    .font(.system(size: 12))
                                    .foregroundStyle(isSelected ? FGTheme.brand : FGTheme.inkTertiary)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)
                            .background(isSelected ? FGTheme.pillFill : Color.clear)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        if idx < spans.count - 1 {
                            Rectangle()
                                .fill(FGTheme.hairline)
                                .frame(height: 0.5)
                                .padding(.leading, 35)
                        }
                    }
                }
                .background(FGRecess(cornerRadius: 16))
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            } else {
                Text("暂无夜间时段")
                    .font(.system(size: 14))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 28)
            }

        case .sources:
            let rows = sourceRows
            if !rows.isEmpty {
                VStack(alignment: .leading, spacing: 14) {
                    VStack(spacing: 0) {
                        ForEach(Array(rows.enumerated()), id: \.element.interval) { idx, row in
                            VStack(alignment: .leading, spacing: 6) {
                                HStack(alignment: .center, spacing: 8) {
                                    Text(row.interval.sleepRange)
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .foregroundStyle(FGTheme.brand)
                                        .monospacedDigit()
                                    Spacer(minLength: 6)
                                    SemanticBadge(
                                        text: row.reason.explanation,
                                        tint: row.reason.badgeTint,
                                        isEmphasized: row.reason == .uncertain || row.reason == .corrected
                                    )
                                }
                                Text(row.records.map { "\($0.source) · \($0.phase.sleepLabel)" }.joined(separator: " / "))
                                    .font(.system(size: 12))
                                    .foregroundStyle(FGTheme.inkSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 12)

                            if idx < rows.count - 1 {
                                Rectangle()
                                    .fill(FGTheme.hairline)
                                    .frame(height: 0.5)
                                    .padding(.leading, 14)
                            }
                        }
                    }
                    .background(FGRecess(cornerRadius: 16))

                    if rows.contains(where: { $0.reason == .uncertain }) {
                        FGSheetPrimaryButton(title: "修正记录或选择首选来源", icon: "slider.horizontal.3") {
                            sheet = .correction
                        }
                    }
                }
            } else {
                Text("暂无主睡眠来源")
                    .font(.system(size: 14))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.vertical, 28)
            }

        case .naps:
            NapAnalysis(date: day, data: data)
        case .goals, .correction:
            EmptyView()
        case .share:
            SleepReportView(date: day, data: data)
        }
    }
}

private extension SleepResolution.Reason {
    var explanation: String {
        switch self {
        case .corrected: "本人修正"
        case .single: "单一来源"
        case .preferred: "优先采用指定来源"
        case .device: "优先采用手表实测分期"
        case .detailed: "采用具体分期"
        case .duplicate: "重叠只计一次"
        case .unstaged: "分期不一致，仅计睡着"
        case .uncertain: "记录冲突，保留未知"
        }
    }

    var badgeTint: Color {
        switch self {
        case .uncertain: FGTheme.feelingAmber
        case .corrected: FGTheme.feelingGreen
        default: FGTheme.inkSecondary
        }
    }
}

extension WakingFeeling {
    var label: String {
        switch self {
        case .refreshed: "精神饱满"
        case .rested: "还不错"
        case .neutral: "一般"
        case .tired: "有点累"
        case .exhausted: "很疲惫"
        }
    }

    /// 映射到全应用统一的 5 态自研矢量微表情（仅用于视觉图标，文案仍使用 WakingFeeling 原标签）。
    var moodGlyph: Feeling {
        switch self {
        case .refreshed: .veryHappy
        case .rested: .happy
        case .neutral: .calm
        case .tired: .lowMood
        case .exhausted: .veryLowMood
        }
    }
}

private extension WakingContext {
    var label: String {
        switch self {
        case .dreams: "多梦"
        case .wokeUp: "半夜醒来"
        case .troubleSleeping: "入睡困难"
        case .troubleWaking: "起床困难"
        case .unwell: "身体不适"
        case .alcohol: "睡前饮酒"
        case .coffee: "睡前咖啡"
        }
    }
}

/// 晨起感受单行轻交互卡：5 枚矢量微表情点选，情境标签按需柔和展开，跳过静默收起。
private struct MorningCheckIn: View {
    let date: Date
    let journal: WakingJournal
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var entry: WakingEntry?
    @State private var editing = false
    @State private var errorText: String?
    @State private var ready = false
    @State private var selectionTick = 0

    var body: some View {
        Group {
            if ready {
                FGCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 12) {
                        if case .answered(let feeling, let tags) = entry {
                            answeredContent(feeling: feeling, tags: tags)
                        } else if editing || (entry == nil && calendar.isDateInToday(date)) {
                            promptContent
                        } else {
                            collapsedEmptyRow
                        }
                    }
                }
                .animation(reduceMotion ? nil : FGMotion.snappy, value: editing)
                .animation(reduceMotion ? nil : FGMotion.snappy, value: entry)
            }
            if let errorText {
                HStack(spacing: 8) {
                    Text(errorText)
                        .font(.system(size: 12.5))
                        .foregroundStyle(FGTheme.feelingAmber)
                    if !ready {
                        Button("重新读取", action: load)
                            .font(.system(size: 12.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                    }
                }
                .padding(.horizontal, 4)
            }
        }
        .sensoryFeedback(.selection, trigger: selectionTick)
        .onAppear(perform: load)
    }

    @ViewBuilder
    private func answeredContent(feeling: WakingFeeling, tags: Set<WakingContext>) -> some View {
        HStack(spacing: 11) {
            FGMoodGlyph(feeling: feeling.moodGlyph)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                Text("晨起 · \(feeling.label)")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                if !editing && !tags.isEmpty {
                    Text(WakingContext.allCases.filter(tags.contains).map(\.label).joined(separator: " · "))
                        .font(.system(size: 12))
                        .foregroundStyle(FGTheme.inkSecondary)
                }
            }

            Spacer(minLength: 8)

            Button {
                withAnimation(reduceMotion ? nil : FGMotion.snappy) { editing.toggle() }
            } label: {
                Text(editing ? "完成" : "修改")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(editing ? FGTheme.onBrand : FGTheme.inkSecondary)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 5.5)
                    .background(Capsule().fill(editing ? FGTheme.brand : FGTheme.recessFill))
                    .overlay(Capsule().strokeBorder(editing ? Color.clear : FGTheme.hairline, lineWidth: 0.5))
            }
            .buttonStyle(FGPressButtonStyle(scale: 0.95))
        }

        if editing {
            choices(selected: feeling, tags: tags)

            Rectangle()
                .fill(FGTheme.hairline)
                .frame(height: 0.5)

            VStack(alignment: .leading, spacing: 9) {
                Text("可选情境")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(FGTheme.inkTertiary)

                LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 7)], alignment: .leading, spacing: 7) {
                    ForEach(WakingContext.allCases, id: \.self) { tag in
                        let active = tags.contains(tag)
                        Button {
                            var updated = tags
                            if !updated.insert(tag).inserted { updated.remove(tag) }
                            selectionTick += 1
                            save(.answered(feeling, updated))
                        } label: {
                            HStack(spacing: 4) {
                                if active {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 10, weight: .bold))
                                }
                                Text(tag.label)
                                    .font(.system(size: 12, weight: active ? .semibold : .medium))
                                    .lineLimit(1)
                            }
                            .foregroundStyle(active ? FGTheme.onBrand : FGTheme.inkSecondary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .frame(maxWidth: .infinity)
                            .background(Capsule().fill(active ? FGTheme.brand : FGTheme.recessFill))
                            .overlay(Capsule().strokeBorder(active ? Color.clear : FGTheme.hairline, lineWidth: 0.5))
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.96))
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                }
            }

            HStack {
                Spacer()
                Button(role: .destructive) {
                    selectionTick += 1
                    save(nil)
                    editing = false
                } label: {
                    Text("删除自评")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(FGTheme.feelingCoral)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var promptContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("醒来感觉怎么样？")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                Spacer()
                Button {
                    save(.skipped)
                    editing = false
                } label: {
                    Text("跳过")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkTertiary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.plain)
            }
            choices(selected: nil, tags: [])
        }
    }

    private var collapsedEmptyRow: some View {
        HStack(spacing: 10) {
            FGMoodGlyph(feeling: .calm, tint: FGTheme.inkTertiary)
                .frame(width: 20, height: 20)
                .accessibilityHidden(true)
            Text("晨起感受")
                .font(.system(size: 14.5, weight: .medium))
                .foregroundStyle(FGTheme.inkSecondary)
            Spacer()
            Button {
                withAnimation(reduceMotion ? nil : FGMotion.snappy) { editing = true }
            } label: {
                Text("补记晨起感受")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(FGTheme.recessFill))
                    .overlay(Capsule().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
            }
            .buttonStyle(FGPressButtonStyle(scale: 0.95))
        }
    }

    private func choices(selected current: WakingFeeling?, tags: Set<WakingContext>) -> some View {
        HStack(spacing: 6) {
            ForEach(WakingFeeling.allCases, id: \.self) { feeling in
                let active = current == feeling
                Button {
                    selectionTick += 1
                    save(.answered(feeling, tags))
                    editing = true
                } label: {
                    VStack(spacing: 5) {
                        FGMoodGlyph(feeling: feeling.moodGlyph, tint: active ? FGTheme.onBrand : nil)
                            .frame(width: 22, height: 22)
                            .accessibilityHidden(true)
                        Text(feeling.label)
                            .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                            .foregroundStyle(active ? FGTheme.onBrand : FGTheme.inkSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                    .padding(.vertical, 4)
                    .padding(.horizontal, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(active ? FGTheme.brand : FGTheme.recessFill)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(active ? Color.clear : FGTheme.hairline, lineWidth: 0.5)
                    )
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.94))
                .accessibilityLabel(feeling.label)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
    }

    private func load() {
        do {
            entry = try journal.entry(on: date)
            ready = true
            errorText = nil
        } catch {
            Diagnostics.failure("晨起记录读取失败", batch: UUID(), error: error)
            errorText = "晨起记录读取失败"
        }
    }

    private func save(_ next: WakingEntry?) {
        do {
            try journal.save(next, on: date)
            entry = next
            errorText = nil
        } catch {
            Diagnostics.failure("晨起记录保存失败", batch: UUID(), error: error)
            errorText = "晨起记录未保存，请重试"
        }
    }
}
#endif
