@testable import RULYX
import XCTest

private final class ValueBox<T>: @unchecked Sendable {
    var value: T?
}

private func makeReportTestResponse(id: Int = 42) -> CreateModerationReportResponse {
    CreateModerationReportResponse(
        id: id,
        reasonType: ModerationReportReasonType.misleadingSpam.rawValue,
        reason: "Test reason",
        subject: ModerationReportSubjectView(
            type: "com.atproto.repo.strongRef",
            did: nil,
            uri: "at://did:plc:author/app.bsky.feed.post/abc",
            cid: "bafyreib"
        ),
        reportedBy: "did:plc:reporter",
        createdAt: "2026-12-21T12:00:00.000Z"
    )
}

@MainActor
final class ModerationReportTests: XCTestCase {
    // MARK: - Helpers

    private func encodeToJSON(_ value: some Encodable) throws -> [String: Any] {
        let data = try JSONEncoder().encode(value)
        let object = try JSONSerialization.jsonObject(with: data)
        // swiftlint:disable:next force_cast
        return object as! [String: Any]
    }

    // MARK: - Full Ozone reason taxonomy

    func testReasonTaxonomyCoversCurrentOzoneDefinitions() {
        XCTAssertEqual(ModerationReportReasonType.allCases.count, 40)
        for reason in ModerationReportReasonType.allCases {
            XCTAssertTrue(
                reason.rawValue.hasPrefix("tools.ozone.report.defs#reason"),
                "Unexpected reason raw value: \(reason.rawValue)"
            )
            XCTAssertFalse(
                reason.rawValue.hasPrefix("com.atproto.moderation.defs#"),
                "Legacy reason tokens must not be exposed"
            )
        }
        // Every reason belongs to exactly one category and every category is populated.
        let categories = ModerationReportReasonCategory.allCases
        var total = 0
        for category in categories {
            XCTAssertFalse(category.reasons.isEmpty, "\(category.rawValue) has no reasons")
            for reason in category.reasons {
                XCTAssertEqual(reason.category, category)
                total += 1
            }
        }
        XCTAssertEqual(total, ModerationReportReasonType.allCases.count)
    }

    func testReasonCategoryCountsMatchLexicon() {
        func count(_ category: ModerationReportReasonCategory) -> Int {
            category.reasons.count
        }
        XCTAssertEqual(count(.violence), 7)
        XCTAssertEqual(count(.sexual), 6)
        XCTAssertEqual(count(.childSafety), 5)
        XCTAssertEqual(count(.harassment), 5)
        XCTAssertEqual(count(.misleading), 6)
        XCTAssertEqual(count(.rule), 4)
        XCTAssertEqual(count(.selfHarm), 5)
        XCTAssertEqual(count(.appeal), 1)
        XCTAssertEqual(count(.other), 1)
    }

    func testKeyReasonsExistWithCurrentRawValues() {
        XCTAssertEqual(ModerationReportReasonType.misleadingSpam.rawValue, "tools.ozone.report.defs#reasonMisleadingSpam")
        XCTAssertEqual(ModerationReportReasonType.childSafetyCSAM.rawValue, "tools.ozone.report.defs#reasonChildSafetyCSAM")
        XCTAssertEqual(ModerationReportReasonType.sexualNCII.rawValue, "tools.ozone.report.defs#reasonSexualNCII")
        XCTAssertEqual(ModerationReportReasonType.ruleBanEvasion.rawValue, "tools.ozone.report.defs#reasonRuleBanEvasion")
        XCTAssertEqual(ModerationReportReasonType.selfHarmED.rawValue, "tools.ozone.report.defs#reasonSelfHarmED")
        XCTAssertEqual(ModerationReportReasonType.appeal.rawValue, "tools.ozone.report.defs#reasonAppeal")
        XCTAssertEqual(ModerationReportReasonType.harassmentOther, .simplifiedDefault)
    }

    // MARK: - Request encoding

    func testRecordSubjectEncodesStrongRef() throws {
        let request = ModerationReportRequestFactory.makeRequest(
            reasonType: .misleadingSpam,
            reason: "  Repeated spam replies  ",
            subject: .record(uri: "at://did:plc:author/app.bsky.feed.post/abc", cid: "bafyreib")
        )
        let json = try encodeToJSON(request)
        XCTAssertEqual(json["reasonType"] as? String, "tools.ozone.report.defs#reasonMisleadingSpam")
        XCTAssertEqual(json["reason"] as? String, "Repeated spam replies")

        let subject = try XCTUnwrap(json["subject"] as? [String: Any])
        XCTAssertEqual(subject["$type"] as? String, "com.atproto.repo.strongRef")
        XCTAssertEqual(subject["uri"] as? String, "at://did:plc:author/app.bsky.feed.post/abc")
        XCTAssertEqual(subject["cid"] as? String, "bafyreib")
        XCTAssertNil(subject["did"])
    }

