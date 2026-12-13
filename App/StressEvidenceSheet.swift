#if os(iOS)
import SwiftUI
import FeelingJournal

/// 心率记录说明弹层：本人补充只绑定当前测量，不改写原始指标或主观压力记录。
struct StressEvidenceSheet: View {
    let assessment: StressAssessment
    let initialCorrection: String?
    let onSaveCorrection: (Date, String?) throws -> Void
    var onMeasureNow: (() -> Void)? = nil
    var onQuickLogPressure: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var noteText: String
    @State private var isEditingContext = false
    @State private var showSamples = false
    @State private var saveFailed = false
    @State private var savedTick = 0

    private let quickContextTags = ["刚开完会", "通勤刚停下", "喝了咖啡/茶", "身体不适", "其实很放松"]

    init(
        assessment: StressAssessment,
        initialCorrection: String?,
        onSaveCorrection: @escaping (Date, String?) throws -> Void,
        onMeasureNow: (() -> Void)? = nil,
        onQuickLogPressure: (() -> Void)? = nil
    ) {
        self.assessment = assessment
        self.initialCorrection = initialCorrection
        self.onSaveCorrection = onSaveCorrection
        self.onMeasureNow = onMeasureNow
        self.onQuickLogPressure = onQuickLogPressure
        _noteText = State(initialValue: initialCorrection ?? "")
    }

    private var presentation: StressEvidencePresentation {
        StressEvidencePresentation.build(
            assessment: assessment,
            correction: initialCorrection,
            now: Date(),
            calendar: calendar
        )
    }

