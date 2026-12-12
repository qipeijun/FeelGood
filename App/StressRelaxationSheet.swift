#if os(iOS)
import SwiftUI
import FeelingJournal

/// iPhone 放松选择与执行弹层：多层琉璃光环「1 分钟呼吸」与扩散涟漪「静息波纹」（ADR-0003）。
struct StressRelaxationSheet: View {
    let initialKind: Relaxation.Kind
    let onSave: (Relaxation) throws -> Void
    var onRemeasure: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedKind: Relaxation.Kind
    @State private var stage: Stage = .ready
    @State private var sessionID = UUID()
    @State private var startedAt = Date()
    @State private var finishedAt = Date()
    @State private var elapsedSeconds = 0
    @State private var rippleCount = 0
    @State private var rippleTrigger = 0
    @State private var ripples: [RipplePulse] = []
    @State private var selectedFeedback: Relaxation.Feedback?
    @State private var saveFailed = false

    private struct RipplePulse: Identifiable {
        let id = UUID()
        var expanded = false
    }

    private enum Stage: Equatable {
        case ready          // 准备选择或开始
        case active         // 练习进行中（开启防下滑误关）
        case aborted(Int)   // 中途退出（记录已练习秒数，不计入完整完成）
        case completed      // 正常完成（可选反馈或直接跳过）
    }

    init(
        initialKind: Relaxation.Kind = .breathing,
        onSave: @escaping (Relaxation) throws -> Void,
        onRemeasure: (() -> Void)? = nil
    ) {
        self.initialKind = initialKind
        self.onSave = onSave
        self.onRemeasure = onRemeasure
        _selectedKind = State(initialValue: initialKind)
    }

    var body: some View {
        FGSheetContainer(
            title: selectedKind.userTitle,
            detentStyle: .comfortable,
            preventDismiss: stage == .active,
            closeLabel: stage == .active ? "中途退出练习" : "关闭",
            onClose: {
                if stage == .active {
                    abortSession()
                } else {
                    dismiss()
                }
            }
        ) {
            VStack(spacing: 16) {
                if stage == .ready {
                    FGSegmentedControl(
                        items: [Relaxation.Kind.breathing, .interaction],
                        selection: $selectedKind,
                        title: { $0 == .breathing ? "1 分钟呼吸" : "静息波纹" }
                    )
                }

                switch stage {
                case .ready:
                    readyContent
                case .active:
                    activeContent
                case .aborted(let seconds):
                    abortedContent(seconds: seconds)
                case .completed:
                    completedContent
                }
            }
        } footer: {
            footerContent
        }
        .task(id: stage == .active && selectedKind == .breathing) {
            guard stage == .active, selectedKind == .breathing else { return }
            while !Task.isCancelled && elapsedSeconds < BreathingSessionState.totalSeconds {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, stage == .active else { break }
                elapsedSeconds += 1
                if elapsedSeconds >= BreathingSessionState.totalSeconds {
                    completeSession()
                    break
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: rippleTrigger)
        .alert("未能保存放松记录", isPresented: $saveFailed) {
            Button("好", role: .cancel) {}
        } message: {
            Text("本次练习已完成，但本地保存暂时失败，可以重试。")
        }
    }

    @ViewBuilder
    private var footerContent: some View {
        switch stage {
        case .ready:
            FGSheetPrimaryButton(
                title: selectedKind == .breathing ? "开始 1 分钟呼吸" : "开始静息波纹",
                icon: selectedKind == .breathing ? "wind" : "water.waves"
            ) {
                startSession()
            }
        case .active:
            FGSheetSecondaryButton(title: "中途退出练习") {
                abortSession()
            }
        case .aborted:
            FGSheetPrimaryButton(title: "重新开始") {
                startSession()
            }
            FGSheetSecondaryButton(title: "返回") {
                dismiss()
            }
        case .completed:
            FGSheetPrimaryButton(title: selectedFeedback == nil ? "跳过反馈并完成" : "完成") {
                dismiss()
            }
            if let onRemeasure {
                FGSheetSecondaryButton(title: "复测当前状态") {
                    onRemeasure()
                }
            }
        }
    }

    private var readyContent: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(FGTheme.pillFill)
                    .frame(width: 120, height: 120)
                Circle()
                    .strokeBorder(FGTheme.cardMidHighlight, lineWidth: 0.7)
                    .frame(width: 120, height: 120)
                Circle()
                    .strokeBorder(FGTheme.hairline, lineWidth: 0.6)
                    .frame(width: 88, height: 88)
                Image(systemName: selectedKind == .breathing ? "wind" : "water.waves")
                    .font(.system(size: 34, weight: .light))
                    .foregroundStyle(FGTheme.brand)
            }
            .padding(.top, 8)

            VStack(spacing: 8) {
                Text(selectedKind == .breathing ? "吸气 4 秒 · 停顿 2 秒 · 呼气 6 秒" : "轻触水面，跟随波纹放慢节奏")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                    .multilineTextAlignment(.center)
                Text(selectedKind == .breathing
                     ? "共 5 轮约 1 分钟，随时可中途退出；练习期间的生理信号不会误计为日常评估。"
                     : "无需等待提醒，轻触屏幕 6 次完成一次短暂放空，也可随时退出。")
                    .font(.system(size: 12.5))
                    .lineSpacing(3)
                    .foregroundStyle(FGTheme.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 8)
        }
        .padding(.vertical, 24)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .background(FGRecess(cornerRadius: 20))
    }

