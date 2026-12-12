#if os(iOS)
import SwiftUI
import FeelingJournal

/// iPhone 放松选择与执行弹层：专业「1 分钟呼吸」与轻量趣味「静息波纹」，严格区分中途退出与正常完成（ADR-0003）。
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
    @State private var selectedFeedback: Relaxation.Feedback?
    @State private var saveFailed = false

    private enum Stage: Equatable {
        case ready          // 准备选择或开始
        case active         // 练习进行中（开启防下滑误关）
        case aborted(Int)   // 中途退出（记录已练习秒数，不计入完整完成，不强迫反馈）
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
            VStack(spacing: 18) {
                if stage == .ready {
                    Picker("放松方式", selection: $selectedKind) {
                        Text("1 分钟呼吸").tag(Relaxation.Kind.breathing)
                        Text("静息波纹").tag(Relaxation.Kind.interaction)
                    }
                    .pickerStyle(.segmented)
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

    @ViewBuilder
    private var readyContent: some View {
        FGCard(padding: 22, cornerRadius: 24) {
            VStack(spacing: 16) {
                ZStack {
                    Circle()
                        .fill(FGTheme.brand.opacity(0.11))
                        .frame(width: 112, height: 112)
                    Image(systemName: selectedKind == .breathing ? "wind" : "water.waves")
                        .font(.system(size: 38, weight: .medium))
                        .foregroundStyle(FGTheme.brand)
                }

                VStack(spacing: 6) {
                    Text(selectedKind == .breathing ? "吸气 4 秒 · 停顿 2 秒 · 呼气 6 秒" : "轻触水面，跟随波纹放慢节奏")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                    Text(selectedKind == .breathing
                         ? "共 5 轮约 1 分钟，随时可中途退出；练习期间的生理信号不会误计为日常评估。"
                         : "无需等待提醒，轻触屏幕 6 次完成一次短暂放空，也可随时退出。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    @ViewBuilder
    private var activeContent: some View {
        if selectedKind == .breathing {
            let snap = BreathingSessionState.progress(elapsedSeconds: elapsedSeconds)
            FGCard(padding: 22, cornerRadius: 24) {
                VStack(spacing: 18) {
                    Text("第 \(snap.cycle) / \(BreathingSessionState.totalCycles) 轮 · 剩余 \(snap.remainingTotalSeconds) 秒")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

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
                        }
                        .padding(.vertical, 24)
                    } else {
                        ZStack {
                            Circle()
                                .fill(FGTheme.brand.opacity(0.12))
                                .frame(width: 168, height: 168)
                                .scaleEffect(snap.ringScale)
                                .animation(.easeInOut(duration: 0.9), value: snap.ringScale)
                            Circle()
                                .strokeBorder(FGTheme.brand.opacity(0.55), lineWidth: 2)
                                .frame(width: 128, height: 128)
                                .scaleEffect(snap.ringScale)
                                .animation(.easeInOut(duration: 0.9), value: snap.ringScale)
                            VStack(spacing: 4) {
                                Text(snap.phase.title)
                                    .font(.title3.weight(.semibold))
                                Text("\(snap.phaseRemainingSeconds) 秒")
                                    .font(.title2.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(FGTheme.brand)
                            }
                        }
                        .frame(height: 188)
                    }

                    Text(snap.phase.hapticHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(snap.phase.title)，本阶段剩余 \(snap.phaseRemainingSeconds) 秒，总共剩余 \(snap.remainingTotalSeconds) 秒")
        } else {
            let targetTaps = 6
            FGCard(padding: 22, cornerRadius: 24) {
                VStack(spacing: 18) {
                    Text("轻触画面放慢节奏（\(rippleCount) / \(targetTaps)）")
                        .font(.caption.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)

                    Button {
                        rippleCount += 1
                        rippleTrigger += 1
                        if rippleCount >= targetTaps {
                            completeSession()
                        }
                    } label: {
                        ZStack {
                            ForEach(0..<3, id: \.self) { ring in
                                Circle()
                                    .strokeBorder(FGTheme.brand.opacity(0.24 - Double(ring) * 0.06), lineWidth: 1.5)
                                    .frame(width: CGFloat(106 + ring * 32), height: CGFloat(106 + ring * 32))
                                    .scaleEffect(reduceMotion ? 1.0 : (rippleCount.isMultiple(of: 2) ? 1.0 : 1.06))
                                    .animation(reduceMotion ? nil : .easeOut(duration: 0.55), value: rippleCount)
                            }
                            VStack(spacing: 6) {
                                Image(systemName: "water.waves")
                                    .font(.system(size: 32, weight: .medium))
                                    .foregroundStyle(FGTheme.brand)
                                Text("轻触一次")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                            }
                        }
                        .frame(width: 192, height: 192)
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)

                    Text("不赶时间，随着呼气轻轻点按即可。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    private func abortedContent(seconds: Int) -> some View {
        FGCard(padding: 22, cornerRadius: 24) {
            VStack(spacing: 12) {
                Image(systemName: "pause.circle")
                    .font(.system(size: 40))
                    .foregroundStyle(.secondary)
                Text("已中途退出")
                    .font(.title3.weight(.semibold))
                Text("本次已练习 \(max(1, seconds)) 秒，不计入完整放松练习，也不要求填写反馈。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var completedContent: some View {
        VStack(spacing: 14) {
            FGCard(padding: 22, cornerRadius: 24) {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 42))
                        .foregroundStyle(FGTheme.feelingGreen)
                    Text("已完成\(selectedKind.userTitle)")
                        .font(.title3.weight(.semibold))
                    Text("此刻感觉如何？（可选反馈，不改写原始生理记录或压力自评）")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
            }

            HStack(spacing: 8) {
                ForEach([Relaxation.Feedback.lighter, .same, .tenser], id: \.self) { option in
                    let active = selectedFeedback == option
                    Button {
                        selectedFeedback = option
                        persist(completed: true, feedback: option)
                    } label: {
                        Text(option.userTitle)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(active ? FGTheme.onBrand : Color.primary)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 46)
                            .background(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .fill(active ? FGTheme.brand : FGTheme.surface)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 15, style: .continuous)
                                    .strokeBorder(active ? FGTheme.brand : FGTheme.cardStroke, lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(FGPressButtonStyle())
                }
            }
        }
    }

    private func startSession() {
        sessionID = UUID()
        startedAt = Date()
        elapsedSeconds = 0
        rippleCount = 0
        selectedFeedback = nil
        stage = .active
    }

    private func abortSession() {
        let now = Date()
        finishedAt = now
        let duration = max(elapsedSeconds, Int(now.timeIntervalSince(startedAt)))
        stage = .aborted(duration)
        persist(completed: false, feedback: nil)
    }

    private func completeSession() {
        finishedAt = Date()
        stage = .completed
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
