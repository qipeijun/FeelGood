#if os(iOS)
import SwiftUI
import FeelingJournal

/// 本人补充只绑定当前测量，不改写原始指标或主观压力记录。
struct StressEvidenceSheet: View {
    let assessment: StressAssessment
    let initialCorrection: String?
    let onSaveCorrection: (Date, String?) throws -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.calendar) private var calendar
    @State private var noteText: String
    @State private var isEditingContext = false
    @State private var saveFailed = false
    @State private var savedTick = 0

    private let quickContextTags = ["刚开完会", "通勤/走路刚停下", "喝了咖啡/茶", "身体不适", "其实当时挺放松"]

    init(
        assessment: StressAssessment,
        initialCorrection: String?,
        onSaveCorrection: @escaping (Date, String?) throws -> Void
    ) {
        self.assessment = assessment
        self.initialCorrection = initialCorrection
        self.onSaveCorrection = onSaveCorrection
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

        FGSheetContainer(
            title: "心率记录说明",
            detentStyle: .comfortable,
            preventDismiss: hasUnsavedContextDraft
        ) {
            VStack(alignment: .leading, spacing: 14) {
                FGCard(padding: 18) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(assessment.publishedTier == nil ? assessment.pulseExplanation : model.badge.title)
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        detailRow(label: "测量时间", value: model.measuredAt.formatted(.dateTime.year().month().day().hour().minute()))
                        if let received = assessment.samples.map(\.received).max() {
                            detailRow(label: "收到时间", value: received.formatted(.dateTime.year().month().day().hour().minute()))
                        }
                        if assessment.unavailable != .mixedSources {
                            detailRow(label: "数据来源", value: model.sourceLabel)
                        }
                        Divider()
                        HStack(alignment: .top, spacing: 10) {
                            metricBox(title: "心率", value: model.pulseValueText, tint: .primary)
                            metricBox(title: "恢复力 · HRV", value: model.hrvValueText, tint: .primary)
                        }
                        if let pulse = assessment.pulseReference {
                            referenceNote(title: "平时的心率", detail: "\(Int(pulse.median.rounded())) 次/分 · 近 28 天相近时段，记录了 \(pulse.days) 天")
                        }
                        if let hrv = assessment.sdnnReference {
                            referenceNote(title: "平时的恢复力", detail: "\(Int(hrv.median.rounded())) ms · 近 28 天相近时段，记录了 \(hrv.days) 天")
                        }
                        if assessment.samples.count > 1 {
                            DisclosureGroup("查看 \(assessment.samples.count) 条测量") {
                                ForEach(assessment.samples) { sample in
                                    let unit = sample.metric == .pulse ? "次/分" : "ms"
                                    let value = sample.value.formatted(.number.precision(.fractionLength(0...2)))
                                    VStack(alignment: .leading, spacing: 4) {
                                        detailRow(label: sample.measured.formatted(.dateTime.hour().minute().second()),
                                                  value: "\(value) \(unit)")
                                        Text(formatStressSourceName(sample.source))
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                            .font(.footnote)
                            .tint(.primary)
                        }
                        Text("心率会随活动和休息而变化，不能单凭它判断心情或压力。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                FGCard(padding: 18) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("补充当时状态")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if initialCorrection != nil && !isEditingContext {
                                Button("撤销补充", role: .destructive) {
                                    commitCorrection(nil)
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }

                        Text("只为这条记录添加备注，不会更改测量值和自觉压力。")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        if !isEditingContext, let existing = initialCorrection, !existing.isEmpty {
                            HStack {
                                Text(existing)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                Spacer()
                                Button("编辑") {
                                    noteText = existing
                                    isEditingContext = true
                                }
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(FGTheme.brand)
                            }
                            .padding(12)
                            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(FGTheme.surfaceSubtle))
                        } else {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(quickContextTags, id: \.self) { tag in
                                        Button(tag) {
                                            noteText = tag
                                        }
                                        .font(.caption.weight(.medium))
                                        .foregroundStyle(noteText == tag ? FGTheme.onBrand : Color.primary)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(noteText == tag ? FGTheme.brand : FGTheme.surfaceSubtle))
                                    }
                                }
                            }

                            TextField("例如：刚快步上楼、开完长会或其实在午休", text: $noteText, axis: .vertical)
                                .lineLimit(2...3)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(FGTheme.surfaceSubtle))
                        }
                    }
                }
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
                FGSheetPrimaryButton(title: "完成") {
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

    private func detailRow(label: String, value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.primary)
        }
    }

    private func metricBox(title: String, value: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.headline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(value == "未采集" ? Color.secondary : tint)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(FGTheme.surfaceSubtle))
    }

    private func referenceNote(title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.primary)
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
