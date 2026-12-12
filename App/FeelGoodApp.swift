import SwiftUI
import FeelingJournal

@main
struct FeelGoodApp: App {
    private let journal: FeelingJournal
    private let history: ReportHistory
    @State private var data: ReviewData
    @State private var watch: WatchLink
    @State private var phone: PhoneSetupService

    init() {
        let directory = URL.applicationSupportDirectory.appending(path: "FeelGood")
        let journal = FeelingJournal(fileURL: directory.appending(path: "feelings.json"))
        self.journal = journal
        history = ReportHistory(fileURL: directory.appending(path: "reports.json"))
        let review = ReviewData(directory: directory)
        _data = State(initialValue: review)
        let link = WatchLink(directory: directory, journal: journal)
        _watch = State(initialValue: link)
        _phone = State(initialValue: PhoneSetupService(directory: directory, watch: link))
        // 后台唤醒可能没有可见窗口，不能依赖页面出现才注册观察者。
        review.onStressChange = { [weak link] in
            do {
                try await link?.refreshStress(calendar: .current, recovery: StressUIConfig.provisionalRecovery)
            } catch {
                Diagnostics.failure("后台压力观察刷新失败", batch: UUID(), error: error)
            }
        }
        review.observe(calendar: .current)
    }

    var body: some Scene {
        WindowGroup {
            JournalView(journal: journal, data: data, watch: watch, history: history)
                .environment(phone)
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
    }
}