    func testRepoSubjectEncodesRepoRef() throws {
        let request = ModerationReportRequestFactory.makeRequest(
            reasonType: .harassmentTargeted,
            reason: nil,
            subject: .repo(did: "did:plc:target")
        )
        let json = try encodeToJSON(request)
        XCTAssertNil(json["reason"], "nil reason must be omitted, not sent as null")

        let subject = try XCTUnwrap(json["subject"] as? [String: Any])
        XCTAssertEqual(subject["$type"] as? String, "com.atproto.admin.defs#repoRef")
        XCTAssertEqual(subject["did"] as? String, "did:plc:target")
        XCTAssertNil(subject["uri"])
        XCTAssertNil(subject["cid"])
    }

    func testModToolMetadataDescribesToolOnly() throws {
        let request = ModerationReportRequestFactory.makeRequest(
            reasonType: .other,
            reason: nil,
            subject: .repo(did: "did:plc:target")
        )
        let json = try encodeToJSON(request)
        let modTool = try XCTUnwrap(json["modTool"] as? [String: Any])
        let name = try XCTUnwrap(modTool["name"] as? String)
        XCTAssertTrue(name.hasPrefix("RULYX/"), "Unexpected modTool name: \(name)")
        let meta = try XCTUnwrap(modTool["meta"] as? [String: Any])
        XCTAssertEqual(meta["platform"] as? String, "iOS")
        XCTAssertNil(meta["account"], "Reporter account data must not be part of modTool metadata")
        for key in meta.keys {
            XCTAssertTrue(["platform", "build"].contains(key), "Unexpected modTool meta key: \(key)")
        }
    }

    // MARK: - Reason limits

    func testReasonClampedToGraphemeLimit() {
        let long = String(repeating: "a", count: 2500)
        let normalized = ModerationReportLimits.normalizedReason(long)
        XCTAssertEqual(normalized?.count, ModerationReportLimits.maxReasonGraphemes)
    }

    func testReasonClampedWithMultibyteEmoji() {
        let emoji = String(repeating: "😀", count: 2500)
        let bounded = ModerationReportLimits.boundedReason(emoji)
        XCTAssertLessThanOrEqual(bounded.count, ModerationReportLimits.maxReasonGraphemes)
        XCTAssertLessThanOrEqual(bounded.utf8.count, ModerationReportLimits.maxReasonUTF8Bytes)
    }

    func testReasonClampedToUTF8ByteLimit() {
        // A multi-scalar grapheme cluster (family emoji) is large in UTF-8; many repeats
        // exceed the 20000-byte lexicon limit before hitting 2000 graphemes.
        let family = String(repeating: "👨‍👩‍👧‍👦", count: 900)
        let bounded = ModerationReportLimits.boundedReason(family)
        XCTAssertLessThanOrEqual(bounded.utf8.count, ModerationReportLimits.maxReasonUTF8Bytes)
        XCTAssertFalse(bounded.isEmpty)
    }

    func testBlankReasonBecomesNil() {
        XCTAssertNil(ModerationReportLimits.normalizedReason(nil))
        XCTAssertNil(ModerationReportLimits.normalizedReason(""))
        XCTAssertNil(ModerationReportLimits.normalizedReason("  \n\t "))
        XCTAssertEqual(ModerationReportLimits.normalizedReason("  hello  "), "hello")
    }

    // MARK: - Record subject validation

    func testRecordSubjectRejectsMissingCID() {
        XCTAssertThrowsError(try ModerationReportRequestFactory.recordSubject(uri: "at://x", cid: nil)) { error in
            XCTAssertEqual(error as? ModerationReportValidationError, .missingRecordCID)
        }
        XCTAssertThrowsError(try ModerationReportRequestFactory.recordSubject(uri: "at://x", cid: "   ")) { error in
            XCTAssertEqual(error as? ModerationReportValidationError, .missingRecordCID)
        }
        XCTAssertNoThrow(try ModerationReportRequestFactory.recordSubject(uri: "at://x", cid: "bafy"))
    }

    // MARK: - List service integration

