#if os(iOS)
import SwiftUI
import FeelingJournal

/// 独立「习惯校准计划」专题页（从「洞察」推入）：严格区分未开始 / 进行中 / 已退出 / 期满报告四态。
struct StressCalibrationView: View {
    let calibration: StressCalibration?
    @Environment(PhoneSetupService.self) private var phone
    @Environment(\.calendar) private var calendar
    @Environment(\.openURL) private var openURL
    @State private var weekdays = Set(2...6)
    @State private var workStart = 540
    @State private var workEnd = 1080
    @State private var quietStart = 1320
    @State private var quietEnd = 480
    @State private var consented = false
    @State private var showExitConfirm = false
    @State private var busy = false
    @State private var failure: String?
    private let dayOrder = [2, 3, 4, 5, 6, 7, 1]

    var body: some View {
        TimelineView(.everyMinute) { context in
            let model = CalibrationPresentation.build(calibration: calibration, now: context.date, calendar: calendar)
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if phone.refreshFailed || phone.setup == nil {
                        Button { Task { await phone.refresh() } } label: {
                            FGGlassPillLabel(text: "重新读取通知设置与校准计划", active: true)
                        }
                        .buttonStyle(FGPressButtonStyle())
                    }
                    if case .active = model.phase, let calibration, calibration.weekdays != nil {
                        ForEach(calibration.invitations.filter { item in
                            guard case .delivered = item.status else { return false }
                            return item.expires > context.date
                        }) { item in
                            answerCard(item)
                        }
                    }
                    phaseHeroCard(model)
                    if model.phase != .notStarted {
                        invitationStatsCard(model)
                        coverageAndReasonsCard(model)
                        if model.phase == .completed { feelingDistributionCard(model) }
                    }
                    if case .active = model.phase {
                        if calibration?.weekdays != nil {
                            permissionCard
                        }
                        exitActionCard
                    } else {
                        permissionCard
                        startSetupCard
                    }
                }
                .disabled(busy)
                .padding(.horizontal, 16)
                .padding(.top, 6)
                .padding(.bottom, 36)
            }
            .refreshable { await phone.refresh() }
            .fgSoftScrollEdges()
        }
        .background(FGSatinBackdrop())
        .toolbar(.visible, for: .navigationBar)
        .navigationTitle("习惯校准计划")
        .navigationBarTitleDisplayMode(.large)
        .alert("校准操作未完成", isPresented: Binding(get: { failure != nil }, set: {
            if !$0 { failure = nil }
        })) {
            Button("好", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
        .task { await phone.refresh() }
        .onChange(of: phone.setup?.care, initial: true) { _, care in
            if let start = care?.quietStartMinute { quietStart = start }
            if let end = care?.quietEndMinute { quietEnd = end }
        }
        .alert("提前退出本次校准？", isPresented: $showExitConfirm) {
            Button("确认退出", role: .destructive) {
                perform { try await phone.exitCalibration() }
            }
            Button("继续保留", role: .cancel) {}
        } message: {
            Text("未作答的邀请将失效。已记录的统计保留至下次开启新计划。")
        }
    }

    private func perform(_ operation: @escaping @MainActor () async throws -> Void) {
        guard !busy else { return }
        busy = true
        failure = nil
        Task {
            defer { busy = false }
            do {
                try await operation()
            } catch {
                failure = error.localizedDescription
                await phone.refresh()
            }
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

                if let days = calibration?.weekdays, let minutes = calibration?.minutes {
                    let names = dayOrder.filter(days.contains).map { calendar.shortWeekdaySymbols[$0 - 1] }
                    Text(names.joined(separator: "、")).font(.subheadline.weight(.semibold))
                    Text("\(clock(minutes.lowerBound)) 至 \(clock(minutes.upperBound))").monospacedDigit()
                } else if case .active = model.phase {
                    Text("本期仍使用手表邀请。退出或期满后可开启手机校准。")
                }

                Text(model.sampleSufficiencyNote)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Text("回答前不会显示自动评估结果。回答不计入周报的下午自评。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func answerCard(_ invitation: StressCalibration.Invitation) -> some View {
        FGCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 14) {
                Text("此刻你感觉压力如何？").font(.headline)
                Text("可在 \(invitation.expires.formatted(date: .omitted, time: .shortened)) 前作答")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach([Feeling.pressureLow, .pressureMid, .pressureHigh], id: \.self) { feeling in
                    Button {
                        perform { try await phone.answerCalibration(invitation.id, value: feeling) }
                    } label: {
                        Text(feeling.descriptor.title)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(FGRecess(cornerRadius: 13))
                    }
                    .buttonStyle(FGPressButtonStyle(scale: 0.97))
                }
                Button("这次略过") {
                    perform { try await phone.answerCalibration(invitation.id, value: nil) }
                }
                .font(.subheadline.weight(.medium))
                .foregroundStyle(FGTheme.inkSecondary)
                .frame(maxWidth: .infinity, minHeight: 36)
            }
        }
    }

    private var permissionCard: some View {
        FGCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 12) {
                Label("手机校准通知", systemImage: "bell").font(.headline)
                switch phone.permission {
                case .unknown:
                    Button { perform { await phone.refresh() } } label: {
                        FGGlassPillLabel(text: "检查通知权限", active: true)
                    }
                    .buttonStyle(FGPressButtonStyle())
                case .undetermined:
                    Button {
                        perform {
                            _ = try await phone.requestPermission()
                            await phone.refresh()
                        }
                    } label: {
                        FGGlassPillLabel(text: "允许通知", active: true)
                    }
                    .buttonStyle(FGPressButtonStyle())
                case .denied, .quiet:
                    Text("需要允许通知和提醒，才能收到校准邀请。").font(.footnote).foregroundStyle(FGTheme.inkSecondary)
                    Button {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                    } label: {
                        FGGlassPillLabel(text: "前往系统通知设置", active: true)
                    }
                    .buttonStyle(FGPressButtonStyle())
                case .allowed:
                    Text("系统已允许提醒").font(.footnote).foregroundStyle(FGTheme.inkSecondary)
                }
                if calibration?.isActive(at: Date()) == true, let setup = phone.setup {
                    Toggle("接收校准邀请", isOn: Binding(get: {
                        setup.care.enabled.contains(.calibration)
                    }, set: { enabled in
                        var setup = setup
                        if enabled { setup.care.enabled.insert(.calibration) }
                        else { setup.care.enabled.remove(.calibration) }
                        perform { try await phone.save(setup) }
                    }))
                    .tint(FGTheme.feelingGreen)
                    .disabled(!phone.permission.fullyAllowed && !setup.care.enabled.contains(.calibration))
                    if let start = setup.care.quietStartMinute, let end = setup.care.quietEndMinute {
                        Text("安静时段 \(clock(start)) 至 \(clock(end))")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text("尚未设置安静时段，邀请已暂停。请在通知与关怀中设置。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    private func timePicker(_ label: String, minutes: Binding<Int>) -> some View {
        DatePicker(label, selection: Binding(get: {
            calendar.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60,
                          second: 0, of: Date()) ?? Date()
        }, set: { date in
            minutes.wrappedValue = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        }), displayedComponents: .hourAndMinute)
    }

    private var scheduleError: String? {
        if weekdays.isEmpty { return "请至少选择一天。" }
        if workStart >= workEnd { return "询问须在当天结束，结束时间应晚于开始时间。" }
        if quietStart == quietEnd { return "安静时段覆盖全天，请调整起止时间。" }
        let overlap = quietStart < quietEnd
            ? workStart < quietEnd && workEnd > quietStart
            : workStart < quietEnd || workEnd > quietStart
        return overlap ? "询问与安静时段重叠，请调整时间。" : nil
    }

    private var startSetupCard: some View {
        FGCard(padding: 18, cornerRadius: 22) {
            VStack(alignment: .leading, spacing: 14) {
                Text("每周询问日").font(.headline)
                Text("所选日期随机安排 1–2 次邀请，不根据估算结果选时。")
                    .font(.caption).foregroundStyle(.secondary)
                HStack(spacing: 4) {
                    ForEach(dayOrder, id: \.self) { day in
                        let selected = weekdays.contains(day)
                        Button {
                            if selected { weekdays.remove(day) } else { weekdays.insert(day) }
                        } label: {
                            Text(calendar.veryShortWeekdaySymbols[day - 1])
                                .font(.subheadline.bold())
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(selected ? FGTheme.onBrand : FGTheme.brand)
                                .background(selected ? FGTheme.brand : FGTheme.recessFill, in: Capsule())
                                .overlay(Capsule().strokeBorder(selected ? Color.clear : FGTheme.hairline, lineWidth: 0.5))
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.94))
                        .accessibilityLabel(calendar.weekdaySymbols[day - 1])
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                timePicker("开始询问", minutes: $workStart)
                timePicker("结束询问", minutes: $workEnd)
                Divider()
                Text("安静时段 · 适用于所有关怀提醒").font(.subheadline.weight(.semibold))
                timePicker("开始安静", minutes: $quietStart)
                timePicker("结束安静", minutes: $quietEnd)
                if let scheduleError {
                    Text(scheduleError).font(.footnote).foregroundStyle(FGTheme.feelingCoral)
                }
                if calibration != nil {
                    Text("重新开始会替换上期报告，并从零计数。").font(.footnote).foregroundStyle(.secondary)
                }
                Toggle("我自愿参加并接收校准邀请", isOn: $consented)
                    .tint(FGTheme.feelingGreen)
                FGSheetPrimaryButton(title: busy ? "处理中…" : "启用 14 天校准") {
                    guard var setup = phone.setup, consented, scheduleError == nil else { return }
                    setup.care.enabled.insert(.calibration)
                    setup.care.quietStartMinute = quietStart
                    setup.care.quietEndMinute = quietEnd
                    perform {
                        try await phone.save(setup)
                        try await phone.startCalibration(consented: consented, weekdays: weekdays,
                                                         minutes: workStart..<workEnd)
                        consented = false
                    }
                }
                .disabled(!consented || scheduleError != nil || phone.setup == nil || !phone.permission.fullyAllowed)
            }
        }
    }

    private var exitActionCard: some View {
        FGCard(padding: 16, cornerRadius: 20) {
            VStack(alignment: .leading, spacing: 10) {
                Text("随时可提前结束")
                    .font(.subheadline.weight(.semibold))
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
                Text("邀请与作答")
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
                    miniStat(label: "待确认", value: "\(model.pending)")
                }

                let unknown = model.planned - model.delivered - model.undelivered - model.pending
                Text("触达未知 \(unknown) 次。仅确认送达但过期未答的邀请算作忽略。")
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
        .background(FGRecess(cornerRadius: 12))
    }
}
#endif
