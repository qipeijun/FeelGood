import Foundation
import Testing
import FeelingJournal

struct FeelingJournalTests {
    @Test func reopeningFindsOriginalFeelingOnItsOccurrenceDay() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Singapore"))
        let happened = try #require(calendar.date(from: DateComponents(
            year: 2026, month: 12, day: 9, hour: 15, minute: 20
        )))
        let recorded = try #require(calendar.date(byAdding: .day, value: 1, to: happened))
        let entry = FeelingEntry(
            feeling: .pressureHigh, occurredAt: happened, recordedAt: recorded,
            note: "开会前有点紧张"
        )
        let file = folder.appending(path: "journal.json")
        let journal = FeelingJournal(fileURL: file)
        try journal.save(entry)

        let reopened = FeelingJournal(fileURL: file)
        #expect(try reopened.entries(on: happened, calendar: calendar) == [entry])
        #expect(try reopened.entries(on: recorded, calendar: calendar).isEmpty)
        #expect(entry.source == .iPhoneSelfReport)
    }

    @Test func anEmptyJournalCanSaveAndReviewMultipleFeelingsInOrder() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let journal = FeelingJournal(fileURL: folder.appending(path: "journal.json"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let midnight = calendar.startOfDay(for: Date(timeIntervalSince1970: 1_800_000_000))
        let first = FeelingEntry(
            feeling: .calm, occurredAt: midnight.addingTimeInterval(60),
            recordedAt: midnight.addingTimeInterval(180), note: ""
        )
        let second = FeelingEntry(
            feeling: .tired, occurredAt: midnight.addingTimeInterval(120),
            recordedAt: midnight.addingTimeInterval(150), note: "  想休息\n散步后再看看  "
        )
        #expect(try journal.entries(on: midnight, calendar: calendar).isEmpty)
        try journal.save(second)
        try journal.save(first)
        try journal.save(first)
        #expect(try journal.entries(on: midnight, calendar: calendar) == [first, second])
    }

    @Test func aReadFailureDoesNotOverwriteExistingData() throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let damagedData = Data("损坏的记录".utf8)
        try damagedData.write(to: file)
        let journal = FeelingJournal(fileURL: file)
        let now = Date()
        let entry = FeelingEntry(feeling: .happy, occurredAt: now, recordedAt: now, note: "")

        #expect(throws: DecodingError.self) { try journal.entries(on: now, calendar: .current) }
        #expect(throws: DecodingError.self) { try journal.save(entry) }
        #expect(try Data(contentsOf: file) == damagedData)
    }
}
