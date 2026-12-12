#if os(iOS)
import SwiftUI
import FeelingJournal

/// 独立「两周校准」专题页（从「洞察」推入）：严格区分未开始 / 进行中 / 已退出 / 期满报告四态。
struct StressCalibrationView: View {
    let calibration: StressCalibration?
    let onStart: (Range<Int>) throws -> Void
    let onExit: () throws -> Void

    @Environment(\.calendar) private var calendar
    @State private var workStartHour = 9
    @State private var workEndHour = 18
    @State private var showExitConfirm = false
    @State private var saveFailed = false

    private var presentation: CalibrationPresentation {
        CalibrationPresentation.build(calibration: calibration, now: Date(), calendar: calendar)
    }

    var body: some View {
        let model = presentation
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                phaseHeroCard(model)

                switch model.phase {
                case .notStarted:
                    startSetupCard
                case .active:
                    invitationStatsCard(model)
                    coverageAndReasonsCard(model)
                    exitActionCard
                case .exited:
                    invitationStatsCard(model)
                    coverageAndReasonsCard(model)
                    restartSetupCard
                case .completed:
                    invitationStatsCard(model)
                    coverageAndReasonsCard(model)
                    feelingDistributionCard(model)
                    restartSetupCard
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 36)
        }
        .background(FGAtmosphereBackdrop(tint: FGTheme.brand))
        .navigationTitle("两周校准")
        .navigationBarTitleDisplayMode(.large)
        .alert("提前退出本次两周校准？", isPresented: $showExitConfirm) {
            Button("确认退出", role: .destructive) {
                do {
                    try onExit()
                } catch {
                    saveFailed = true
                }
            }
            Button("继续保留", role: .cancel) {}
        } message: {
            Text("退出后将立即失效手表端尚未作答的旧邀请、不再发送新询问，已记录的作答汇总会保留供回看。")
        }
        .alert("未能保存校准更改", isPresented: $saveFailed) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请稍后重试，之前已保存的记录保持不变。")
        }
    }

    private func phaseHeroCard(_ model: CalibrationPresentation) -> some View {
        let statusBadge: (String, Color) = {
            switch model.phase {
            case .notStarted: return ("未开始", FGTheme.moodCalm)
            case .active(let day, let total): return ("进行中 · 第 \(day)/\(total) 天", FGTheme.brand)
            case .exited: return ("已提前退出", FGTheme.feelingAmber)
            case .completed: return ("已满 14 天 · 初步报告", FGTheme.feelingGreen)
            }
        }()

        return FGCard(padding: 20, cornerRadius: 24) {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SemanticBadge(text: statusBadge.0, tint: statusBadge.1, isEmphasized: true)
                    Spacer()
                    if let start = model.start, let end = model.end {
                        Text("\(start.formatted(.dateTime.month().day())) – \(end.formatted(.dateTime.month().day()))")
                            .font(.caption)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }

                Text("工作日随机盲答，对照您的个人常态")
                    .font(.title3.weight(.semibold))

                Text(model.sampleSufficiencyNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("说明：校准答复采用盲答方式（作答前不会显示任何自动评估结果），且独立于既有周报的下午自评统计。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var startSetupCard: some View {
        FGCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 14) {
                Text("选择工作日可用时段")
                    .font(.subheadline.weight(.semibold))

                Text("仅在所选工作日时段内随机生成 1–2 次邀请，绝不只在偏高时发问；错过或略过均不追问、不折算为低压力。")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                HStack(spacing: 12) {
                    Picker("开始时间", selection: $workStartHour) {
                        ForEach(6..<20, id: \.self) { hour in
                            Text(String(format: "%02d:00", hour)).tag(hour)
                        }
                    }
                    .pickerStyle(.menu)

                    Text("至")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    Picker("结束时间", selection: $workEndHour) {
                        ForEach((workStartHour + 1)...23, id: \.self) { hour in
                            Text(String(format: "%02d:00", hour)).tag(hour)
                        }
                    }
                    .pickerStyle(.menu)
                }
                .onChange(of: workStartHour) { _, newStart in
                    if workEndHour <= newStart {
                        workEndHour = min(23, newStart + 1)
                    }
                }

                Text("说明：当前阶段仅先生成工作日随机询问计划，不会自动发送系统推送。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                FGSheetPrimaryButton(title: "我已了解，自愿开始两周校准") {
                    do {
                        try onStart(workStartHour..<workEndHour)
                    } catch {
                        saveFailed = true
                    }
                }
            }
        }
    }

    private var restartSetupCard: some View {
        FGCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("开始新的 14 天校准周期")
                    .font(.subheadline.weight(.semibold))
                Text("重新开始将创建独立的新周期与全新计数，不会继承上一期已回答或已配对的数字。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                FGSheetPrimaryButton(title: "开始新一期两周校准（\(String(format: "%02d:00–%02d:00", workStartHour, workEndHour))）") {
                    do {
                        try onStart(workStartHour..<workEndHour)
                    } catch {
                        saveFailed = true
                    }
                }
            }
        }
    }

    private var exitActionCard: some View {
        FGCard(padding: 16, cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Text("随时可提前结束")
                    .font(.subheadline.weight(.semibold))
                Text("退出后手表端未作答的邀请会立即失效，已记录的统计保留在下方。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button(role: .destructive) {
                    showExitConfirm = true
                } label: {
                    Text("提前退出本次校准")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(FGTheme.feelingCoral.opacity(0.12)))
                }
            }
        }
    }

    private func invitationStatsCard(_ model: CalibrationPresentation) -> some View {
        FGCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                Text("邀请触达与作答统计（各自独立计数）")
                    .font(.subheadline.weight(.semibold))

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                    miniStat(label: "计划询问", value: "\(model.planned)")
                    miniStat(label: "已触达", value: "\(model.delivered)")
                    miniStat(label: "未送达", value: "\(model.undelivered)")
                    miniStat(label: "已作答", value: "\(model.answered)", tint: FGTheme.brand)
                    miniStat(label: "主动略过", value: "\(model.skipped)")
                    miniStat(label: "已忽略", value: "\(model.ignored)")
                }

                Divider().opacity(0.45)

                HStack(spacing: 10) {
                    miniStat(label: "有效配对", value: "\(model.paired)", tint: FGTheme.feelingGreen)
                    miniStat(label: "未配对作答", value: "\(model.unpaired)", tint: FGTheme.feelingAmber)
                    miniStat(label: "待发送", value: "\(model.pending)")
                }

                Text("未送达（如未授权通知或超出时段）不会算作您忽略；作答次数与同窗有效配对次数分开计算。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func coverageAndReasonsCard(_ model: CalibrationPresentation) -> some View {
        FGCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("可比覆盖与未配对原因")
                    .font(.subheadline.weight(.semibold))

                HStack(spacing: 10) {
                    miniStat(label: "心率+HRV 综合覆盖", value: "\(model.combinedCoverage) 次", tint: FGTheme.brand)
                    miniStat(label: "仅静止心率覆盖", value: "\(model.pulseOnlyCoverage) 次", tint: FGTheme.cardiacRose)
                }

                HStack(spacing: 10) {
                    miniStat(label: "观察记录次数", value: "\(model.silentCandidates) 次")
                    miniStat(label: "已标记不适情境", value: "\(model.reportedUnsuitable) 次")
                }

                if !model.reasons.isEmpty {
                    Divider().opacity(0.45)
                    Text("未配对原因细分")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(Array(model.reasons.keys).sorted { $0.rawValue < $1.rawValue }, id: \.self) { reason in
                        HStack {
                            Text(reason.userTitle)
                                .font(.caption)
                                .foregroundStyle(.primary)
                            Spacer()
                            Text("\(model.reasons[reason] ?? 0) 次")
                                .font(.caption.weight(.semibold))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func feelingDistributionCard(_ model: CalibrationPresentation) -> some View {
        FGCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 10) {
                Text("已配对样本的自评分布")
                    .font(.subheadline.weight(.semibold))

                if model.paired == 0 {
                    Text("期满时尚无有效配对样本，不自动延长周期，也不以三档自评替代客观验证。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach([Feeling.pressureLow, .pressureMid, .pressureHigh], id: \.self) { feeling in
                        let combined = model.combinedDistribution[feeling] ?? 0
                        let pulseOnly = model.pulseOnlyDistribution[feeling] ?? 0
                        HStack {
                            Circle()
                                .fill(FGTheme.color(for: feeling))
                                .frame(width: 8, height: 8)
                            Text("自觉\(feeling.descriptor.title)")
                                .font(.subheadline.weight(.medium))
                            Spacer()
                            Text("综合 \(combined) · 仅心率 \(pulseOnly)")
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func miniStat(label: String, value: String, tint: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
            Text(value)
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(FGTheme.surfaceSubtle))
    }
}
#endif