    @ViewBuilder
    private var activeContent: some View {
        if selectedKind == .breathing {
            let snap = BreathingSessionState.progress(elapsedSeconds: elapsedSeconds)
            VStack(spacing: 18) {
                Text("第 \(snap.cycle) / \(BreathingSessionState.totalCycles) 轮 · 剩余 \(snap.remainingTotalSeconds) 秒")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(FGTheme.inkSecondary)

                if reduceMotion {
                    VStack(spacing: 12) {
                        Text(snap.phase.title)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(FGTheme.brand)
                        ProgressView(value: snap.progress)
                            .tint(FGTheme.brand)
                            .padding(.horizontal, 12)
                        Text("\(snap.phaseRemainingSeconds) 秒")
                            .font(.title3.weight(.semibold))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.brand)
                    }
                    .padding(.vertical, 24)
                } else {
                    let phaseAngle: Double = Double(elapsedSeconds) * 14
                    ZStack {
                        ForEach(0..<3, id: \.self) { layer in
                            let layerScale = snap.ringScale * (0.78 + CGFloat(layer) * 0.14)
                            Circle()
                                .fill(FGTheme.brand.opacity(0.055 - Double(layer) * 0.012))
                                .overlay(
                                    Circle()
                                        .strokeBorder(
                                            LinearGradient(
                                                colors: [FGTheme.cardTopHighlight, FGTheme.hairline],
                                                startPoint: .topLeading,
                                                endPoint: .bottomTrailing
                                            ),
                                            lineWidth: layer == 0 ? 1.4 : 0.8
                                        )
                                )
                                .frame(width: 148, height: 148)
                                .scaleEffect(layerScale)
                                .rotationEffect(.degrees(phaseAngle * (layer.isMultiple(of: 2) ? 1 : -0.7)))
                                .animation(.easeInOut(duration: 1.05), value: snap.ringScale)
                        }

                        VStack(spacing: 4) {
                            Text(snap.phase.title)
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(FGTheme.brand)
                            Text("\(snap.phaseRemainingSeconds)")
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(FGTheme.brand)
                                .contentTransition(.numericText())
                        }
                    }
                    .frame(height: 204)
                }

                Text(snap.phase.hapticHint)
                    .font(.system(size: 12))
                    .foregroundStyle(FGTheme.inkTertiary)
            }
            .padding(.vertical, 22)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(FGRecess(cornerRadius: 20))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(snap.phase.title)，本阶段剩余 \(snap.phaseRemainingSeconds) 秒，总共剩余 \(snap.remainingTotalSeconds) 秒")
        } else {
            let targetTaps = 6
            VStack(spacing: 18) {
                Text("轻触画面放慢节奏（\(rippleCount) / \(targetTaps)）")
                    .font(.system(size: 12, weight: .medium))
                    .monospacedDigit()
                    .foregroundStyle(FGTheme.inkSecondary)

                Button {
                    triggerRipple(target: targetTaps)
                } label: {
                    ZStack {
                        Circle()
                            .strokeBorder(FGTheme.hairline, lineWidth: 0.8)
                            .frame(width: 176, height: 176)
                        Circle()
                            .strokeBorder(FGTheme.hairlineStrong, lineWidth: 0.9)
                            .frame(width: 118, height: 118)

                        ForEach(ripples) { pulse in
                            Circle()
                                .strokeBorder(FGTheme.brand.opacity(pulse.expanded ? 0 : 0.65), lineWidth: pulse.expanded ? 0.6 : 2.0)
                                .frame(width: 78, height: 78)
                                .scaleEffect(pulse.expanded ? 2.45 : 1.0)
                                .animation(.easeOut(duration: 1.25), value: pulse.expanded)
                        }

                        VStack(spacing: 6) {
                            Image(systemName: "water.waves")
                                .font(.system(size: 28, weight: .light))
                                .foregroundStyle(FGTheme.brand)
                            Text("轻触一次")
                                .font(.system(size: 13.5, weight: .semibold))
                                .foregroundStyle(FGTheme.brand)
                        }
                    }
                    .frame(width: 204, height: 204)
                    .contentShape(Circle())
                }
                .buttonStyle(FGPressButtonStyle(scale: 0.97))

                Text("不赶时间，随着呼气轻轻点按即可。")
                    .font(.system(size: 12))
                    .foregroundStyle(FGTheme.inkTertiary)
            }
            .padding(.vertical, 22)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(FGRecess(cornerRadius: 20))
        }
    }

    private func triggerRipple(target: Int) {
        rippleCount += 1
        rippleTrigger += 1
        if !reduceMotion {
            let newPulse = RipplePulse()
            ripples.append(newPulse)
            let id = newPulse.id
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(20))
                if let idx = ripples.firstIndex(where: { $0.id == id }) {
                    ripples[idx].expanded = true
                }
                try? await Task.sleep(for: .milliseconds(1300))
                ripples.removeAll { $0.id == id }
            }
        }
        if rippleCount >= target {
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(360))
                completeSession()
            }
        }
    }

    private func abortedContent(seconds: Int) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "pause.circle")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(FGTheme.inkSecondary)
            Text("已中途退出")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(FGTheme.brand)
            Text("本次已练习 \(max(1, seconds)) 秒，不计入完整放松练习，也不要求填写反馈。")
                .font(.system(size: 12.5))
                .foregroundStyle(FGTheme.inkSecondary)
                .multilineTextAlignment(.center)
        }
        .padding(.vertical, 26)
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity)
        .background(FGRecess(cornerRadius: 20))
    }

    private var completedContent: some View {
        VStack(spacing: 14) {
            VStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 40))
                    .foregroundStyle(FGTheme.feelingGreen)
                Text("已完成\(selectedKind.userTitle)")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(FGTheme.brand)
                Text("此刻感觉如何？（可选反馈，不改写原始生理记录或压力自评）")
                    .font(.system(size: 12.5))
                    .foregroundStyle(FGTheme.inkSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, 24)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .background(FGRecess(cornerRadius: 20))

            HStack(spacing: 8) {
                ForEach([Relaxation.Feedback.lighter, .same, .tenser], id: \.self) { option in
                    let active = selectedFeedback == option
                    Button {
                        withAnimation(reduceMotion ? nil : FGMotion.snappy) {
                            selectedFeedback = option
                        }
                        persist(completed: true, feedback: option)
                    } label: {
                        Text(option.userTitle)
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(active ? FGTheme.onBrand : FGTheme.inkSecondary)
                            .frame(maxWidth: .infinity, minHeight: 46)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(active ? FGTheme.brand : FGTheme.recessFill)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .strokeBorder(active ? Color.clear : FGTheme.hairline, lineWidth: 0.6)
                            )
                    }
                    .buttonStyle(FGPressButtonStyle(scale: 0.96))
                }
            }
        }
    }

    private func startSession() {
        sessionID = UUID()
        startedAt = Date()
        elapsedSeconds = 0
        rippleCount = 0
        ripples.removeAll()
        selectedFeedback = nil
        withAnimation(reduceMotion ? nil : FGMotion.standard) {
            stage = .active
        }
    }

    private func abortSession() {
        let now = Date()
        finishedAt = now
        let duration = max(elapsedSeconds, Int(now.timeIntervalSince(startedAt)))
        withAnimation(reduceMotion ? nil : FGMotion.standard) {
            stage = .aborted(duration)
        }
        persist(completed: false, feedback: nil)
    }

    private func completeSession() {
        finishedAt = Date()
        withAnimation(reduceMotion ? nil : FGMotion.standard) {
            stage = .completed
        }
        persist(completed: true, feedback: nil)
    }

    private func persist(completed: Bool, feedback: Relaxation.Feedback?) {
        let item: Relaxation
        if selectedKind == .breathing {
            item = BreathingSessionState.makeRelaxation(
                id: sessionID,
                start: startedAt,
                end: finishedAt,
                elapsedSeconds: completed ? BreathingSessionState.totalSeconds : elapsedSeconds,
                feedback: feedback
            )
        } else {
            let safeEnd = max(finishedAt, startedAt.addingTimeInterval(1))
            item = Relaxation(
                id: sessionID,
                kind: .interaction,
                start: startedAt,
                end: safeEnd,
                completed: completed,
                feedback: completed ? feedback : nil
            )
        }
        do {
            try onSave(item)
        } catch {
            saveFailed = true
        }
    }
}
#endif