    func testReportListWithoutCIDThrowsBeforeSending() async {
        let requestExecutor = MockRequestExecutor()
        let sessionService = MockSessionService()
        sessionService.onAuthenticatedRequest = nil
        requestExecutor.onSend = { _, _, _, _, _, _ in
            XCTFail("No request should be sent when the list CID is missing")
            return makeReportTestResponse()
        }
        let service = BlueskyListService(requestExecutor: requestExecutor, sessionService: sessionService)
        let list = BlueskyList(id: "at://did:plc:owner/app.bsky.graph.list/1", name: "Test", description: "", memberCount: 1, kind: .moderation, cid: nil)

        do {
            try await service.reportList(list, selectedReason: .misleadingSpam, reason: "spam", account: makeAccount(), appPassword: "pass")
            XCTFail("Expected missingRecordCID error")
        } catch {
            XCTAssertEqual(error as? ModerationReportValidationError, .missingRecordCID)
        }
    }

    func testReportListSendsUnifiedCreateReportBody() async throws {
        let requestExecutor = MockRequestExecutor()
        let sessionService = MockSessionService()
        sessionService.onAuthenticatedRequest = nil
        let pathBox = ValueBox<String>()
        let bodyBox = ValueBox<CreateModerationReportRequest>()
        requestExecutor.onSend = { path, method, _, body, _, _ in
            pathBox.value = path
            bodyBox.value = body as? CreateModerationReportRequest
            XCTAssertEqual(method, "POST")
            return makeReportTestResponse()
        }
        let service = BlueskyListService(requestExecutor: requestExecutor, sessionService: sessionService)
        let list = BlueskyList(id: "at://did:plc:owner/app.bsky.graph.list/1", name: "Test", description: "", memberCount: 1, kind: .moderation, cid: "bafylist")

        try await service.reportList(list, selectedReason: .misleadingSpam, reason: "  spam list  ", account: makeAccount(), appPassword: "pass")

        XCTAssertEqual(pathBox.value, "com.atproto.moderation.createReport")
        let body = try XCTUnwrap(bodyBox.value)
        XCTAssertEqual(body.reasonType, ModerationReportReasonType.misleadingSpam.rawValue)
        XCTAssertEqual(body.reason, "spam list")
        XCTAssertEqual(body.subject, .record(uri: list.id, cid: "bafylist"))
        XCTAssertEqual(body.modTool?.name.hasPrefix("RULYX/"), true)
    }

    // MARK: - Moderation inbox DTOs

    func testDecodeInboxListReportsResponse() throws {
        let json = """
        {
          "cursor": "next",
          "reports": [
            {
              "src": "did:plc:ar7c4by46qjdydhdevvrndac",
              "id": 101,
              "isRead": false,
              "reasonType": "tools.ozone.report.defs#reasonMisleadingSpam",
              "reason": "spam replies",
              "lastActionTaken": "label",
              "scope": "network",
              "subject": {
                "$type": "com.atproto.repo.strongRef",
                "uri": "at://did:plc:author/app.bsky.feed.post/abc",
                "cid": "bafy"
              },
              "status": "resolved",
              "createdAt": "2026-12-19T09:12:00.000Z",
              "updatedAt": "2026-12-20T10:00:00.000Z"
            }
          ]
        }
        """
        let response = try JSONDecoder().decode(ModerationInboxReportsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.cursor, "next")
        XCTAssertEqual(response.reports.count, 1)
        let report = try XCTUnwrap(response.reports.first)
        XCTAssertEqual(report.reportID, 101)
        XCTAssertEqual(report.id, "did:plc:ar7c4by46qjdydhdevvrndac#101")
        XCTAssertFalse(report.isRead)
        XCTAssertEqual(report.reasonType, ModerationReportReasonType.misleadingSpam.rawValue)
        XCTAssertEqual(report.status, "resolved")
        XCTAssertEqual(report.lastActionTaken, "label")
        XCTAssertEqual(report.subject?.isAccount, false)
        XCTAssertEqual(report.subject?.uri, "at://did:plc:author/app.bsky.feed.post/abc")
    }

    func testDecodeInboxAccountStatus() throws {
        let json = """
        {
          "src": "did:plc:ar7c4by46qjdydhdevvrndac",
          "standing": "good",
          "hasActiveStrikes": false,
          "enforcement": {"state": "none"},
          "updatedAt": "2026-12-15T10:00:00.000Z"
        }
        """
        let status = try JSONDecoder().decode(ModerationInboxAccountStatus.self, from: Data(json.utf8))
        XCTAssertEqual(status.standing, "good")
        XCTAssertEqual(status.hasActiveStrikes, false)
        XCTAssertEqual(status.enforcement?.state, "none")
        XCTAssertNil(status.expiresAt)
    }

