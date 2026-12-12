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
        _data = State(initialValue: ReviewData(directory: directory))
        let link = WatchLink(directory: directory, journal: journal)
        _watch = State(initialValue: link)
        _phone = State(initialValue: PhoneSetupService(directory: directory, watch: link))
    }

    var body: some Scene {
        WindowGroup {
            JournalView(journal: journal, data: data, watch: watch, history: history)
                .environment(phone)
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
    }
}
