import SwiftUI
import FeelingJournal

@main
struct FeelGoodApp: App {
    private let journal = FeelingJournal(fileURL: URL.applicationSupportDirectory
        .appending(path: "FeelGood")
        .appending(path: "feelings.json"))

    var body: some Scene {
        WindowGroup {
            JournalView(journal: journal)
                .environment(\.locale, Locale(identifier: "zh_CN"))
        }
    }
}
