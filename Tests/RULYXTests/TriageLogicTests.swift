@testable import RULYX
import XCTest

/// Pure classification rules behind the Triage queue.
final class TriageLogicTests: XCTestCase {
    func testMentionsScopeMatchesMentionsRepliesAndQuotes() {
        for reason in ["mention", "reply", "quote"] {
            XCTAssertTrue(TriageScope.mentions.includes(reason: reason), reason)
            XCTAssertTrue(TriageScope.all.includes(reason: reason), reason)
            XCTAssertFalse(TriageScope.followers.includes(reason: reason), reason)
            XCTAssertFalse(TriageScope.notifications.includes(reason: reason), reason)
        }
    }

    func testActivityScopeExcludesMentionsAndFollows() {
        for reason in ["like", "repost", "like-via-repost", "repost-via-repost"] {
            XCTAssertTrue(TriageScope.notifications.includes(reason: reason), reason)
            XCTAssertFalse(TriageScope.mentions.includes(reason: reason), reason)
        }
        XCTAssertFalse(TriageScope.notifications.includes(reason: "follow"))
        XCTAssertFalse(TriageScope.notifications.includes(reason: "mention"))
    }

    func testFollowersScopeMatchesFollowOnly() {
        XCTAssertTrue(TriageScope.followers.includes(reason: "follow"))
        XCTAssertFalse(TriageScope.followers.includes(reason: "like"))
    }

    func testDecisionReasonsIncludeFollowsAndConversation() {
        XCTAssertEqual(
            TriageScope.decisionReasons,
            Set(["mention", "reply", "quote", "follow"])
        )
    }

    func testAllScopesAreCaseIterableInDisplayOrder() {
        XCTAssertEqual(TriageScope.allCases, [.all, .mentions, .notifications, .followers])
        XCTAssertEqual(LookupScope.allCases, [.search, .timeline, .chat])
        XCTAssertEqual(WorkspaceTab.allCases, [.triage, .lists, .lookup, .me])
    }
}
