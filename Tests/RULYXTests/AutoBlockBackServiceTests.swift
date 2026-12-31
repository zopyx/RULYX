import Foundation
@testable import RULYX
import XCTest

// MARK: - AutoBlockBackServiceTests

/// Tests for the automatic block-back service, covering target list loading,
/// actor addition dispatching, and the main performAutoBlockBack flow.
@MainActor
final class AutoBlockBackServiceTests: XCTestCase {
    private var mockBlocklist: MockBlocklistService!
    private var mockProfile: MockProfileService!
    private var mockList: MockListService!
    private var mockSocial: MockSocialService!
    private var mockAccountStore: MockAccountStore!
    private var service: AutoBlockBackService!

    override func setUp() {
        super.setUp()
        mockBlocklist = MockBlocklistService()
        mockProfile = MockProfileService()
        mockList = MockListService()
        mockSocial = MockSocialService()
        mockAccountStore = MockAccountStore()
    }

    // MARK: - loadTargetLists

    func testLoadTargetLists_returnsEmpty_whenNoStoredIDs() async throws {
        service = makeService()

        let lists = try await service.loadTargetLists(
            account: XCTUnwrap(mockAccountStore.activeAccount),
            appPassword: "pw",
            using: mockList
        )

        XCTAssertTrue(lists.isEmpty, "No target list IDs stored → empty result")
    }

    func testLoadTargetLists_returnsEmpty_whenStoredIDsDoNotMatch() async throws {
        // Store a non-matching ID
        UserDefaults.standard.set(try? JSONEncoder().encode(["does-not-exist"]), forKey: "autoBlockTargetListIDs")
        service = makeService()

        let lists = try await service.loadTargetLists(
            account: XCTUnwrap(mockAccountStore.activeAccount),
            appPassword: "pw",
            using: mockList
        )

        XCTAssertTrue(lists.isEmpty, "Nonexistent list ID → empty result")
    }

    func testLoadTargetLists_matchesRemoteListByID() async throws {
        let listID = "at://did:plc:test/app.bsky.graph.list/abc"
        UserDefaults.standard.set(try? JSONEncoder().encode([listID]), forKey: "autoBlockTargetListIDs")

        let remoteList = BlueskyList(id: listID, name: "TestList", description: "Test", memberCount: 0, kind: .moderation, cid: nil)
        mockList.fetchListsHandler = { _, _ in [remoteList] }

        service = makeService()

        let lists = try await service.loadTargetLists(
            account: XCTUnwrap(mockAccountStore.activeAccount),
            appPassword: "pw",
            using: mockList
        )

        XCTAssertEqual(lists.count, 1)
        XCTAssertEqual(lists.first?.id, listID)
        XCTAssertEqual(lists.first?.name, "TestList")
    }

    // MARK: - addActorToTargetList

    func testAddActorToTargetList_callsAddActor() async throws {
        let list = BlueskyList(id: "at://uri", name: "Mod", description: "", memberCount: nil, kind: .moderation, cid: nil)
        let addCalled = XCTestExpectation(description: "addActor called")
        mockList.addActorHandler = { _, _, _, _ in
            addCalled.fulfill()
            return "at://new-record"
        }

        service = makeService()

        try await service.addActorToTargetList(
            did: "did:plc:target",
            handle: "target.bsky.social",
            list: list,
            account: XCTUnwrap(mockAccountStore.activeAccount),
            appPassword: "pw",
            using: mockList
        )

        await fulfillment(of: [addCalled], timeout: 1)
    }

    // MARK: - Helpers

    private func makeService() -> AutoBlockBackService {
        AutoBlockBackService(
            blocklistService: mockBlocklist,
            profileService: mockProfile,
            listService: mockList,
            socialService: mockSocial,
            accountStore: mockAccountStore
        )
    }
}
