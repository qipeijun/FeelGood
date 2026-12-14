#if os(iOS)
import SwiftUI
import FeelingJournal

/// 午睡管理与补记面板：区分自动记录、待确认卧床与手动补记，不改变主睡眠统计口径。
struct NapAnalysis: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @State private var editing: Nap?
    @State private var failed = false
    private var sleep: SleepDay { data.sleep(on: date, calendar: calendar) }

    private func perform(_ update: () throws -> Void) {
        do { try update(); failed = false } catch { failed = true }
    }

    var body: some View {
        let dismissedSamples = data.health.sleep.filter { sample in
            data.preferences.edits.dismissed.contains(sample.id) && calendar.isDate(sample.end, inSameDayAs: date)
        }

        VStack(alignment: .leading, spacing: 14) {
            // 顶部两列统计槽
            VStack(alignment: .leading, spacing: 10) {
                FGStatFooterGrid(
                    cells: [
                        .init(label: "全天睡眠", value: FGCompactFormat.duration(sleep.totalDuration)),
                        .init(label: "午睡合计", value: FGCompactFormat.duration(sleep.observedNapDuration))
                    ],
                    topBordered: false
                )
                Text("重叠时段只计一次，待确认的卧床记录暂不计入全天睡眠。")
                    .font(.system(size: 11.5))
                    .foregroundStyle(FGTheme.inkTertiary)
            }
            .padding(14)
            .background(FGRecess(cornerRadius: 16))

            // 补记午睡主动作
            Button {
                let end = min(Date(), date.addingTimeInterval(14 * 3600))
                editing = Nap(start: end.addingTimeInterval(-1200), end: end, source: "手动补记", status: .confirmed)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "plus.circle.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text("补记午睡")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(FGTheme.onBrand)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(FGTheme.brand))
            }
            .buttonStyle(FGPressButtonStyle(scale: 0.97))

            if failed {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 12))
                        .foregroundStyle(FGTheme.feelingAmber)
                    Text("操作失败，请重试")
                        .font(.system(size: 12.5))
                        .foregroundStyle(FGTheme.feelingAmber)
                }
            }

            // 自动记录午睡
            ForEach(sleep.automaticNaps, id: \.self) { interval in
                let samples = sleep.samples.filter {
                    $0.start < interval.end && $0.end > interval.start && $0.phase != .inBed && $0.phase != .awake
                }
                if let first = samples.first {
                    let source = samples.contains { $0.source == "本人修正" } ? "含本人修正" : "自动记录"
                    NapDetail(id: first.id, interval: interval, source: source, data: data)
                }
            }

            // 待确认 & 已确认午睡
            ForEach(sleep.naps) { nap in
                let span = DateInterval(start: nap.start, end: nap.end)
                if nap.status == .pending {
                    VStack(alignment: .leading, spacing: 11) {
                        HStack(spacing: 8) {
                            SemanticBadge(text: "待确认", tint: FGTheme.feelingAmber, isEmphasized: true)
                            Text(nap.source)
                                .font(.system(size: 12.5))
                                .foregroundStyle(FGTheme.inkSecondary)
                                .lineLimit(1)
                            Spacer()
                            Text(DurationFormat.text(span.duration))
                                .font(.system(size: 13, weight: .semibold, design: .rounded))
                                .foregroundStyle(FGTheme.brand)
                                .monospacedDigit()
                        }

                        Text(span.sleepRange)
                            .font(.system(size: 14.5, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                            .monospacedDigit()

                        HStack(spacing: 9) {
                            Button {
                                var confirmed = nap
                                confirmed.status = .confirmed
                                perform { try data.saveNap(confirmed, calendar: calendar) }
                            } label: {
                                Text("确认睡着")
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(FGTheme.onBrand)
                                    .frame(maxWidth: .infinity, minHeight: 38)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(FGTheme.brand))
                            }
                            .buttonStyle(FGPressButtonStyle(scale: 0.96))

                            Button {
                                perform {
                                    try data.updateSleep(calendar: calendar) { $0.edits.dismissed.insert(nap.id) }
                                    if data.naps.contains(where: { $0.id == nap.id }) {
                                        try data.deleteNap(nap.id, calendar: calendar)
                                    }
                                }
                            } label: {
                                Text("并非睡眠")
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(FGTheme.inkSecondary)
                                    .frame(maxWidth: .infinity, minHeight: 38)
                                    .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(FGTheme.pillFill))
                                    .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                            }
                            .buttonStyle(FGPressButtonStyle(scale: 0.96))
                        }
                    }
                    .padding(14)
                    .background(FGRecess(cornerRadius: 15))
                    .overlay(
                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                            .strokeBorder(FGTheme.feelingAmber.opacity(0.28), lineWidth: 0.7)
                    )
                } else {
                    let duration = data.sleepIndex.confirmedDuration(of: nap)
                    let candidate = data.health.sleep.contains { $0.id == nap.id && $0.phase == .inBed }
                    VStack(alignment: .leading, spacing: 10) {
                        NapDetail(id: nap.id, interval: span, source: nap.source, data: data, duration: duration)
                            .id(span)

                        if duration < span.duration {
                            Text("已扣除本人修正的清醒时段 " + DurationFormat.text(span.duration - duration))
                                .font(.system(size: 11.5))
                                .foregroundStyle(FGTheme.inkSecondary)
                                .padding(.horizontal, 4)
                        }

                        HStack(spacing: 10) {
                            Button {
                                editing = nap
                            } label: {
                                Label("改时", systemImage: "clock")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(FGTheme.brand)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(FGTheme.recessFill))
                                    .overlay(Capsule().strokeBorder(FGTheme.hairline, lineWidth: 0.5))
                            }
                            .buttonStyle(FGPressButtonStyle(scale: 0.95))

                            Button(role: .destructive) {
                                perform { try data.deleteNap(nap.id, calendar: calendar) }
                            } label: {
                                Text(candidate ? "取消确认" : "删除")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .foregroundStyle(FGTheme.feelingCoral)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(Capsule().fill(FGTheme.feelingCoral.opacity(0.11)))
                            }
                            .buttonStyle(FGPressButtonStyle(scale: 0.95))

                            Spacer()
                        }
                        .padding(.horizontal, 2)
                    }
                }
            }

            // 已忽略卧床的恢复入口
            if !dismissedSamples.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("已忽略的卧床片段")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(FGTheme.inkTertiary)
                    ForEach(dismissedSamples) { sample in
                        Button {
                            perform { try data.updateSleep(calendar: calendar) { $0.edits.dismissed.remove(sample.id) } }
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 11.5, weight: .semibold))
                                Text("恢复待确认 · \(sample.start.sleepTime) – \(sample.end.sleepTime)")
                                    .font(.system(size: 12.5, weight: .medium))
                                    .monospacedDigit()
                                Spacer()
                            }
                            .foregroundStyle(FGTheme.inkSecondary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 10)
                            .background(FGRecess(cornerRadius: 12))
                        }
                        .buttonStyle(FGPressButtonStyle(scale: 0.97))
                    }
                }
            }

            // 随后一晚入睡对照
            if let next = calendar.date(byAdding: .day, value: 1, to: date),
               let night = data.sleep(on: next, calendar: calendar).night {
                HStack(spacing: 8) {
                    Image(systemName: "moon.stars")
                        .font(.system(size: 12))
                        .foregroundStyle(FGTheme.inkTertiary)
                    Text("随后一晚 · \(night.interval.start.sleepDate) \(night.interval.start.sleepTime) 入睡")
                        .font(.system(size: 12.5))
                        .foregroundStyle(FGTheme.inkSecondary)
                        .monospacedDigit()
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .background(FGRecess(cornerRadius: 13))
            }
        }
        .sheet(item: $editing) { nap in
            NapEditor(date: date, initial: nap) { start, end in
                try data.saveNap(Nap(id: nap.id, start: start, end: end, source: nap.source, status: .confirmed), calendar: calendar)
            }
        }
    }
}

