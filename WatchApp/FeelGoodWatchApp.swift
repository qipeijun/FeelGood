import SwiftUI
import FeelingJournal

@main
struct FeelGoodWatchApp: App {
    @State private var link: WatchLink

    init() {
        let directory = URL.applicationSupportDirectory.appending(path: "FeelGood")
        _link = State(initialValue: WatchLink(directory: directory, journal: FeelingJournal(
            fileURL: directory.appending(path: "feelings.json")
        )))
    }

    var body: some Scene {
        WindowGroup {
            WatchReview(link: link)
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
    }
}

private struct WatchReview: View {
    let link: WatchLink
    @Environment(\.scenePhase) private var scenePhase
    @State private var kind: FeelingKind = .mood

    var body: some View {
        NavigationStack {
            List {
                Section("快记") {
                    Picker("感受", selection: $kind) {
                        ForEach(FeelingKind.allCases) { item in
                            Text(item.title).tag(item)
                        }
                    }
                    ForEach(Feeling.allCases.filter { $0.descriptor.kind == kind }) { value in
                        Button(value.descriptor.title) { link.queue(value) }
                    }
                    if link.pendingCount > 0 {
                        Text("\(link.pendingCount) 条待同步").font(.footnote)
                    }
                    if link.lastError {
                        Text("保存或同步遇到问题，请检查手机连接。").font(.footnote)
                    }
                    if link.pendingCount > 0 || link.lastError {
                        Button("重试同步") { link.retry() }
                    }
                }
                Section("全天睡眠") {
                    if let summary = link.summary {
                        Text(summary.day, format: .dateTime.month().day().weekday())
                        if let total = summary.total {
                            let minutes = Int(total / 60)
                            Text("\(minutes / 60) 小时 \(minutes % 60) 分")
                        } else {
                            Text("暂无记录")
                        }
                        Text("同步于 \(summary.sentAt.formatted(.dateTime.month().day().hour().minute()))")
                            .font(.caption2)
                    } else {
                        Text("等待手机同步")
                    }
                }
            }
            .navigationTitle("好状态")
        }
        .task { link.activate() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { link.retry() }
        }
    }
}
