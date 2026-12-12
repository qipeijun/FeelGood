import SwiftUI
import WatchKit
import FeelingJournal

@main
struct FeelGoodWatchApp: App {
    @State private var link: WatchLink

    init() {
        let directory = URL.applicationSupportDirectory.appending(path: "FeelGood")
        _link = State(initialValue: WatchLink(directory: directory, journal: FeelingJournal(
            fileURL: directory.appending(path: "feelings.json")
        )))
    }

    var body: some Scene {
        WindowGroup {
            WatchReview(link: link)
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
    }
}

/// watchOS 10+ 四页纵向体验（兼容 S5 40mm 与 S10 46mm）：
/// 1) 日间压力 2) 此刻快记 3) 放松与测压 4) 全天睡眠。
private struct WatchReview: View {
    let link: WatchLink

    @Environment(\.calendar) private var calendar
    @Environment(\.scenePhase) private var scenePhase

    @State private var kind: FeelingKind = .pressure
    @State private var highlighted: Feeling?
    @State private var lastSaved: Feeling?
    @State private var lastSavedAt: Date?
    @State private var lastPressure: Feeling?
    @State private var lastPressureAt: Date?
    @State private var activeSheet: WatchModal?
    @State private var handledPromptIDs: Set<UUID> = []
    @State private var unsavedStress = StressWriteQueue()
    private var stressQueueError: Bool { !unsavedStress.commands.isEmpty }

    private let brandTeal = Color(red: 0.176, green: 0.831, blue: 0.749)

    private enum WatchModal: Identifiable {
        case breathing
        case ripple
        case measurement
        case prompt(WatchStressSnapshot.Prompt)

        var id: String {
            switch self {
            case .breathing: "breathing"
            case .ripple: "ripple"
            case .measurement: "measurement"
            case .prompt(let p): "prompt-\(p.id.uuidString)"
            }
        }
    }

    private var options: [Feeling] {
        Feeling.allCases.filter { $0.descriptor.kind == kind }
    }

    private var totalPendingCount: Int {
        link.pendingCount + link.stress.pending.count
    }

    var body: some View {
        TabView {
            daytimeStressPage
            quickLogPage
            relaxationHubPage
            sleepSummaryPage
        }
        .tabViewStyle(.verticalPage)
        .sheet(item: $activeSheet) { modal in
            switch modal {
            case .breathing:
                WatchBreathingSheet(
                    brandTeal: brandTeal,
                    onRecord: { item in enqueueStressCommand(.relaxation(item)) },
                    onRemeasure: { switchWatchSheet(to: .measurement) }
                )
            case .ripple:
                WatchRippleSheet(
                    brandTeal: brandTeal,
                    onRecord: { item in enqueueStressCommand(.relaxation(item)) },
                    onRemeasure: { switchWatchSheet(to: .measurement) }
                )
            case .measurement:
                WatchMeasurementSheet(brandTeal: brandTeal, supported: false) {
                    switchWatchSheet(to: .breathing)
                }
            case .prompt(let prompt):
                WatchCalibrationPromptSheet(
                    link: link,
                    prompt: prompt,
                    onDelivered: { deliveredAt in
                        handledPromptIDs.insert(prompt.id)
                        enqueueStressCommand(.delivered(prompt.id, deliveredAt))
                    },
                    onSubmit: { deliveredAt, feeling in
                        handledPromptIDs.insert(prompt.id)
                        enqueueStressCommand(.reply(prompt.id, delivered: deliveredAt, at: Date(), value: feeling))
                    }
                )
            }
        }
        .task { link.activate() }
        .task(id: lastSavedAt) {
            guard highlighted != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.2)) {
                    highlighted = nil
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { retrySync() }
        }
    }

    // MARK: - 第 1 页：日间压力（抬腕 1 秒识别状态、时刻、本人自觉与放松/测压快捷入口）

