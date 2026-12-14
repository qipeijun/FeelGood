#if os(iOS)
import SwiftUI
import FeelingJournal

struct SleepReportView: View {
    let date: Date
    let data: ReviewData
    @Environment(\.calendar) private var calendar
    @State private var kind = SleepShare.Kind.night
    @State private var privacy = SleepShare.Privacy()
    @State private var heart = false
    @State private var variability = false
    @State private var readings: NightReadings?
    @State private var retry = 0

    private var lines: [String] {
        let period: SleepPeriod = switch kind {
        case .night: .week7
        case .week: .week
        case .month: .month
        case .change: .fortnight
        }
        let report = SleepTrend(index: data.sleepIndex, schedule: data.preferences.schedule,
                                ending: date, period: period, calendar: calendar)
        var metrics = [String]()
        if heart, let stats = readings?.heart { metrics.append("平均心率 \(Int(stats.average.rounded())) 次/分") }
        if variability, let stats = readings?.hrv { metrics.append("平均 HRV \(Int(stats.average.rounded())) 毫秒") }
        var feeling: String?
        if privacy.morning, case .answered(let answer, _) = try? data.wakingJournal.entry(on: date) {
            feeling = "晨起 · " + answer.label
        }
        var selection = privacy
        selection.measurements = heart || variability
        return SleepShare.lines(report, kind: kind, privacy: selection,
                                body: metrics.isEmpty ? nil : metrics.joined(separator: "\n"), feeling: feeling)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Picker("范围", selection: $kind) {
                ForEach(SleepShare.Kind.allCases, id: \.self) { Text($0.rawValue) }
            }.pickerStyle(.segmented)
            if kind == .night {
                Toggle("显示入睡和起床时间", isOn: $privacy.times)
                Toggle("显示平均心率", isOn: $heart)
                Toggle("显示平均 HRV", isOn: $variability)
                Toggle("显示晨起感受", isOn: $privacy.morning)
                Text("只导出预览中可见的内容，缺测项自动省略。").font(.caption)
            }
            let content = lines
            if content.isEmpty {
                Text(kind == .change ? "近两周需至少 4 对同目标、同类日的记录，且平均缺口减少至少 1 分钟。" : "所选范围暂无可分享的完整记录")
            } else {
                SleepPoster(lines: content).id(content + [String(retry)])
            }
            Button("重新生成") { retry += 1 }
        }
        .onChange(of: kind) { privacy = .init(); heart = false; variability = false }
        .task(id: "\(data.revision)/\(retry)/\(heart)/\(variability)/\(kind.rawValue)") {
            readings = nil
            guard kind == .night, heart || variability else { return }
            let result = await data.nightReadings(on: date, calendar: calendar)
            if !Task.isCancelled { readings = result }
        }
    }
}

private struct SleepPoster: View {
    let lines: [String]
    @State private var image: Image?
    @State private var failed = false

    var body: some View {
        VStack(spacing: 16) {
            if let image {
                image.resizable().scaledToFit().accessibilityLabel(lines.joined(separator: "，"))
                ShareLink(item: image, preview: SharePreview("睡眠报告", image: image)) {
                    Label("分享这张图片", systemImage: "square.and.arrow.up")
                }
            } else if failed { Text("图片生成失败，请重新生成") }
            else { ProgressView() }
        }
        .task {
            let renderer = ImageRenderer(content: poster)
            renderer.scale = 3
            if let result = renderer.uiImage { image = Image(uiImage: result) }
            else { failed = true }
        }
    }

    private var poster: some View {
        VStack(alignment: .leading, spacing: 20) {
            Label("好状态 · 睡眠", systemImage: "moon.stars.fill").font(.headline)
            ForEach(lines.indices, id: \.self) { i in
                Text(lines[i]).font(i == 1 ? .title.bold() : .body).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(28).frame(width: 360, alignment: .leading)
        .foregroundStyle(.white)
        .background(LinearGradient(colors: [.indigo, Color(red: 0.08, green: 0.11, blue: 0.23)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.dynamicTypeSize, .large)
    }
}
#endif
