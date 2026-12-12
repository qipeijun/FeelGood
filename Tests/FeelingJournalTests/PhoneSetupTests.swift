import Foundation
import Testing
import FeelingJournal

struct PhoneSetupTests {
    @Test func skipSurvivesRelaunchAndNeverGrantsPermission() throws {
        let url = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let store = LocalFile<PhoneSetup>(url.appending(path: "setup.json"))
        defer { try? FileManager.default.removeItem(at: url) }
        var setup = PhoneSetup()
        #expect(setup.showIntroduction(existingRecords: false))
        #expect(!setup.showIntroduction(existingRecords: true))
        setup.introductionDismissed = true
        try store.save(setup)
        let restored = try #require(try store.load())
        #expect(!restored.showIntroduction(existingRecords: false))
        #expect(restored.care.enabled.isEmpty)
        #expect(PhonePermission.denied.openSettings)
        #expect(!PhonePermission.undetermined.openSettings)
        #expect(!PhonePermission.quiet.fullyAllowed)
    }
}
