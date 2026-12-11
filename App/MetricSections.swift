import SwiftUI
import FeelingJournal

struct MetricSections: View {
    let data: HealthReview
    let date: Date
    let calendar: Calendar
    let addMeasurement: () -> Void
    let askDelete: (HealthReading) -> Void

    var body: some View {
        Section("体重与体脂") {
            readingRows(for: .weight)
            readingRows(for: .bodyFat)
            averages
            Button("记录体重或体脂率", action: addMeasurement)
        }
        Section("运动与活动") {
            readingRows(for: .steps)
            let workouts = data.workouts.filter { calendar.isDate($0.start, inSameDayAs: date) }
                .sorted { $0.start < $1.start }
            ForEach(workouts) { workout in
                VStack(alignment: .leading, spacing: 4) {
                    Text(workout.title).font(.headline)
                    Text(workout.start, format: .dateTime.hour().minute())
                    Text("\(Int(workout.duration / 60)) 分钟 · \(workout.source)")
                }
                .accessibilityElement(children: .combine)
            }
            if workouts.isEmpty { Text("暂无训练记录").foregroundStyle(.secondary) }
        }
        Section("生理记录") {
            readingRows(for: .hrv)
            readingRows(for: .restingHeartRate)
            readingRows(for: .heartRate)
        }
    }

    @ViewBuilder private func readingRows(for metric: HealthMetric) -> some View {
        let readings = data.readings.filter {
            $0.metric == metric && calendar.isDate($0.date, inSameDayAs: date)
        }.sorted { $0.date < $1.date }
        if readings.isEmpty {
            LabeledContent(metric.title, value: "暂无记录")
        }
        ForEach(readings) { value in
            VStack(alignment: .leading, spacing: 4) {
                Text("\(metric.title) · \(value.value.formatted(.number.precision(.fractionLength(0...2)))) \(metric.unit)")
                    .font(.headline)
                Text(value.date, format: .dateTime.hour().minute()).font(.caption)
                Text(value.source + (value.isManual ? " · 手工录入" : ""))
                    .font(.caption).foregroundStyle(.secondary)
                if let reference = data.cardiacReference(for: value, calendar: calendar) {
                    Text("近 28 天同来源相近时段中位数 \(reference.median.formatted(.number.precision(.fractionLength(0...1)))) \(metric.unit) · \(reference.count) 天")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            .accessibilityElement(children: .combine)
            .swipeActions {
                if value.sourceKey == "feelgood-manual" {
                    Button("删除", role: .destructive) { askDelete(value) }
                }
            }
        }
    }

    @ViewBuilder private var averages: some View {
        let sources = Dictionary(grouping: data.readings.filter { $0.metric == .weight }, by: \.sourceKey)
        ForEach(sources.keys.sorted(), id: \.self) { key in
            if let result = data.weightAverage(endingOn: date, sourceKey: key, calendar: calendar),
               let title = sources[key]?.first?.source {
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(title) · 七日均线")
                    Text("\(result.average.formatted(.number.precision(.fractionLength(1)))) kg · \(result.count)/7 天")
                        .font(.caption).foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct MeasurementEditor: View {
    let date: Date
    let save: (HealthReading) throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var metric: HealthMetric = .weight
    @State private var value = ""
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Picker("指标", selection: $metric) {
                    ForEach([HealthMetric.weight, .bodyFat]) { metric in
                        Text(metric.title).tag(metric)
                    }
                }
                TextField(metric.unit, text: $value)
                    .keyboardType(.decimalPad)
                LabeledContent("日期") { Text(date, format: .dateTime.year().month().day()) }
            }
            .navigationTitle("补记测量")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("取消") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存") {
                        guard let reading else { return }
                        do { try save(reading); dismiss() } catch { failed = true }
                    }
                    .disabled(reading == nil)
                }
            }
            .alert("测量记录未保存", isPresented: $failed) {
                Button("好", role: .cancel) {}
            }
        }
    }

    private var reading: HealthReading? {
        guard let amount = try? Double(value, format: .number) else { return nil }
        let result = HealthReading(id: UUID().uuidString, metric: metric, date: date, value: amount,
                                   source: "本人记录", sourceKey: "feelgood-manual", isManual: true)
        return result.isValid ? result : nil
    }
}
