import SwiftUI
import FeelingJournal

@main
struct FeelGoodApp: App {
    private let journal: FeelingJournal
    private let history: ReportHistory
    @State private var data: ReviewData
    @State private var watch: WatchLink

    init() {
        let directory = URL.applicationSupportDirectory.appending(path: "FeelGood")
        let journal = FeelingJournal(fileURL: directory.appending(path: "feelings.json"))
        self.journal = journal
        history = ReportHistory(fileURL: directory.appending(path: "reports.json"))
        _data = State(initialValue: ReviewData(directory: directory))
        _watch = State(initialValue: WatchLink(directory: directory, journal: journal))
    }

    var body: some Scene {
        WindowGroup {
            JournalView(journal: journal, data: data, watch: watch, history: history)
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
    }
}
