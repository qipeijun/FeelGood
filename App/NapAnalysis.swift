#if os(iOS)
import SwiftUI
import FeelingJournal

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
        VStack(alignment: .leading, spacing: 14) {
            LabeledContent("全天睡眠", value: DurationFormat.text(sleep.totalDuration))
            LabeledContent("午睡合计", value: DurationFormat.text(sleep.observedNapDuration))
            Text("重叠时段只计一次，待确认的卧床记录暂不计入。").font(.caption)
            Button("补记午睡") {
                let end = min(Date(), date.addingTimeInterval(14 * 3600))
                editing = Nap(start: end.addingTimeInterval(-1200), end: end, source: "手动补记", status: .confirmed)
            }
            if failed { Text("操作失败，请重试") }
            ForEach(sleep.automaticNaps, id: \.self) { interval in
                let samples = sleep.samples.filter { $0.start < interval.end && $0.end > interval.start && $0.phase != .inBed && $0.phase != .awake }
                if let first = samples.first {
                    let source = samples.contains { $0.source == "本人修正" } ? "含本人修正" : "自动记录"
                    NapDetail(id: first.id, interval: interval, source: source, data: data)
                }
            }
            ForEach(sleep.naps) { nap in
                let span = DateInterval(start: nap.start, end: nap.end)
                Divider()
                if nap.status == .pending {
                    Text("待确认 · " + nap.source + " " + span.sleepRange)
                    HStack {
                        Button("确认睡着") {
                            var confirmed = nap
                            confirmed.status = .confirmed
                            perform { try data.saveNap(confirmed, calendar: calendar) }
                        }
                        Button("并非睡眠") {
                            perform {
                                try data.updateSleep(calendar: calendar) { $0.edits.dismissed.insert(nap.id) }
                                if data.naps.contains(where: { $0.id == nap.id }) { try data.deleteNap(nap.id, calendar: calendar) }
                            }
                        }
                    }
                } else {
                    let duration = data.sleepIndex.confirmedDuration(of: nap)
                    NapDetail(id: nap.id, interval: span, source: nap.source, data: data, duration: duration).id(span)
                    if duration < span.duration {
                        Text("已扣除本人修正的清醒时段 " + DurationFormat.text(span.duration - duration)).font(.caption)
                    }
                    HStack {
                        Button("改时") { editing = nap }
                        let candidate = data.health.sleep.contains { $0.id == nap.id && $0.phase == .inBed }
                        Button(candidate ? "取消确认" : "删除", role: .destructive) {
                            perform { try data.deleteNap(nap.id, calendar: calendar) }
                        }
                    }
                }
            }
            ForEach(data.health.sleep.filter { sample in
                data.preferences.edits.dismissed.contains(sample.id) && calendar.isDate(sample.end, inSameDayAs: date)
            }) { sample in
                Button("恢复待确认 · " + sample.start.sleepTime + " – " + sample.end.sleepTime) {
                    perform { try data.updateSleep(calendar: calendar) { $0.edits.dismissed.remove(sample.id) } }
                }
            }
            if let next = calendar.date(byAdding: .day, value: 1, to: date),
               let night = data.sleep(on: next, calendar: calendar).night {
                Text("随后一晚 · " + night.interval.start.sleepDate + " " + night.interval.start.sleepTime + " 入睡")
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
        DisclosureGroup(source + " · " + interval.sleepRange + " · " + DurationFormat.text(duration ?? interval.duration)) {
            VStack(alignment: .leading, spacing: 10) {
                if let measurements {
                    ForEach([HealthMetric.heartRate, .hrv], id: \.self) { metric in
                        if measurements.failed.contains(metric) {
                            Text(metric.title + "读取失败，请重新展开")
                        } else {
                            let before = measurements.before.last { $0.metric == metric }
                            let after = measurements.after.first { $0.metric == metric }
                            if let before { Text("睡前 " + point(before)) }
                            if let after { Text("醒后 " + point(after)) }
                            if before == nil && after == nil { Text("前后 30 分钟暂无" + metric.title) }
                        }
                    }
                } else { ProgressView() }
                energy("睡前精力", \.beforeNap)
                energy("醒后精力", \.afterNap)
                if failed { Text("精力未保存，请重试") }
            }.font(.subheadline)
                .task(id: data.revision) {
                    let result = await data.rawSleepReadings(interval)
                    if !Task.isCancelled { measurements = result }
                }
        }
    }

    private func point(_ reading: HealthReading) -> String {
        "\(reading.date.sleepTime) · \(reading.metric.title) \(Int(reading.value.rounded())) \(reading.metric.unit)"
    }

    private func energy(_ title: String, _ key: WritableKeyPath<SleepPreferences, [UUID: WakingFeeling]>) -> some View {
        Picker(title, selection: Binding(get: { data.preferences[keyPath: key][id] }, set: { value in
            do {
                try data.updateSleep(calendar: calendar) { $0[keyPath: key][id] = value }
                failed = false
            } catch { failed = true }
        })) {
            Text("未填写").tag(WakingFeeling?.none)
            ForEach(WakingFeeling.allCases, id: \.self) { Text($0.label).tag(Optional($0)) }
        }
    }
}
#endif
