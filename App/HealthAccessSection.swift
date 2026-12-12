#if os(iOS)
import SwiftUI
import FeelingJournal

struct HealthAccessSection: View {
    let data: ReviewData
    let authorize: () async -> Void
    let refresh: () async -> Void

    @Environment(\.calendar) private var calendar
    @State private var refreshing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            FGCard(padding: 16, cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 12) {
                    Label("读取权限", systemImage: "heart.text.square.fill")
                        .font(.headline)
                        .foregroundStyle(FGTheme.brand)
                    Text("只读取你选择的睡眠、活动、身体测量和心脏数据，用于本机回顾与压力分析。手填记录独立保留。")
                        .font(.subheadline)
                    if data.canReadHealth {
                        actions
                        Text(backgroundStatus)
                    } else {
                        Text("此设备的苹果健康不可用。仍可手填或查阅已有记录。")
                    }
                    if data.storageFailed {
                        Text("本地资料未能完整读取或保存，请解锁后重新读取。")
                            .foregroundStyle(FGTheme.feelingAmber)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            FGCard(padding: 16, cornerRadius: 22) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("近 28 天 · 苹果健康记录")
                        .font(.subheadline.weight(.semibold))
                        .padding(.bottom, 6)
                    ForEach(HealthItem.all, id: \.self) { item in
                        Divider().opacity(0.45)
                        detail(item)
                    }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var actions: some View {
        let busy = data.requestingHealthAccess || refreshing || data.loading
        if data.canRequestHealthAccess {
            Text("在系统弹窗中打开想要读取的项目，再点「允许」。不需要的项目可以保持关闭。")
            FGSheetPrimaryButton(title: data.requestingHealthAccess ? "正在连接" : "选择读取项目",
                                 icon: "heart.fill", isDisabled: busy) {
                Task { await authorize() }
            }
        }
        if let error = data.authorizationError {
            Text("授权请求未完成：\(error)")
                .foregroundStyle(FGTheme.feelingAmber)
        }
        HealthPermissionGuide()
        if !data.canRequestHealthAccess {
            Text("系统不会告知哪些项目被拒绝。没有读到记录，也可能是这段时间没有数据。")
        }
        if !data.quality.failed.isEmpty {
            Text("有 \(data.quality.failed.count) 项读取失败。相应项目仅保留此前的记录。")
                .foregroundStyle(FGTheme.feelingAmber)
        }
        if !data.canRequestHealthAccess || data.hasLocalSnapshot {
            refreshButton.disabled(busy)
        }
    }

    private var refreshButton: some View {
        Button {
            refreshing = true
            Task {
                await refresh()
                refreshing = false
            }
        } label: {
            HStack {
                if refreshing || data.loading {
                    ProgressView().controlSize(.small)
                    Text("正在读取")
                } else {
                    Label("重新读取", systemImage: "arrow.clockwise")
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(FGTheme.brand)
            .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(FGPressButtonStyle())
    }

    private var backgroundStatus: String {
        let registrations = data.backgroundRegistration
        if registrations.values.contains(false) { return "部分后台更新不可用，回到前台时会补查。" }
        guard registrations.count == HealthItem.all.count else { return "后台更新状态尚未确认。" }
        return "后台更新已注册，实际更新时间由系统决定。"
    }

    private func detail(_ item: HealthItem) -> some View {
        let today = calendar.startOfDay(for: Date())
        let start = calendar.date(byAdding: .day, value: -27, to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? Date()
        let count = data.health.coveredDays(item, in: start..<end, calendar: calendar)
        let failed = data.quality.failed.contains(item)
        let success = data.quality.lastSuccess[item]
        return DisclosureGroup {
            VStack(alignment: .leading, spacing: 6) {
                Text(success.map { "上次读取成功 · \(stamp($0))" } ?? "上次成功读取时间未知")
                sources(item)
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 10)
        } label: {
            HStack {
                Text(title(item)).font(.subheadline)
                Spacer()
                if failed {
                    Text("读取失败").foregroundStyle(FGTheme.feelingAmber)
                } else if count > 0 {
                    Text(success == nil ? "历史 · \(count) 天" : "\(count) 天").foregroundStyle(.secondary)
                } else {
                    Text(success == nil ? "尚无读取结果" : "暂无可读记录").foregroundStyle(.secondary)
                }
            }
            .font(.caption)
            .frame(minHeight: 44)
        }
        .tint(FGTheme.brand)
    }

    private func title(_ item: HealthItem) -> String {
        switch item {
        case .sleep: "睡眠"
        case .workouts: "训练"
        case .metric(let metric): metric.title
        }
    }

    @ViewBuilder private func sources(_ item: HealthItem) -> some View {
        switch item {
        case .sleep:
            if let row = data.health.sleep.max(by: { $0.end < $1.end }) {
                source(row.source, at: row.end, id: row.id.uuidString)
            }
        case .workouts:
            if let row = data.health.workouts.max(by: { $0.start < $1.start }) {
                source(row.source, at: row.start, id: row.id.uuidString)
            }
        case .metric(let metric):
            ForEach(latest(metric)) { row in
                source(row.isManual ? "手填 · \(row.source)" : row.source, at: row.date, id: row.id)
            }
        }
    }

    /// 心率和步数的日汇总锚点不是采样时间，只显示单独查询的原始样本。
    private func latest(_ metric: HealthMetric) -> [HealthReading] {
        var rows = data.manual.filter { $0.metric == metric }
        if metric == .heartRate || metric == .steps {
            rows += data.quality.latestBySource[metric] ?? []
        } else {
            rows += data.health.readings.filter { $0.metric == metric }
        }
        return Dictionary(grouping: rows, by: \.sourceKey).values.compactMap {
            $0.max { $0.date < $1.date }
        }.sorted { $0.date > $1.date }
    }

    @ViewBuilder private func source(_ name: String, at date: Date, id: String) -> some View {
        Text("\(name.isEmpty ? "来源未知" : name) · \(stamp(date))").foregroundStyle(.primary)
        if let receipt = data.quality.receipts[id] {
            Text("首次读取 · \(stamp(receipt.at)) · \(receipt.observer ? "系统通知更新" : "主动查询")")
        }
    }

    private func stamp(_ date: Date) -> String {
        date.formatted(date: .numeric, time: .standard)
    }
}

struct HealthPermissionGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("没弹窗或想修改权限？").font(.subheadline.weight(.semibold))
                .foregroundStyle(FGTheme.brand)
            Text("打开 iPhone「健康」App，点右上角头像，在「隐私」下进入「App 和服务」（或「App」），选择「好状态」。")
            Text("打开需要的读取开关，回到好状态会自动更新。")
        }
        .font(.caption)
        .foregroundStyle(FGTheme.inkSecondary)
    }
}
#endif