private struct NapDetail: View {
    let id: UUID
    let interval: DateInterval
    let source: String
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    var duration: TimeInterval? = nil
    @State private var measurements: NightReadings?
    @State private var failed = false

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: 10) {
                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)

                if let measurements {
                    ForEach([HealthMetric.heartRate, .hrv], id: \.self) { metric in
                        if measurements.failed.contains(metric) {
                            Text(metric.title + "读取失败，请重新展开")
                                .font(.system(size: 12))
                                .foregroundStyle(FGTheme.feelingAmber)
                        } else {
                            let before = measurements.before.last { $0.metric == metric }
                            let after = measurements.after.first { $0.metric == metric }
                            VStack(alignment: .leading, spacing: 3) {
                                if let before {
                                    Text("睡前 " + point(before))
                                }
                                if let after {
                                    Text("醒后 " + point(after))
                                }
                                if before == nil && after == nil {
                                    Text("前后 30 分钟暂无" + metric.title)
                                        .foregroundStyle(FGTheme.inkTertiary)
                                }
                            }
                            .font(.system(size: 12))
                            .foregroundStyle(FGTheme.inkSecondary)
                            .monospacedDigit()
                        }
                    }
                } else {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.8).tint(FGTheme.brand)
                        Text("正在读取前后 30 分钟心率与 HRV…")
                            .font(.system(size: 12))
                            .foregroundStyle(FGTheme.inkTertiary)
                    }
                }

                Rectangle().fill(FGTheme.hairline).frame(height: 0.5)

                energy("睡前精力", \.beforeNap)
                energy("醒后精力", \.afterNap)

                if failed {
                    Text("精力未保存，请重试")
                        .font(.system(size: 12))
                        .foregroundStyle(FGTheme.feelingAmber)
                }
            }
            .padding(.top, 8)
            .task(id: data.revision) {
                let result = await data.rawSleepReadings(interval)
                if !Task.isCancelled { measurements = result }
            }
        } label: {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(interval.sleepRange)
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(FGTheme.brand)
                            .monospacedDigit()
                        SemanticBadge(text: source)
                    }
                    Text("午睡 \(DurationFormat.text(duration ?? interval.duration))")
                        .font(.system(size: 12))
                        .foregroundStyle(FGTheme.inkSecondary)
                        .monospacedDigit()
                }
                Spacer()
            }
        }
        .tint(FGTheme.inkTertiary)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(FGRecess(cornerRadius: 15))
    }

    private func point(_ reading: HealthReading) -> String {
        "\(reading.date.sleepTime) · \(reading.metric.title) \(Int(reading.value.rounded())) \(reading.metric.unit)"
    }

    private func energy(_ title: String, _ key: WritableKeyPath<SleepPreferences, [UUID: WakingFeeling]>) -> some View {
        HStack {
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(FGTheme.brand)
            Spacer()
            Picker(title, selection: Binding(get: { data.preferences[keyPath: key][id] }, set: { value in
                do {
                    try data.updateSleep(calendar: calendar) { $0[keyPath: key][id] = value }
                    failed = false
                } catch { failed = true }
            })) {
                Text("未填写").tag(WakingFeeling?.none)
                ForEach(WakingFeeling.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
            }
            .labelsHidden()
            .tint(FGTheme.inkSecondary)
        }
    }
}
#endif