    private var daytimeStressPage: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let now = context.date
            let summary = StressSummaryPresentation.build(
                snapshot: link.stress.snapshot,
                now: now,
                calendar: calendar
            )
            let duePrompt = activeDuePrompt(at: now)
            let accent = badgeColor(for: summary.badge)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 5) {
                        Image(systemName: summary.badge.symbolName)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(accent)
                        Text(summary.isHistorical ? "历史记录" : "日间压力")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(accent)
                        Spacer()
                        if let measured = summary.measuredAt {
                            Text(summary.isHistorical
                                 ? "旧 \(measured.formatted(.dateTime.hour().minute()))"
                                 : measured.formatted(.dateTime.hour().minute()))
                                .font(.caption2.weight(.medium))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }

                    Text(summary.badge.title)
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)

                    // 独立本人自觉压力同步行（绝不覆盖生理估算）
                    HStack(spacing: 5) {
                        Circle()
                            .fill(lastPressure.map(dotColor(for:)) ?? Color.secondary.opacity(0.45))
                            .frame(width: 6, height: 6)
                        if let p = lastPressure, let time = lastPressureAt {
                            Text("自觉 \(p.descriptor.title) · \(time.formatted(.dateTime.hour().minute()))")
                                .font(.caption2)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        } else {
                            Text("下滑可 1 秒记录自觉压力")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                    }

                    if let prompt = duePrompt {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            activeSheet = .prompt(prompt)
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "questionmark.circle.fill")
                                    .font(.caption.weight(.semibold))
                                Text("记录此刻感受（校准）")
                                    .font(.caption2.weight(.semibold))
                                    .lineLimit(1)
                                Spacer()
                            }
                            .foregroundStyle(.black)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(brandTeal))
                        }
                        .buttonStyle(.plain)
                    }

                    // 底部并排快捷按钮：兼容 S5 40mm 零折行
                    HStack(spacing: 6) {
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            activeSheet = .breathing
                        } label: {
                            Label("放松", systemImage: "wind")
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .foregroundStyle(.black)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(brandTeal))
                        }
                        .buttonStyle(.plain)

                        Button {
                            WKInterfaceDevice.current().play(.click)
                            activeSheet = .measurement
                        } label: {
                            Label("测压", systemImage: "waveform.path.ecg")
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                                .frame(maxWidth: .infinity, minHeight: 36)
                                .foregroundStyle(.white)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.16)))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, 4)
                .padding(.top, 2)
            }
            .containerBackground(accent.opacity(0.16).gradient, for: .tabView)
        }
    }

    // MARK: - 第 2 页：此刻快记（保留原有三维快记与离线确认同步）

    private var quickLogPage: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach([FeelingKind.pressure, .mood, .energy]) { item in
                        let selected = kind == item
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            kind = item
                        } label: {
                            Text(shortKindTitle(item))
                                .font(.caption2.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .foregroundStyle(selected ? Color.black : Color.secondary)
                                .background(
                                    Capsule()
                                        .fill(selected ? brandTeal : Color.white.opacity(0.12))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(spacing: 6) {
                    ForEach(options) { value in
                        let isRecent = highlighted == value
                        Button {
                            record(value)
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(dotColor(for: value))
                                    .frame(width: 8, height: 8)
                                Text(value.descriptor.title)
                                    .font(.headline)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: isRecent ? "checkmark" : "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(isRecent ? Color.black : Color.secondary)
                            }
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(isRecent ? Color.black : Color.white)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(isRecent ? Color.white : Color.white.opacity(0.14))
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(kind.title) \(value.descriptor.title)")
                    }
                }

                syncStatusFooter
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
        }
        .containerBackground(brandTeal.opacity(0.14).gradient, for: .tabView)
    }

    @ViewBuilder
    private var syncStatusFooter: some View {
        if totalPendingCount > 0 || link.lastError || stressQueueError {
            VStack(spacing: 6) {
                Text((link.lastError || stressQueueError) ? "同步或保存受阻，请点重试" : "\(totalPendingCount) 条待同步")
                    .font(.caption2)
                    .foregroundStyle(.yellow)
                    .multilineTextAlignment(.center)
                Button("重试同步") {
                    WKInterfaceDevice.current().play(.click)
                    retrySync()
                }
                .font(.caption2.weight(.semibold))
                .tint(brandTeal)
            }
            .padding(.top, 2)
        } else if let saved = lastSaved, let time = lastSavedAt {
            Text("已保存 \(saved.descriptor.title) · \(time.formatted(.dateTime.hour().minute()))")
                .font(.caption2)
                .foregroundStyle(brandTeal)
                .lineLimit(1)
                .padding(.top, 2)
        }
    }

    // MARK: - 第 3 页：放松与测压独立入口

    private var relaxationHubPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Label("放松与测压", systemImage: "wind")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(brandTeal)

                watchActionRow(title: "1 分钟呼吸", subtitle: "4-2-6 节奏 · 触感引导", icon: "wind", emphasized: true) {
                    activeSheet = .breathing
                }
                watchActionRow(title: "静息波纹", subtitle: "轻触放空 · 随时退出", icon: "water.waves", emphasized: false) {
                    activeSheet = .ripple
                }
                watchActionRow(title: "主动测压", subtitle: "查看设备采集支持状态", icon: "waveform.path.ecg", emphasized: false) {
                    activeSheet = .measurement
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
        }
        .containerBackground(brandTeal.opacity(0.12).gradient, for: .tabView)
    }

    private func watchActionRow(
        title: String,
        subtitle: String,
        icon: String,
        emphasized: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button {
            WKInterfaceDevice.current().play(.click)
            action()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(emphasized ? Color.black : brandTeal)
                    .frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(emphasized ? Color.black : Color.white)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 10))
                        .foregroundStyle(emphasized ? Color.black.opacity(0.75) : Color.secondary)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(emphasized ? brandTeal : Color.white.opacity(0.14))
            )
        }
        .buttonStyle(.plain)
    }

    // MARK: - 第 4 页：全天睡眠（保留原能力，无睡眠时明确不阻断日间功能）

    private var sleepSummaryPage: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("全天睡眠", systemImage: "moon.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(brandTeal)
                Spacer()
            }

            if let summary = link.summary {
                Text(summary.day, format: .dateTime.month().day().weekday())
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let parts = DurationFormat.components(summary.total) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        if parts.hours > 0 {
                            Text("\(parts.hours)")
                                .font(.system(size: 30, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Text("小时")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text("\(parts.minutes)")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("分")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                } else {
                    Text("暂无昨夜睡眠")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    Text("不影响日间压力记录、快记与放松。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                Text("同步于 \(summary.sentAt.formatted(.dateTime.month().day().hour().minute()))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Spacer()
                Text("暂无睡眠记录")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text("未夜间佩戴不影响日间快记与放松；打开 iPhone 端可同步睡眠。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .containerBackground(Color.blue.opacity(0.16).gradient, for: .tabView)
    }

    // MARK: - 辅助方法

    private func enqueueStressCommand(_ payload: StressCommand.Payload) {
        unsavedStress.append(.init(payload))
        retrySync()
    }

    private func retrySync() {
        do {
            try unsavedStress.flush { try link.queueStress($0) }
        } catch {
            // 原命令仍在内存中，保留重试入口。
            Diagnostics.failure("手表压力事件保存失败", batch: UUID(), error: error)
            return
        }
        link.retry()
    }

    private func switchWatchSheet(to next: WatchModal) {
        activeSheet = nil
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(320))
            activeSheet = next
        }
    }

    private func record(_ value: Feeling) {
        WKInterfaceDevice.current().play(.success)
        let now = Date()
        link.queue(value)
        withAnimation(.easeOut(duration: 0.16)) {
            highlighted = value
        }
        lastSaved = value
        lastSavedAt = now
        if value.descriptor.kind == .pressure {
            lastPressure = value
            lastPressureAt = now
        }
    }

    private func pendingRepliedPromptIDs() -> Set<UUID> {
        var ids = handledPromptIDs
        for cmd in link.stress.pending + unsavedStress.commands {
            switch cmd.payload {
            case .reply(let id, _, _, _), .delivered(let id, _): ids.insert(id)
            case .relaxation: break
            }
        }
        return ids
    }

    private func activeDuePrompt(at now: Date) -> WatchStressSnapshot.Prompt? {
        guard let prompts = link.stress.snapshot?.prompts else { return nil }
        let replied = pendingRepliedPromptIDs()
        return prompts.first { prompt in
            prompt.deliveredAt == nil && !replied.contains(prompt.id) && prompt.date <= now && now < prompt.expires
        }
    }

    private func shortKindTitle(_ item: FeelingKind) -> String {
        switch item {
        case .pressure: "压力"
        case .mood: "心情"
        case .energy: "精力"
        }
    }

    private func badgeColor(for badge: StressBadgeKind) -> Color {
        switch badge {
        case .tier(.relaxed): Color(red: 0.322, green: 0.780, blue: 0.573)
        case .tier(.steady): brandTeal
        case .tier(.elevated): Color(red: 0.918, green: 0.706, blue: 0.294)
        case .tier(.veryHigh): Color(red: 0.933, green: 0.518, blue: 0.365)
        case .validating, .accumulating, .unsuitable, .historical, .empty:
            Color(red: 0.588, green: 0.639, blue: 0.690)
        }
    }

    private func dotColor(for feeling: Feeling) -> Color {
        switch feeling {
        case .pressureHigh, .veryLowMood, .tired: Color(red: 0.984, green: 0.573, blue: 0.235)
        case .pressureMid, .lowMood: Color(red: 0.984, green: 0.749, blue: 0.141)
        case .calm, .energyMid: Color(red: 0.580, green: 0.639, blue: 0.722)
        case .pressureLow, .happy: Color(red: 0.290, green: 0.871, blue: 0.502)
        case .veryHappy, .energetic: brandTeal
        }
    }
}

// MARK: - Watch 1 分钟呼吸引导（完整 60 秒 + 触感节奏 + 中途退出与完成严格区分）

private struct WatchBreathingSheet: View {
    let brandTeal: Color
    let onRecord: (Relaxation) -> Void
    let onRemeasure: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var sessionID = UUID()
    @State private var startedAt = Date()
    @State private var finishedAt = Date()
    @State private var elapsedSeconds = 0
    @State private var stage: Stage = .running
    @State private var lastPhase: BreathingSessionState.Phase = .inhale

    private enum Stage: Equatable {
        case running
        case aborted(Int)
        case completed
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 8) {
                switch stage {
                case .running:
                    let snap = BreathingSessionState.progress(elapsedSeconds: elapsedSeconds)
                    Text("第 \(snap.cycle)/5 轮 · \(snap.remainingTotalSeconds)s")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    if reduceMotion {
                        Text(snap.phase.title)
                            .font(.headline)
                            .foregroundStyle(brandTeal)
                        ProgressView(value: snap.progress)
                            .tint(brandTeal)
                    } else {
                        ZStack {
                            Circle()
                                .fill(brandTeal.opacity(0.22))
                                .frame(width: 74, height: 74)
                                .scaleEffect(snap.ringScale)
                                .animation(.easeInOut(duration: 0.85), value: snap.ringScale)
                            VStack(spacing: 1) {
                                Text(snap.phase.title)
                                    .font(.caption2.weight(.semibold))
                                Text("\(snap.phaseRemainingSeconds)s")
                                    .font(.headline.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(brandTeal)
                            }
                        }
                        .frame(height: 82)
                    }

                    Text(snap.phase.hapticHint)
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Button("退出") {
                        abort()
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)

                case .aborted(let seconds):
                    Text("已中途退出")
                        .font(.headline)
                    Text("已练习 \(max(1, seconds)) 秒，不计入完整练习。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("返回") { dismiss() }
                        .tint(brandTeal)

                case .completed:
                    ScrollView {
                        VStack(spacing: 6) {
                            Text("已完成 1 分钟呼吸")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(brandTeal)
                            ForEach([Relaxation.Feedback.lighter, .same, .tenser], id: \.self) { option in
                                Button(option.userTitle) {
                                    WKInterfaceDevice.current().play(.success)
                                    submit(completed: true, feedback: option)
                                    dismiss()
                                }
                                .font(.caption.weight(.semibold))
                            }
                            Button("复测状态") {
                                onRemeasure()
                            }
                            .font(.caption2.weight(.semibold))
                            .tint(brandTeal)
                            Button("跳过反馈") {
                                dismiss()
                            }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .padding(.horizontal, 6)
            .interactiveDismissDisabled(stage == .running)
            .task(id: stage == .running) {
                guard stage == .running else { return }
                WKInterfaceDevice.current().play(.directionUp)
                while !Task.isCancelled && stage == .running {
                    try? await Task.sleep(for: .milliseconds(500))
                    guard !Task.isCancelled, stage == .running else { break }
                    let realElapsed = max(0, Int(Date().timeIntervalSince(startedAt)))
                    guard realElapsed != elapsedSeconds else { continue }
                    elapsedSeconds = min(realElapsed, BreathingSessionState.totalSeconds)
                    let snap = BreathingSessionState.progress(elapsedSeconds: elapsedSeconds)
                    if snap.isCompleted {
                        WKInterfaceDevice.current().play(.success)
                        finishedAt = Date()
                        stage = .completed
                        submit(completed: true, feedback: nil)
                        break
                    } else if snap.phase != lastPhase {
                        lastPhase = snap.phase
                        switch snap.phase {
                        case .inhale:
                            WKInterfaceDevice.current().play(.directionUp)
                        case .hold:
                            break
                        case .exhale:
                            WKInterfaceDevice.current().play(.directionDown)
                            try? await Task.sleep(for: .milliseconds(160))
                            if !Task.isCancelled && stage == .running {
                                WKInterfaceDevice.current().play(.directionDown)
                            }
                        }
                    }
                }
            }
        }
    }

    private func abort() {
        finishedAt = Date()
        let seconds = max(elapsedSeconds, Int(finishedAt.timeIntervalSince(startedAt)))
        stage = .aborted(seconds)
        submit(completed: false, feedback: nil)
    }

    private func submit(completed: Bool, feedback: Relaxation.Feedback?) {
        let item = BreathingSessionState.makeRelaxation(
            id: sessionID,
            start: startedAt,
            end: finishedAt,
            elapsedSeconds: completed ? BreathingSessionState.totalSeconds : elapsedSeconds,
            feedback: feedback
        )
        onRecord(item)
    }
}

// MARK: - Watch 静息波纹（首批轻量趣味互动）

private struct WatchRippleSheet: View {
    let brandTeal: Color
    let onRecord: (Relaxation) -> Void
    let onRemeasure: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var sessionID = UUID()
    @State private var startedAt = Date()
    @State private var finishedAt = Date()
    @State private var taps = 0
    @State private var completed = false

    private let targetTaps = 5

    var body: some View {
        NavigationStack {
            if completed {
                ScrollView {
                    VStack(spacing: 6) {
                        Text("已完成静息波纹")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(brandTeal)
                        ForEach([Relaxation.Feedback.lighter, .same, .tenser], id: \.self) { option in
                            Button(option.userTitle) {
                                WKInterfaceDevice.current().play(.success)
                                onRecord(Relaxation(id: sessionID, kind: .interaction, start: startedAt, end: max(finishedAt, startedAt.addingTimeInterval(1)), completed: true, feedback: option))
                                dismiss()
                            }
                            .font(.caption.weight(.semibold))
                        }
                        Button("复测状态") {
                            onRemeasure()
                        }
                        .font(.caption2.weight(.semibold))
                        .tint(brandTeal)
                        Button("跳过反馈") { dismiss() }
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                VStack(spacing: 8) {
                    Text("轻触放慢节奏 \(taps)/\(targetTaps)")
                        .font(.caption2)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    Button {
                        WKInterfaceDevice.current().play(.click)
                        taps += 1
                        if taps >= targetTaps {
                            WKInterfaceDevice.current().play(.success)
                            finishedAt = Date()
                            completed = true
                            onRecord(Relaxation(id: sessionID, kind: .interaction, start: startedAt, end: max(finishedAt, startedAt.addingTimeInterval(1)), completed: true, feedback: nil))
                        }
                    } label: {
                        ZStack {
                            Circle()
                                .strokeBorder(brandTeal.opacity(0.65), lineWidth: 2)
                                .frame(width: 72, height: 72)
                            Image(systemName: "water.waves")
                                .font(.title3)
                                .foregroundStyle(brandTeal)
                        }
                    }
                    .buttonStyle(.plain)

                    Button("退出") {
                        let end = Date()
                        onRecord(Relaxation(id: sessionID, kind: .interaction, start: startedAt, end: max(end, startedAt.addingTimeInterval(1)), completed: false, feedback: nil))
                        dismiss()
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                .interactiveDismissDisabled(true)
            }
        }
    }
}

// MARK: - Watch 主动测压（完整 5 态，正式路径传 supported: false）

private struct WatchMeasurementSheet: View {
    let brandTeal: Color
    let supported: Bool
    let onOpenBreathing: () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var measurement: StressMeasurement

    init(brandTeal: Color, supported: Bool, onOpenBreathing: @escaping () -> Void) {
        self.brandTeal = brandTeal
        self.supported = supported
        self.onOpenBreathing = onOpenBreathing
        _measurement = State(initialValue: StressMeasurement(source: "Apple Watch", start: Date(), supported: supported))
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                switch measurement.state {
                case .unsupported:
                    Image(systemName: "applewatch.slash")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text("暂不支持主动测压")
                        .font(.caption.weight(.semibold))
                    Text("设备验证完成前不承诺主动采样，不以旧记录顶替。")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("直接放松") {
                        onOpenBreathing()
                    }
                    .tint(brandTeal)
                    Button("返回") { dismiss() }
                        .font(.caption2)

                case .waiting:
                    ProgressView()
                    Text("等待新有效样本")
                        .font(.caption.weight(.semibold))
                    Text("请保持静止")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("取消测量", role: .destructive) {
                        measurement.cancel()
                    }

                case .success(let windowID):
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(brandTeal)
                    Text("已更新 \(windowID.formatted(.dateTime.hour().minute()))")
                        .font(.caption.weight(.semibold))
                    Button("完成") { dismiss() }

                case .failed:
                    Text("未取得新样本")
                        .font(.caption.weight(.semibold))
                    Text("保留原有历史结果。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Button("直接放松") { onOpenBreathing() }
                        .tint(brandTeal)
                    Button("重试") {
                        measurement = StressMeasurement(source: "Apple Watch", start: Date(), supported: supported)
                    }

                case .cancelled:
                    Text("已取消测量")
                        .font(.caption.weight(.semibold))
                    Button("重新测量") {
                        measurement = StressMeasurement(source: "Apple Watch", start: Date(), supported: supported)
                    }
                    Button("返回") { dismiss() }
                }
            }
            .padding(.horizontal, 6)
        }
    }
}

// MARK: - Watch 校准盲答（绝不提前展示候选档位，退出后即时失效）

private struct WatchCalibrationPromptSheet: View {
    let link: WatchLink
    let prompt: WatchStressSnapshot.Prompt
    let onDelivered: (Date) -> Void
    let onSubmit: (Date, Feeling?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var deliveredAt = Date()
    @State private var didMarkDelivered = false

    private var isStillValid: Bool {
        guard let prompts = link.stress.snapshot?.prompts else { return false }
        let now = Date()
        return prompts.contains { $0.id == prompt.id && now < $0.expires }
    }

    var body: some View {
        ScrollView {
            if !isStillValid {
                VStack(spacing: 8) {
                    Text("邀请已失效")
                        .font(.headline)
                    Text("校准已退出或超过作答时段，不再接受本次答复。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("关闭") { dismiss() }
                }
                .padding(.horizontal, 6)
            } else {
                VStack(spacing: 6) {
                    Text("此刻你的自觉压力？")
                        .font(.caption.weight(.semibold))
                    Text("校准盲答 · 仅记录本人感受")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)

                    ForEach([Feeling.pressureLow, .pressureMid, .pressureHigh], id: \.self) { choice in
                        Button(choice.descriptor.title) {
                            guard isStillValid else { dismiss(); return }
                            WKInterfaceDevice.current().play(.success)
                            onSubmit(deliveredAt, choice)
                            dismiss()
                        }
                        .font(.caption.weight(.semibold))
                    }

                    Button("略过（不追问）") {
                        guard isStillValid else { dismiss(); return }
                        WKInterfaceDevice.current().play(.click)
                        onSubmit(deliveredAt, nil)
                        dismiss()
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 6)
            }
        }
        .onAppear {
            guard !didMarkDelivered, isStillValid else { return }
            didMarkDelivered = true
            deliveredAt = Date()
            onDelivered(deliveredAt)
        }
        .onChange(of: link.stress.snapshot) { _, _ in
            if !isStillValid {
                dismiss()
            }
        }
    }
}