    func testDecodeInboxActionedSubjects() throws {
        let json = """
        {
          "subjects": [
            {
              "src": "did:plc:ar7c4by46qjdydhdevvrndac",
              "subject": {"$type": "com.atproto.admin.defs#repoRef", "did": "did:plc:self"},
              "enforcement": {"state": "labeled", "scope": "network", "labels": ["spam"]},
              "appeal": {"state": "pending", "appealedAt": "2026-12-16T09:00:00.000Z"},
              "availableActions": ["appeal"],
              "latestAction": {
                "id": 9001,
                "type": "labelApplied",
                "scope": "network",
                "createdAt": "2026-12-15T10:00:00.000Z",
                "labels": ["spam"]
              },
              "actionCount": 1,
              "createdAt": "2026-12-15T10:00:00.000Z",
              "updatedAt": "2026-12-16T09:00:00.000Z"
            }
          ]
        }
        """
        let response = try JSONDecoder().decode(ModerationInboxActionedSubjectsResponse.self, from: Data(json.utf8))
        let subject = try XCTUnwrap(response.subjects.first)
        XCTAssertEqual(subject.subject.isAccount, true)
        XCTAssertEqual(subject.enforcement.state, "labeled")
        XCTAssertEqual(subject.enforcement.labels, ["spam"])
        XCTAssertEqual(subject.appeal?.state, "pending")
        XCTAssertEqual(subject.availableActions, ["appeal"])
        XCTAssertEqual(subject.latestAction?.type, "labelApplied")
        XCTAssertEqual(subject.id, "did:plc:ar7c4by46qjdydhdevvrndac#did:plc:self#2026-12-16T09:00:00.000Z")
    }

    func testDecodeInboxReportDetailResponse() throws {
        let json = """
        {
          "report": {
            "src": "did:plc:ar7c4by46qjdydhdevvrndac",
            "id": 100,
            "isRead": true,
            "reasonType": "tools.ozone.report.defs#reasonHarassmentTargeted",
            "subject": {"$type": "com.atproto.repo.strongRef", "uri": "at://did:plc:x/app.bsky.feed.post/1", "cid": "bafy"},
            "record": {"$type": "app.bsky.feed.post", "text": "hello"},
            "accountStatus": {"enforcement": "labeled", "hosting": "active"},
            "subjectStatus": {"takendown": false, "deleted": false},
            "status": "resolved",
            "createdAt": "2026-12-12T15:30:00.000Z",
            "updatedAt": "2026-12-14T08:00:00.000Z"
          },
          "resolution": {
            "outcome": "actionTaken",
            "actionTaken": "label",
            "scope": "network",
            "resolvedAt": "2026-12-14T08:00:00.000Z"
          }
        }
        """
        let detail = try JSONDecoder().decode(ModerationInboxReportDetailResponse.self, from: Data(json.utf8))
        XCTAssertEqual(detail.report.reportID, 100)
        XCTAssertEqual(detail.report.record, .object([
            "$type": .string("app.bsky.feed.post"),
            "text": .string("hello"),
        ]))
        XCTAssertEqual(detail.report.accountStatus?.enforcement, "labeled")
        XCTAssertEqual(detail.report.accountStatus?.hosting, "active")
        XCTAssertEqual(detail.report.subjectStatus?.takendown, false)
        XCTAssertEqual(detail.resolution?.outcome, "actionTaken")
        XCTAssertEqual(detail.resolution?.actionTaken, "label")
        XCTAssertEqual(detail.resolution?.scope, "network")
    }

