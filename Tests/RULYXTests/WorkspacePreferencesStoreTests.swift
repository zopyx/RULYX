@testable import RULYX
import XCTest

@MainActor
final class WorkspacePreferencesStoreTests: XCTestCase {
    private nonisolated(unsafe) var defaults: UserDefaults!
    private nonisolated(unsafe) var suiteName: String!

    override nonisolated func setUp() {
        super.setUp()
        let suiteName = "WorkspacePreferencesTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        self.suiteName = suiteName
        self.defaults = defaults
    }

    override nonisolated func tearDown() {
        let suiteName = suiteName
        let defaults = defaults
        if let suiteName {
            defaults?.removePersistentDomain(forName: suiteName)
        }
        self.defaults = nil
        self.suiteName = nil
        super.tearDown()
    }

    func testInitialState() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        XCTAssertTrue(store.savedSearches.isEmpty)
        XCTAssertTrue(store.recentSearches.isEmpty)
        XCTAssertEqual(store.selectedTab, .triage)
        XCTAssertEqual(store.lastProfileQuery, "")
    }

    func testSaveProfileSearch() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        store.saveProfileSearch("safety")
        XCTAssertEqual(store.savedSearches.count, 1)
        XCTAssertEqual(store.savedSearches[0].query, "safety")
    }

    func testSaveProfileSearchTrimsWhitespace() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        store.saveProfileSearch("  safety  ")
        XCTAssertEqual(store.savedSearches[0].query, "safety")
    }

    func testSaveProfileSearchEmptyIgnored() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        store.saveProfileSearch("  ")
        XCTAssertTrue(store.savedSearches.isEmpty)
    }

    func testSaveProfileSearchDeduplicates() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        store.saveProfileSearch("safety")
        store.saveProfileSearch("SAFETY")
        XCTAssertEqual(store.savedSearches.count, 1)
    }

    func testDeleteSavedSearch() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        store.saveProfileSearch("test")
        let saved = store.savedSearches[0]
        store.deleteSavedSearch(saved)
        XCTAssertTrue(store.savedSearches.isEmpty)
    }

    func testNoteRecentSearch() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        store.noteRecentSearch("alice.bsky.social")
        XCTAssertEqual(store.recentSearches.count, 1)
        XCTAssertEqual(store.recentSearches[0].query, "alice.bsky.social")
    }

    func testNoteRecentSearchDeduplicates() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        store.noteRecentSearch("test")
        store.noteRecentSearch("test")
        XCTAssertEqual(store.recentSearches.count, 1)
    }

    func testRecentSearchLimit() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        for i in 0 ..< 15 {
            store.noteRecentSearch("search\(i)")
        }
        XCTAssertEqual(store.recentSearches.count, 12)
    }

    func testNoteRecentSearchUpdatesSavedSearchTimestamp() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        store.saveProfileSearch("safety")
        let saved = store.savedSearches[0]
        let oldDate = saved.lastUsedAt
        store.noteRecentSearch("safety")
        XCTAssertGreaterThan(store.savedSearches[0].lastUsedAt, oldDate)
    }

    func testPreviewPopulatesData() {
        let store = WorkspacePreferencesStore(defaults: defaults, preview: true)
        XCTAssertEqual(store.savedSearches.count, 2)
        XCTAssertEqual(store.recentSearches.count, 2)
        XCTAssertEqual(store.lastProfileQuery, "safety")
    }

    func testLastProfileQueryPersisted() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let store1 = WorkspacePreferencesStore(defaults: defaults)
        store1.lastProfileQuery = "hello"
        let store2 = WorkspacePreferencesStore(defaults: defaults)
        XCTAssertEqual(store2.lastProfileQuery, "hello")
    }

    func testSavedSearchesSortedByLastUsed() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        store.saveProfileSearch("alpha")
        store.saveProfileSearch("beta")
        store.saveProfileSearch("alpha")
        XCTAssertEqual(store.savedSearches[0].query, "alpha")
    }

    func testSelectedTabDefault() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        XCTAssertEqual(store.selectedTab, .triage)
    }

    func testSelectedTabPersisted() {
        let store1 = WorkspacePreferencesStore(defaults: defaults)
        store1.selectedTab = .me

        let store2 = WorkspacePreferencesStore(defaults: defaults)
        XCTAssertEqual(store2.selectedTab, .me)
    }

    func testLegacyStoredTabsMapToNewRoots() {
        XCTAssertEqual(WorkspaceTab(storedValue: "moderation"), .lists)
        XCTAssertEqual(WorkspaceTab(storedValue: "lists"), .lists)
        XCTAssertEqual(WorkspaceTab(storedValue: "timeline"), .lookup)
        XCTAssertEqual(WorkspaceTab(storedValue: "notifications"), .lookup)
        XCTAssertEqual(WorkspaceTab(storedValue: "chat"), .lookup)
        XCTAssertEqual(WorkspaceTab(storedValue: "info"), .lookup)
        XCTAssertEqual(WorkspaceTab(storedValue: "lookup"), .lookup)
        XCTAssertEqual(WorkspaceTab(storedValue: "settings"), .me)
        XCTAssertEqual(WorkspaceTab(storedValue: "account"), .me)
        XCTAssertEqual(WorkspaceTab(storedValue: "me"), .me)
        XCTAssertEqual(WorkspaceTab(storedValue: "triage"), .triage)
        XCTAssertNil(WorkspaceTab(storedValue: "does-not-exist"))
    }

    func testLegacySelectedTabIsMigratedOnLoad() {
        defaults.set("notifications", forKey: "moderation.selectedTab")
        let store = WorkspacePreferencesStore(defaults: defaults)
        XCTAssertEqual(store.selectedTab, .lookup)
    }

    func testRecentSearchEmptyIgnored() {
        let store = WorkspacePreferencesStore(defaults: defaults)
        store.noteRecentSearch("  ")
        XCTAssertTrue(store.recentSearches.isEmpty)
    }
}
