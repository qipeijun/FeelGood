import FeelingJournal
import Testing

struct TabBarScrollPolicyTests {
    @Test func shortReturnDoesNotDependOnAbsoluteOffset() {
        let policy = TabBarScrollPolicy()
        #expect(policy.scrolled(from: 101, to: 97).keepExpanded)
        #expect(policy.scrolled(from: 103, to: 99).keepExpanded)
        #expect(!policy.scrolled(from: 120.1, to: 119.9).keepExpanded)
    }

    @Test func reachingTopAlwaysExpands() {
        #expect(TabBarScrollPolicy().scrolled(from: 3, to: 0).keepExpanded)
    }

    @Test func slowReturnAccumulatesUntilDirectionChanges() {
        let partial = TabBarScrollPolicy().scrolled(from: 101, to: 100).scrolled(from: 100, to: 98)
        #expect(!partial.keepExpanded)
        let expanded = partial.scrolled(from: 98, to: 97)
        #expect(expanded.keepExpanded)
        #expect(!expanded.scrolled(from: 97, to: 110).keepExpanded)
        let reversed = partial.scrolled(from: 98, to: 99)
        #expect(!reversed.scrolled(from: 99, to: 97).keepExpanded)
    }
}
