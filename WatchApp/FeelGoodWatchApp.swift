import SwiftUI
import WatchKit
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

/// watchOS 10+ 原生表冠纵向两页体验：第 1 页聚焦快记，第 2 页聚焦全天睡眠（兼容 S5 / S10）。
private struct WatchReview: View {
    let link: WatchLink

    @Environment(\.scenePhase) private var scenePhase
    @State private var kind: FeelingKind = .pressure
    @State private var highlighted: Feeling?
    @State private var lastSaved: Feeling?
    @State private var lastSavedAt: Date?

    private let brandTeal = Color(red: 0.176, green: 0.831, blue: 0.749)

    private var options: [Feeling] {
        Feeling.allCases.filter { $0.descriptor.kind == kind }
    }

    var body: some View {
        TabView {
            quickLogPage
            sleepSummaryPage
        }
        .tabViewStyle(.verticalPage)
        .task { link.activate() }
        .task(id: lastSavedAt) {
            guard highlighted != nil else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.2)) {
                    highlighted = nil
                }
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { link.retry() }
        }
    }

    private var quickLogPage: some View {
        ScrollView {
            VStack(spacing: 8) {
                HStack(spacing: 4) {
                    ForEach([FeelingKind.pressure, .mood, .energy]) { item in
                        let selected = kind == item
                        Button {
                            WKInterfaceDevice.current().play(.click)
                            kind = item
                        } label: {
                            Text(shortKindTitle(item))
                                .font(.caption2.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .foregroundStyle(selected ? Color.black : Color.secondary)
                                .background(
                                    Capsule()
                                        .fill(selected ? brandTeal : Color.white.opacity(0.12))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }

                VStack(spacing: 6) {
                    ForEach(options) { value in
                        let isRecent = highlighted == value
                        Button {
                            record(value)
                        } label: {
                            HStack(spacing: 8) {
                                Circle()
                                    .fill(dotColor(for: value))
                                    .frame(width: 8, height: 8)
                                Text(value.descriptor.title)
                                    .font(.headline)
                                    .lineLimit(1)
                                Spacer()
                                Image(systemName: isRecent ? "checkmark" : "chevron.right")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(isRecent ? Color.black : Color.secondary)
                            }
                            .padding(.horizontal, 12)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .foregroundStyle(isRecent ? Color.black : Color.white)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(isRecent ? Color.white : Color.white.opacity(0.14))
                            )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(kind.title) \(value.descriptor.title)")
                    }
                }

                syncStatusFooter
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
        }
        .containerBackground(brandTeal.opacity(0.14).gradient, for: .tabView)
    }

    @ViewBuilder
    private var syncStatusFooter: some View {
        if link.pendingCount > 0 || link.lastError {
            VStack(spacing: 6) {
                Text(link.lastError ? "同步受阻，已保存在手表" : "\(link.pendingCount) 条待同步")
                    .font(.caption2)
                    .foregroundStyle(.yellow)
                    .multilineTextAlignment(.center)
                Button("重试同步") {
                    WKInterfaceDevice.current().play(.click)
                    link.retry()
                }
                .font(.caption2.weight(.semibold))
                .tint(brandTeal)
            }
            .padding(.top, 2)
        } else if let saved = lastSaved, let time = lastSavedAt {
            Text("已保存 \(saved.descriptor.title) · \(time.formatted(.dateTime.hour().minute()))")
                .font(.caption2)
                .foregroundStyle(brandTeal)
                .lineLimit(1)
                .padding(.top, 2)
        }
    }

    private var sleepSummaryPage: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("全天睡眠", systemImage: "moon.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(brandTeal)
                Spacer()
            }

            if let summary = link.summary {
                Text(summary.day, format: .dateTime.month().day().weekday())
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                if let parts = DurationFormat.components(summary.total) {
                    HStack(alignment: .firstTextBaseline, spacing: 2) {
                        if parts.hours > 0 {
                            Text("\(parts.hours)")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            Text("小时")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                        Text("\(parts.minutes)")
                            .font(.system(size: 32, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text("分")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                    .minimumScaleFactor(0.75)
                    .lineLimit(1)
                } else {
                    Text("暂无记录")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 4)

                Text("同步于 \(summary.sentAt.formatted(.dateTime.month().day().hour().minute()))")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } else {
                Spacer()
                Text("等待手机同步")
                    .font(.headline)
                    .foregroundStyle(.secondary)
                Text("打开 iPhone 端「好状态」后自动更新全天睡眠。")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.horizontal, 6)
        .padding(.top, 4)
        .containerBackground(Color.blue.opacity(0.16).gradient, for: .tabView)
    }

    private func record(_ value: Feeling) {
        WKInterfaceDevice.current().play(.success)
        link.queue(value)
        withAnimation(.easeOut(duration: 0.16)) {
            highlighted = value
        }
        lastSaved = value
        lastSavedAt = Date()
    }

    private func shortKindTitle(_ item: FeelingKind) -> String {
        switch item {
        case .pressure: "压力"
        case .mood: "心情"
        case .energy: "精力"
        }
    }

    private func dotColor(for feeling: Feeling) -> Color {
        switch feeling {
        case .pressureHigh, .veryLowMood, .tired: Color(red: 0.984, green: 0.573, blue: 0.235)
        case .pressureMid, .lowMood: Color(red: 0.984, green: 0.749, blue: 0.141)
        case .calm, .energyMid: Color(red: 0.580, green: 0.639, blue: 0.722)
        case .pressureLow, .happy: Color(red: 0.290, green: 0.871, blue: 0.502)
        case .veryHappy, .energetic: brandTeal
        }
    }
}