    func testDecodeInboxNotifications() throws {
        let json = """
        {
          "notifications": [
            {
              "id": 5001,
              "reason": "actionTaken",
              "target": {
                "$type": "tools.ozone.inbox.defs#subjectRef",
                "subject": {"$type": "com.atproto.repo.strongRef", "uri": "at://did:plc:x/app.bsky.graph.list/42", "cid": "bafy"},
                "actionType": "labelApplied",
                "actionId": 9001
              },
              "isRead": false,
              "createdAt": "2026-12-15T10:00:00.000Z"
            },
            {
              "id": 5000,
              "reason": "standingChanged",
              "target": {
                "$type": "tools.ozone.inbox.defs#standingRef",
                "standing": "warning",
                "previousStanding": "good"
              },
              "isRead": true,
              "createdAt": "2026-12-14T08:00:00.000Z"
            }
          ]
        }
        """
        let response = try JSONDecoder().decode(ModerationInboxNotificationsResponse.self, from: Data(json.utf8))
        XCTAssertEqual(response.notifications.count, 2)
        let first = try XCTUnwrap(response.notifications.first)
        XCTAssertEqual(first.reason, "actionTaken")
        XCTAssertEqual(first.target.actionType, "labelApplied")
        XCTAssertEqual(first.target.subject?.isAccount, false)
        XCTAssertFalse(first.isRead)
        let second = try XCTUnwrap(response.notifications.last)
        XCTAssertEqual(second.target.standing, "warning")
        XCTAssertEqual(second.target.previousStanding, "good")
        XCTAssertNil(second.target.subject)
    }

    func testDecodeActionedSubjectDetail() throws {
        let json = """
        {
          "src": "did:plc:ar7c4by46qjdydhdevvrndac",
          "subject": {"$type": "com.atproto.admin.defs#repoRef", "did": "did:plc:self"},
          "record": {"$type": "app.bsky.feed.post", "text": "hello"},
          "account": {"handle": "self.bsky.social", "profile": {"displayName": "Self"}},
          "enforcement": {"state": "labeled", "scope": "network", "labels": ["spam"]},
          "appeal": {"state": "none", "appealableUntil": "2027-01-10T00:00:00.000Z"},
          "availableActions": ["appeal"],
          "actions": [
            {"id": 1, "type": "labelApplied", "scope": "network", "createdAt": "2026-12-15T10:00:00.000Z", "labels": ["spam"]}
          ],
          "reports": {
            "reasonTypes": ["tools.ozone.report.defs#reasonMisleadingSpam"],
            "firstReportedOn": "2026-12-10T00:00:00.000Z",
            "lastReportedOn": "2026-12-15T00:00:00.000Z"
          },
          "isRead": false,
          "createdAt": "2026-12-15T10:00:00.000Z",
          "updatedAt": "2026-12-15T10:00:00.000Z"
        }
        """
        let detail = try JSONDecoder().decode(ModerationInboxSubjectDetail.self, from: Data(json.utf8))
        XCTAssertTrue(detail.subject.isAccount)
        XCTAssertEqual(detail.account?.handle, "self.bsky.social")
        XCTAssertEqual(detail.enforcement.labels, ["spam"])
        XCTAssertEqual(detail.availableActions, ["appeal"])
        XCTAssertEqual(detail.actions.count, 1)
        XCTAssertEqual(detail.reports?.reasonTypes.count, 1)
        XCTAssertNil(detail.cursor)
    }

    func testAppealRequestEncodesSubjectAndClampedReason() throws {
        let recordSubject = ModerationInboxSubject(
            type: "com.atproto.repo.strongRef",
            did: nil,
            uri: "at://did:plc:x/app.bsky.feed.post/1",
            cid: "bafy",
            convoId: nil,
            messageId: nil
        )
        let body = try encodeToJSON(ModerationInboxAppealRequest(subject: recordSubject, reason: "Please review"))
        let subject = try XCTUnwrap(body["subject"] as? [String: Any])
        XCTAssertEqual(subject["$type"] as? String, "com.atproto.repo.strongRef")
        XCTAssertEqual(subject["uri"] as? String, "at://did:plc:x/app.bsky.feed.post/1")
        XCTAssertEqual(subject["cid"] as? String, "bafy")
        XCTAssertEqual(body["reason"] as? String, "Please review")
        let modTool = try XCTUnwrap(body["modTool"] as? [String: Any])
        XCTAssertNotNil(modTool["name"] as? String)

        let repoSubject = ModerationInboxSubject(
            type: "com.atproto.admin.defs#repoRef",
            did: "did:plc:self",
            uri: nil,
            cid: nil,
            convoId: nil,
            messageId: nil
        )
        let repoBody = try encodeToJSON(ModerationInboxAppealRequest(subject: repoSubject, reason: nil))
        let repo = try XCTUnwrap(repoBody["subject"] as? [String: Any])
        XCTAssertEqual(repo["$type"] as? String, "com.atproto.admin.defs#repoRef")
        XCTAssertEqual(repo["did"] as? String, "did:plc:self")
        XCTAssertNil(repoBody["reason"])
    }
}