    private var trimmedInput: String {
        noteText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var hasUnsavedContextDraft: Bool {
        let baseline = (initialCorrection ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return (isEditingContext || initialCorrection == nil) && trimmedInput != baseline
    }

    var body: some View {
        let model = presentation
        let pulseSample = assessment.samples.last { $0.metric == .pulse }
        let pulseDelta: (String, Color)? = {
            guard let bpm = pulseSample?.value, let ref = assessment.pulseReference?.median else { return nil }
            let diff = Int((bpm - ref).rounded())
            if diff == 0 { return ("与平时相近", FGTheme.inkSecondary) }
            if diff < 0 { return ("比平时低 \(abs(diff)) 次/分", FGTheme.feelingGreen) }
            return ("比平时高 \(diff) 次/分", FGTheme.feelingAmber)
        }()

        FGSheetContainer(
            title: "心率记录说明",
            detentStyle: .comfortable,
            preventDismiss: hasUnsavedContextDraft
        ) {
            VStack(alignment: .leading, spacing: 12) {
                // 顶部大数字凹槽卡片（1:1 对照原型）
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("\(model.measuredAt.formatted(.dateTime.hour().minute())) · \(contextHeading)")
                            .font(.system(size: 12, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(FGTheme.inkSecondary)
                        Spacer()
                        if let pulseDelta {
                            Text(pulseDelta.0)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(pulseDelta.1)
                        }
                    }

                    Group {
                        if let bpm = pulseSample?.value {
                            FGHeroNumber(number: "\(Int(bpm.rounded()))", unit: "次/分", size: 32)
                        } else {
                            Text(model.hrvValueText)
                                .font(.system(size: 28, weight: .bold, design: .rounded))
                                .foregroundStyle(FGTheme.brand)
                        }
                    }
                    .padding(.top, 10)

                    Text(assessment.publishedTier == nil
                         ? "\(assessment.pulseExplanation)。我们正在收集你的日常数据以熟悉个人习惯，暂时不直接贴压力标签，避免用别人的标准误判你。"
                         : model.badge.summary)
                        .font(.system(size: 12.5))
                        .lineSpacing(4)
                        .foregroundStyle(FGTheme.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(FGRecess(cornerRadius: 16))

                // 结构化设备与指标信息槽
                VStack(spacing: 11) {
                    if assessment.unavailable != .mixedSources {
                        detailRow(label: "记录设备", value: model.sourceLabel)
                    }
                    detailRow(label: "测量时间", value: model.measuredAt.formatted(.dateTime.year().month().day().hour().minute()))
                    if let received = assessment.samples.map(\.received).max() {
                        detailRow(label: "收到时间", value: received.formatted(.dateTime.hour().minute()))
                    }
                    detailRow(label: "当时的心跳节奏（HRV）", value: model.hrvValueText, muted: model.hrvValueText == "未采集")
                    if let pulse = assessment.pulseReference {
                        detailRow(label: "平时心率参考", value: "\(Int(pulse.median.rounded())) 次/分（\(pulse.days) 天）")
                    }
                    if let hrv = assessment.sdnnReference {
                        detailRow(label: "平时的心跳节奏", value: "\(Int(hrv.median.rounded())) ms（\(hrv.days) 天）")
                    }
                    if let onQuickLogPressure {
                        Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                        HStack {
                            Text("你的主观感受")
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundStyle(FGTheme.inkSecondary)
                            Spacer()
                            Button(action: onQuickLogPressure) {
                                HStack(spacing: 2) {
                                    Text("记一下此刻压力")
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 10, weight: .semibold))
                                }
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(FGTheme.brand)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if assessment.samples.count > 1 {
                        Rectangle().fill(FGTheme.hairline).frame(height: 0.5)
                        Button {
                            withAnimation(reduceMotion ? nil : FGMotion.standard) { showSamples.toggle() }
                        } label: {
                            HStack {
                                Text("查看 \(assessment.samples.count) 条原始测量")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(FGTheme.inkSecondary)
                                Spacer()
                                Image(systemName: "chevron.down")
                                    .font(.system(size: 10, weight: .semibold))
                                    .foregroundStyle(FGTheme.inkTertiary)
                                    .rotationEffect(.degrees(showSamples ? 180 : 0))
                            }
                        }
                        .buttonStyle(.plain)

                        if showSamples {
                            VStack(spacing: 6) {
                                ForEach(assessment.samples) { sample in
                                    let unit = sample.metric == .pulse ? "次/分" : "ms"
                                    let value = sample.value.formatted(.number.precision(.fractionLength(0...2)))
                                    HStack {
                                        Text(sample.measured.formatted(.dateTime.hour().minute().second()))
                                            .foregroundStyle(FGTheme.inkTertiary)
                                        Spacer()
                                        Text("\(value) \(unit)")
                                            .fontWeight(.semibold)
                                            .foregroundStyle(FGTheme.brand)
                                    }
                                    .font(.system(size: 12))
                                    .monospacedDigit()
                                }
                            }
                            .transition(.opacity)
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(FGRecess(cornerRadius: 16))

                // 快捷操作双列（现在测一次 + 补充状态）
                if let onMeasureNow {
                    Button(action: onMeasureNow) {
                        HStack(spacing: 6) {
                            Image(systemName: "applewatch.radiowaves.left.and.right")
                                .font(.system(size: 12.5, weight: .medium))
                            Text("现在测一次")
                                .font(.system(size: 13, weight: .medium))
                        }
                        .foregroundStyle(FGTheme.brand)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(FGRecess(cornerRadius: 14))
                    }
                    .buttonStyle(FGPressButtonStyle(scale: 0.97))
                }

                // 补充当时状态
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("补充当时状态")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                        Spacer()
                        if initialCorrection != nil && !isEditingContext {
                            Button("撤销补充", role: .destructive) {
                                commitCorrection(nil)
                            }
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(FGTheme.feelingCoral)
                        }
                    }

                    Text("只为这条记录添加备注，不会更改测量值和自觉压力。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(FGTheme.inkTertiary)

                    if !isEditingContext, let existing = initialCorrection, !existing.isEmpty {
                        HStack {
                            Text(existing)
                                .font(.system(size: 13.5))
                                .foregroundStyle(FGTheme.brand)
                            Spacer()
                            Button("编辑") {
                                noteText = existing
                                withAnimation(reduceMotion ? nil : FGMotion.snappy) { isEditingContext = true }
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(FGTheme.inkSecondary)
                        }
                        .padding(12)
                        .background(FGRecess(cornerRadius: 12))
                    } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                ForEach(quickContextTags, id: \.self) { tag in
                                    let active = noteText == tag
                                    Button {
                                        withAnimation(reduceMotion ? nil : FGMotion.snappy) { noteText = tag }
                                    } label: {
                                        Text(tag)
                                            .font(.system(size: 12, weight: active ? .semibold : .medium))
                                            .foregroundStyle(active ? FGTheme.onBrand : FGTheme.inkSecondary)
                                            .padding(.horizontal, 11)
                                            .padding(.vertical, 6)
                                            .background(Capsule().fill(active ? FGTheme.brand : FGTheme.pillFill))
                                            .overlay(Capsule().strokeBorder(active ? Color.clear : FGTheme.hairline, lineWidth: 0.5))
                                    }
                                    .buttonStyle(FGPressButtonStyle(scale: 0.95))
                                }
                            }
                        }

                        TextField("例如：刚快步上楼、开完长会或其实在午休", text: $noteText, axis: .vertical)
                            .font(.system(size: 13.5))
                            .lineLimit(2...3)
                            .padding(12)
                            .background(FGRecess(cornerRadius: 12))
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(FGRecess(cornerRadius: 16))
            }
        } footer: {
            if hasUnsavedContextDraft {
                FGSheetPrimaryButton(title: trimmedInput.isEmpty ? "撤销补充" : "保存补充") {
                    commitCorrection(trimmedInput.isEmpty ? nil : trimmedInput)
                }
                if isEditingContext {
                    FGSheetSecondaryButton(title: "放弃修改") {
                        noteText = initialCorrection ?? ""
                        isEditingContext = false
                    }
                }
            } else {
                FGSheetPrimaryButton(title: "知道了") {
                    dismiss()
                }
            }
        }
        .sensoryFeedback(.success, trigger: savedTick)
        .alert("未能保存补充", isPresented: $saveFailed) {
            Button("好", role: .cancel) {}
        } message: {
            Text("上次记录保持不变，请稍后重试。")
        }
    }

    private var contextHeading: String {
        switch assessment.unavailable {
        case .exercise: "活动中测得"
        case .recovery: "刚活动完测得"
        case .asleep: "睡眠中测得"
        case .practice: "放松练习中测得"
        default: "静坐时测得"
        }
    }

    private func detailRow(label: String, value: String, muted: Bool = false) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(FGTheme.inkSecondary)
            Spacer()
            Text(value)
                .font(.system(size: 12.5, weight: muted ? .medium : .semibold))
                .monospacedDigit()
                .foregroundStyle(muted ? FGTheme.inkTertiary : FGTheme.brand)
        }
    }

    private func commitCorrection(_ value: String?) {
        do {
            try onSaveCorrection(assessment.id, value)
            noteText = value ?? ""
            isEditingContext = false
            savedTick += 1
            dismiss()
        } catch {
            saveFailed = true
        }
    }
}
#endif
