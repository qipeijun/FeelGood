#if os(iOS)
import SwiftUI
import FeelingJournal

/// 单条生理记录的「判断依据详情」与情境纠正弹层（遵循 ADR-0003 统一弹窗与底部安全区规范）。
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
        let tint = FGTheme.color(for: model.badge)

        FGSheetContainer(
            title: "判断依据",
            detentStyle: .comfortable,
            preventDismiss: hasUnsavedContextDraft
        ) {
            VStack(alignment: .leading, spacing: 14) {
                // 1. 状态与时间头卡
                FGCard(padding: 18, cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: model.badge.symbolName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(tint)
                            Text(model.badge.title)
                                .font(.headline)
                                .foregroundStyle(.primary)
                            Spacer()
                            if model.isHistorical {
                                SemanticBadge(text: "历史记录", tint: FGTheme.moodCalm, isEmphasized: true)
                            } else if model.isLate {
                                SemanticBadge(text: "延迟补传", tint: FGTheme.feelingAmber, isEmphasized: true)
                            }
                        }

                        Text(model.methodDescription)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)

                        Divider().opacity(0.45)

                        VStack(spacing: 6) {
                            detailRow(label: "采样时间", value: model.measuredAt.formatted(.dateTime.month().day().hour().minute()))
                            detailRow(label: "收到时间", value: model.receivedAt.formatted(.dateTime.month().day().hour().minute()))
                            detailRow(label: "数据来源", value: model.sourceLabel)
                        }
                    }
                }

                // 2. 实际使用的指标与个人参照
                FGCard(padding: 18, cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("实际读取的指标与个人参照")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 10) {
                            metricBox(title: "静止心率", value: model.pulseValueText, tint: FGTheme.cardiacRose)
                            metricBox(title: "HRV (SDNN)", value: model.hrvValueText, tint: FGTheme.brand)
                        }

                        if let pulseRef = model.pulseReferenceText {
                            referenceNote(title: "心率参照", detail: pulseRef)
                        } else {
                            referenceNote(title: "心率参照", detail: "当前设备近 28 天相近时段有效日不足 7 天，暂未建立个人参照。")
                        }

                        if let sdnnRef = model.sdnnReferenceText {
                            referenceNote(title: "HRV 参照", detail: sdnnRef)
                        } else if model.hrvValueText == "未采集" {
                            referenceNote(title: "HRV 参照", detail: "本时间窗未采集 HRV，缺测留空不补零。")
                        } else {
                            referenceNote(title: "HRV 参照", detail: "近 28 天相近时段有效 HRV 不足 7 天。")
                        }
                    }
                }

                // 3. 说明与限制
                FGCard(padding: 16, cornerRadius: 20) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "info.circle")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .padding(.top, 1)
                        Text(model.limitationNote)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                // 4. 情境纠正（独立附加记录，绑定 assessment.id，不改写原始测量）
                FGCard(padding: 18, cornerRadius: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("补充或纠正当时情境")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            if initialCorrection != nil && !isEditingContext {
                                Button("撤销补充", role: .destructive) {
                                    commitCorrection(nil)
                                }
                                .font(.caption.weight(.semibold))
                            }
                        }

                        Text("情境补充仅绑定这条记录，不会改写原始心率、HRV 或您的自觉压力。")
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
                FGSheetPrimaryButton(title: "保存情境说明") {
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
        .alert("未能保存情境补充", isPresented: $saveFailed) {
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
        } catch {
            saveFailed = true
        }
    }
}
#endif
