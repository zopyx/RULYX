import Foundation

// MARK: - PreviewBlueskyClient

/// A preview/mock Bluesky client that overrides `LiveBlueskyClient` with
/// deterministic, in-memory behavior and simulated network latency. Used
/// for SwiftUI previews, testing, and the screenshot test suite.
@MainActor
final class PreviewBlueskyClient: LiveBlueskyClient {
    /// Hardcoded set of preview actors used across all mock responses.
    private let previewActors = [
        BlueskyActor(did: "did:plc:1", handle: "alice.bsky.social", displayName: "Alice Chen"),
        BlueskyActor(did: "did:plc:2", handle: "moderator.bsky.social", displayName: "Moderator Desk"),
        BlueskyActor(did: "did:plc:3", handle: "safetylab.bsky.social", displayName: "Safety Lab"),
        BlueskyActor(did: "did:plc:4", handle: "bskynews.bsky.social", displayName: "Bluesky News"),
        BlueskyActor(did: "did:plc:5", handle: "curation.team", displayName: "Curation Team"),
        BlueskyActor(did: "did:plc:6", handle: "reports.ops", displayName: "Reports Ops"),
    ]

    override func restoreSessions(for _: [AppAccount]) async {}

    override func authenticate(handle: String, appPassword _: String, entrywayURL _: URL? = nil, authFactorToken _: String? = nil) async throws -> BlueskySession {
        BlueskySession(
            did: "did:plc:previewaccount",
            handle: handle,
            accessJWT: "preview-access",
            refreshJWT: nil,
            pdsURL: URL.bskySocial
        )
    }

    override func fetchLists(
        for account: AppAccount,
        appPassword _: String?,
        forceRefresh _: Bool = false
    ) async throws -> [BlueskyList] {
        try await Task.sleep(for: .milliseconds(150))

        let seed = abs(account.handle.hashValue)
        let regularBase = 2 + (seed % 4)
        let moderationBase = 1 + (seed % 3)

        return [
            BlueskyList(
                id: "\(account.handle)-mod-1",
                name: "Spam Watch",
                description: "Accounts frequently reported for spam patterns.",
                memberCount: 120 + moderationBase,
                kind: .moderation,
                cid: "cid-mod-1"
            ),
            BlueskyList(
                id: "\(account.handle)-mod-2",
                name: "Reply Filters",
                description: "Aggressive reply actors tracked for moderation review.",
                memberCount: 42 + moderationBase,
                kind: .moderation,
                cid: "cid-mod-2"
            ),
            BlueskyList(
                id: "\(account.handle)-list-1",
                name: "Trusted Sources",
                description: "Accounts curated for signal over noise.",
                memberCount: 65 + regularBase,
                kind: .regular,
                cid: "cid-list-1"
            ),
            BlueskyList(
                id: "\(account.handle)-list-2",
                name: "Community Core",
                description: "People to monitor for community health updates.",
                memberCount: 18 + regularBase,
                kind: .regular,
                cid: "cid-list-2"
            ),
            BlueskyList(
                id: "\(account.handle)-list-3",
                name: "New Reports",
                description: "Freshly observed accounts pending deeper review.",
                memberCount: 7 + regularBase,
                kind: .regular,
                cid: "cid-list-3"
            ),
        ]
    }

    override func fetchListMembers(
        list: BlueskyList,
        account: AppAccount,
        appPassword: String?
    ) async throws -> [BlueskyListMember] {
        var cursor: String?
        var allMembers: [BlueskyListMember] = []

        repeat {
            let page = try await fetchListMembersPage(
                list: list,
                cursor: cursor,
                account: account,
                appPassword: appPassword
            )
            allMembers.append(contentsOf: page.members)
            cursor = page.cursor
        } while cursor != nil

        return allMembers
    }

    override func fetchListMembersPage(
        list: BlueskyList,
        cursor: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> PagedListMembers {
        try await Task.sleep(for: .milliseconds(120))

        let members = previewMembers(for: list)
        let pageSize = 3
        let startIndex = Int(cursor ?? "0") ?? 0
        let endIndex = min(startIndex + pageSize, members.count)
        let nextCursor = endIndex < members.count ? String(endIndex) : nil

        return PagedListMembers(
            members: Array(members[startIndex ..< endIndex]),
            cursor: nextCursor,
            memberCount: members.count
        )
    }

    override func searchActors(
        query: String,
        account: AppAccount,
        appPassword: String?
    ) async throws -> [BlueskyActor] {
        let page = try await searchActorsPage(
            query: query,
            cursor: nil,
            account: account,
            appPassword: appPassword
        )
        return page.actors
    }

    override func searchActorsPage(
        query: String,
        cursor: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> PagedActorSearch {
        try await Task.sleep(for: .milliseconds(120))

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else {
            return PagedActorSearch(actors: [], cursor: nil)
        }

        let matches = previewActors.filter {
            $0.handle.lowercased().contains(trimmed) ||
                ($0.displayName?.lowercased().contains(trimmed) ?? false)
        }
        let pageSize = 3
        let startIndex = Int(cursor ?? "0") ?? 0
        let endIndex = min(startIndex + pageSize, matches.count)
        let nextCursor = endIndex < matches.count ? String(endIndex) : nil

        return PagedActorSearch(
            actors: Array(matches[startIndex ..< endIndex]),
            cursor: nextCursor
        )
    }

    override func addActor(
        did actorDID: String,
        to _: BlueskyList,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> String {
        try await Task.sleep(for: .milliseconds(100))
        return "at://\(actorDID)/app.bsky.graph.listitem/\(UUID().uuidString)"
    }

    override func removeMember(
        recordURI _: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws {
        try await Task.sleep(for: .milliseconds(100))
    }

    override func createList(name: String, description: String, kind: BlueskyList.Kind, account _: AppAccount, appPassword _: String?) async throws -> BlueskyList {
        try await Task.sleep(for: .milliseconds(100))
        let id = "at://did:plc:preview/app.bsky.graph.list/\(UUID().uuidString)"
        return BlueskyList(id: id, name: name, description: description, memberCount: 0, kind: kind, cid: UUID().uuidString)
    }

    override func deleteList(list _: BlueskyList, account _: AppAccount, appPassword _: String?) async throws {
        try await Task.sleep(for: .milliseconds(100))
    }

    override func updateListMetadata(
        list: BlueskyList,
        title: String,
        description: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> BlueskyList {
        try await Task.sleep(for: .milliseconds(120))

        return BlueskyList(
            id: list.id,
            name: title,
            description: description,
            memberCount: list.memberCount,
            kind: list.kind,
            cid: list.cid
        )
    }

    override func reportAccount(did _: String, reason _: String?, account _: AppAccount, appPassword _: String?) async throws {
        try await Task.sleep(for: .milliseconds(100))
    }

    override func reportAccount(
        did _: String,
        selectedReason _: ModerationReportReasonType?,
        reason _: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws {
        try await Task.sleep(for: .milliseconds(100))
    }

    override func reportList(_: BlueskyList, reason _: String?, account _: AppAccount, appPassword _: String?) async throws {
        try await Task.sleep(for: .milliseconds(100))
    }

    override func reportList(
        _: BlueskyList,
        selectedReason _: ModerationReportReasonType?,
        reason _: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws {
        try await Task.sleep(for: .milliseconds(100))
    }

    override func reportRecord(
        uri _: String,
        cid _: String,
        reason _: String?,
        selectedReason _: ModerationReportReasonType?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws {
        try await Task.sleep(for: .milliseconds(100))
    }

    override func fetchModerationInboxReports(
        filter _: String,
        limit _: Int,
        cursor _: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> ModerationInboxReportsResponse {
        try await Task.sleep(for: .milliseconds(120))
        return ModerationInboxReportsResponse(
            cursor: nil,
            reports: [
                ModerationInboxReport(
                    src: "did:plc:ar7c4by46qjdydhdevvrndac",
                    reportID: 101,
                    isRead: false,
                    reasonType: ModerationReportReasonType.misleadingSpam.rawValue,
                    reason: "Repeated spam replies",
                    lastActionTaken: nil,
                    scope: "network",
                    subject: ModerationInboxSubject(
                        type: "com.atproto.repo.strongRef",
                        did: nil,
                        uri: "at://did:plc:spam/app.bsky.feed.post/abc",
                        cid: "bafyrei",
                        convoId: nil,
                        messageId: nil
                    ),
                    status: "pending",
                    createdAt: "2026-12-19T09:12:00.000Z",
                    updatedAt: "2026-12-19T09:12:00.000Z",
                    record: nil,
                    accountStatus: nil,
                    subjectStatus: nil
                ),
                ModerationInboxReport(
                    src: "did:plc:ar7c4by46qjdydhdevvrndac",
                    reportID: 100,
                    isRead: true,
                    reasonType: ModerationReportReasonType.harassmentTargeted.rawValue,
                    reason: nil,
                    lastActionTaken: "label",
                    scope: "network",
                    subject: ModerationInboxSubject(
                        type: "com.atproto.admin.defs#repoRef",
                        did: "did:plc:target",
                        uri: nil,
                        cid: nil,
                        convoId: nil,
                        messageId: nil
                    ),
                    status: "resolved",
                    createdAt: "2026-12-12T15:30:00.000Z",
                    updatedAt: "2026-12-14T08:00:00.000Z",
                    record: nil,
                    accountStatus: nil,
                    subjectStatus: nil
                ),
            ]
        )
    }

    override func fetchModerationInboxReport(
        id: Int,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> ModerationInboxReportDetailResponse {
        try await Task.sleep(for: .milliseconds(100))
        let resolved = id == 100
        let report = ModerationInboxReport(
            src: "did:plc:ar7c4by46qjdydhdevvrndac",
            reportID: id,
            isRead: resolved,
            reasonType: resolved
                ? ModerationReportReasonType.harassmentTargeted.rawValue
                : ModerationReportReasonType.misleadingSpam.rawValue,
            reason: resolved ? nil : "Repeated spam replies",
            lastActionTaken: resolved ? "label" : nil,
            scope: "network",
            subject: resolved
                ? ModerationInboxSubject(
                    type: "com.atproto.admin.defs#repoRef",
                    did: "did:plc:target",
                    uri: nil,
                    cid: nil,
                    convoId: nil,
                    messageId: nil
                )
                : ModerationInboxSubject(
                    type: "com.atproto.repo.strongRef",
                    did: nil,
                    uri: "at://did:plc:spam/app.bsky.feed.post/abc",
                    cid: "bafyrei",
                    convoId: nil,
                    messageId: nil
                ),
            status: resolved ? "resolved" : "pending",
            createdAt: resolved ? "2026-12-12T15:30:00.000Z" : "2026-12-19T09:12:00.000Z",
            updatedAt: resolved ? "2026-12-14T08:00:00.000Z" : "2026-12-19T09:12:00.000Z",
            record: resolved ? nil : .object([
                "$type": .string("app.bsky.feed.post"),
                "text": .string("Buy cheap followers now!"),
            ]),
            accountStatus: .init(enforcement: resolved ? "labeled" : "none", hosting: "active"),
            subjectStatus: resolved ? nil : .init(takendown: false, deleted: false)
        )
        return ModerationInboxReportDetailResponse(
            report: report,
            resolution: resolved
                ? ModerationInboxResolution(
                    outcome: "actionTaken",
                    actionTaken: "label",
                    scope: "network",
                    resolvedAt: "2026-12-14T08:00:00.000Z"
                )
                : nil
        )
    }

    override func fetchModerationInboxNotifications(
        limit _: Int,
        cursor _: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> ModerationInboxNotificationsResponse {
        try await Task.sleep(for: .milliseconds(100))
        return ModerationInboxNotificationsResponse(
            cursor: nil,
            notifications: [
                ModerationInboxNotification(
                    id: 5001,
                    reason: "actionTaken",
                    target: ModerationInboxNotificationTarget(
                        type: "tools.ozone.inbox.defs#subjectRef",
                        reportId: nil,
                        subject: ModerationInboxSubject(
                            type: "com.atproto.repo.strongRef",
                            did: nil,
                            uri: "at://did:plc:self/app.bsky.graph.list/42",
                            cid: "bafyre",
                            convoId: nil,
                            messageId: nil
                        ),
                        status: nil,
                        actionType: "labelApplied",
                        actionId: 9001,
                        appealOutcome: nil,
                        standing: nil,
                        previousStanding: nil
                    ),
                    isRead: false,
                    createdAt: "2026-12-15T10:00:00.000Z"
                ),
                ModerationInboxNotification(
                    id: 5000,
                    reason: "reportResolved",
                    target: ModerationInboxNotificationTarget(
                        type: "tools.ozone.inbox.defs#reportRef",
                        reportId: 100,
                        subject: nil,
                        status: "resolved",
                        actionType: nil,
                        actionId: nil,
                        appealOutcome: nil,
                        standing: nil,
                        previousStanding: nil
                    ),
                    isRead: true,
                    createdAt: "2026-12-14T08:00:00.000Z"
                ),
            ]
        )
    }

    override func fetchModerationInboxActionedSubject(
        subject: String,
        limit _: Int,
        cursor _: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> ModerationInboxSubjectDetail {
        try await Task.sleep(for: .milliseconds(120))
        let isList = subject.contains("app.bsky.graph.list")
        return ModerationInboxSubjectDetail(
            src: "did:plc:ar7c4by46qjdydhdevvrndac",
            subject: ModerationInboxSubject(
                type: "com.atproto.repo.strongRef",
                did: nil,
                uri: subject,
                cid: "bafyre",
                convoId: nil,
                messageId: nil
            ),
            record: isList
                ? .object([
                    "$type": .string("app.bsky.graph.list"),
                    "name": .string("Spam Watch"),
                    "description": .string("Accounts to block"),
                ])
                : .object([
                    "$type": .string("app.bsky.feed.post"),
                    "text": .string("Buy cheap followers now!"),
                ]),
            account: ModerationInboxReportedAccount(
                handle: "andreas.ruling",
                profile: .object([
                    "displayName": .string("Der Post-Quantum-Andreas 🌈"),
                ])
            ),
            enforcement: ModerationInboxEnforcement(
                state: "labeled",
                scope: "network",
                expiresAt: nil,
                labels: ["spam"]
            ),
            appeal: ModerationInboxAppeal(
                state: "none",
                appealedAt: nil,
                resolvedAt: nil,
                note: nil,
                outcome: nil,
                appealedAction: nil,
                resolutionAction: nil,
                appealableUntil: "2027-01-10T00:00:00.000Z"
            ),
            availableActions: ["appeal"],
            actions: [
                ModerationInboxAction(
                    id: 9001,
                    type: "labelApplied",
                    scope: "network",
                    createdAt: "2026-12-15T10:00:00.000Z",
                    reversedAt: nil,
                    expiresAt: nil,
                    labels: ["spam"],
                    policies: nil
                ),
            ],
            cursor: nil,
            reports: ModerationInboxReportsSummary(
                reasonTypes: [ModerationReportReasonType.misleadingSpam.rawValue],
                firstReportedOn: "2026-12-10T00:00:00.000Z",
                lastReportedOn: "2026-12-15T00:00:00.000Z"
            ),
            isRead: false,
            createdAt: "2026-12-15T10:00:00.000Z",
            updatedAt: "2026-12-15T10:00:00.000Z"
        )
    }

    override func appealModerationInboxSubject(
        subject _: ModerationInboxSubject,
        reason _: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> ModerationInboxActionedSubject {
        try await Task.sleep(for: .milliseconds(120))
        throw BlueskyAPIError.server("Appeals are disabled in preview data.")
    }

    override func fetchModerationInboxActionedSubjects(
        filter _: String,
        limit _: Int,
        cursor _: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> ModerationInboxActionedSubjectsResponse {
        try await Task.sleep(for: .milliseconds(120))
        return ModerationInboxActionedSubjectsResponse(
            cursor: nil,
            subjects: [
                ModerationInboxActionedSubject(
                    src: "did:plc:ar7c4by46qjdydhdevvrndac",
                    subject: ModerationInboxSubject(
                        type: "com.atproto.repo.strongRef",
                        did: nil,
                        uri: "at://did:plc:self/app.bsky.feed.post/xyz",
                        cid: "bafyref",
                        convoId: nil,
                        messageId: nil
                    ),
                    enforcement: ModerationInboxEnforcement(
                        state: "labeled",
                        scope: "network",
                        expiresAt: nil,
                        labels: ["spam"]
                    ),
                    appeal: ModerationInboxAppeal(
                        state: "none",
                        appealedAt: nil,
                        resolvedAt: nil,
                        note: nil,
                        outcome: nil,
                        appealedAction: nil,
                        resolutionAction: nil,
                        appealableUntil: "2027-01-10T00:00:00.000Z"
                    ),
                    availableActions: ["appeal"],
                    latestAction: ModerationInboxAction(
                        id: 9001,
                        type: "labelApplied",
                        scope: "network",
                        createdAt: "2026-12-15T10:00:00.000Z",
                        reversedAt: nil,
                        expiresAt: nil,
                        labels: ["spam"],
                        policies: nil
                    ),
                    actionCount: 1,
                    isRead: false,
                    createdAt: "2026-12-15T10:00:00.000Z",
                    updatedAt: "2026-12-15T10:00:00.000Z"
                ),
            ]
        )
    }

    override func fetchModerationInboxAccountStatus(
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> ModerationInboxAccountStatus {
        try await Task.sleep(for: .milliseconds(100))
        return ModerationInboxAccountStatus(
            src: "did:plc:ar7c4by46qjdydhdevvrndac",
            standing: "good",
            hasActiveStrikes: false,
            enforcement: ModerationInboxEnforcement(state: "none", scope: nil, expiresAt: nil, labels: nil),
            updatedAt: "2026-12-15T10:00:00.000Z",
            expiresAt: nil
        )
    }

    override func fetchFollowers(
        actor _: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> [BlueskyActor] {
        try await Task.sleep(for: .milliseconds(200))
        return previewActors
    }

    override func fetchFollowersPage(
        actor _: String,
        cursor: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> PagedActorSearch {
        try await Task.sleep(for: .milliseconds(120))
        let pageSize = 3
        let startIndex = Int(cursor ?? "0") ?? 0
        let endIndex = min(startIndex + pageSize, previewActors.count)
        let nextCursor = endIndex < previewActors.count ? String(endIndex) : nil
        return PagedActorSearch(
            actors: Array(previewActors[startIndex ..< endIndex]),
            cursor: nextCursor
        )
    }

    override func fetchFollowing(
        actor _: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> [BlueskyActor] {
        try await Task.sleep(for: .milliseconds(200))
        return previewActors
    }

    override func fetchFollowingPage(
        actor _: String,
        cursor: String?,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> PagedActorSearch {
        try await Task.sleep(for: .milliseconds(120))
        let pageSize = 3
        let startIndex = Int(cursor ?? "0") ?? 0
        let endIndex = min(startIndex + pageSize, previewActors.count)
        let nextCursor = endIndex < previewActors.count ? String(endIndex) : nil
        return PagedActorSearch(
            actors: Array(previewActors[startIndex ..< endIndex]),
            cursor: nextCursor
        )
    }

    override func fetchProfile(
        did actorDID: String,
        account: AppAccount,
        appPassword _: String?,
        forceRefresh _: Bool = false
    ) async throws -> BlueskyProfile {
        try await Task.sleep(for: .milliseconds(120))

        // The viewer's own profile must echo the account's identity, exactly as a real PDS does.
        // The canned demo actor made `AccountStore.refreshAccountProfiles` rewrite saved accounts
        // to "alice.bsky.social" / "Alice Chen" on every refresh (and persist that).
        let isViewerProfile = actorDID == account.did || actorDID == account.handle

        return BlueskyProfile(
            id: actorDID,
            did: account.did ?? actorDID,
            handle: isViewerProfile ? account.handle : "alice.bsky.social",
            displayName: isViewerProfile ? account.displayName : "Alice Chen",
            description: "Community moderation and list curation.",
            websiteURL: URL(string: "https://example.com"),
            avatarURL: nil,
            bannerURL: nil,
            followersCount: 1200,
            followsCount: 340,
            postsCount: 89,
            listsCount: 3,
            starterPacksCount: 1,
            createdAt: .now.addingTimeInterval(-86400 * 200),
            labels: ["spam", "bot"],
            viewerState: BlueskyViewerState(
                muted: false,
                blockedBy: false,
                isBlocking: false,
                blockingRecordURI: nil,
                isFollowing: true,
                followingRecordURI: "at://did:plc:preview/app.bsky.graph.follow/1",
                followsYou: false,
                mutedByListName: nil,
                blockingByListName: []
            )
        )
    }

    override func inspectProfile(
        query: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> ProfileInspection {
        try await Task.sleep(for: .milliseconds(150))

        return ProfileInspection(
            profile: BlueskyProfile(
                id: "did:plc:preview-inspect",
                did: "did:plc:preview-inspect",
                handle: query.isEmpty ? "example.bsky.social" : query,
                displayName: "Example Profile",
                description: "Preview inspector data modeled after a public blocklist lookup.",
                websiteURL: URL(string: "https://bsky.app"),
                avatarURL: nil,
                bannerURL: nil,
                followersCount: 5400,
                followsCount: 420,
                postsCount: 128,
                listsCount: 4,
                starterPacksCount: 2,
                createdAt: .now.addingTimeInterval(-86400 * 500),
                labels: ["bot", "spam"],
                viewerState: BlueskyViewerState(
                    muted: false,
                    blockedBy: false,
                    isBlocking: true,
                    blockingRecordURI: "at://did:plc:preview/app.bsky.graph.block/1",
                    isFollowing: true,
                    followingRecordURI: "at://did:plc:preview/app.bsky.graph.follow/1",
                    followsYou: false,
                    mutedByListName: nil,
                    blockingByListName: ["Reply Filters"]
                )
            ),
            listMemberships: [
                ProfileListMembership(
                    listURI: "at://did:plc:preview/app.bsky.graph.list/1",
                    name: "Reply Filters",
                    kind: .moderation,
                    memberCount: 42,
                    isMember: true,
                    listItemRecordURI: "at://did:plc:preview/app.bsky.graph.listitem/42"
                ),
                ProfileListMembership(
                    listURI: "at://did:plc:preview/app.bsky.graph.list/2",
                    name: "Trusted Sources",
                    kind: .regular,
                    memberCount: 67,
                    isMember: false,
                    listItemRecordURI: nil
                ),
            ],
            starterPackMemberships: [
                ProfileStarterPackMembership(
                    uri: "at://did:plc:preview/app.bsky.graph.starterpack/1",
                    name: "Safety Starter Pack",
                    memberCount: 25,
                    joinedAllTimeCount: 340,
                    isMember: true
                ),
            ]
        )
    }

    override func fetchListMemberships(
        for targetDID: String,
        account _: AppAccount,
        appPassword _: String?
    ) async -> [ProfileListMembership] {
        try? await Task.sleep(for: .milliseconds(80))
        return [
            ProfileListMembership(
                listURI: "at://did:plc:preview/app.bsky.graph.list/1",
                name: "Reply Filters",
                kind: .moderation,
                memberCount: 42,
                isMember: targetDID == "did:plc:preview-inspect",
                listItemRecordURI: targetDID == "did:plc:preview-inspect" ? "at://did:plc:preview/app.bsky.graph.listitem/42" : nil
            ),
            ProfileListMembership(
                listURI: "at://did:plc:preview/app.bsky.graph.list/2",
                name: "Trusted Sources",
                kind: .regular,
                memberCount: 67,
                isMember: false,
                listItemRecordURI: nil
            ),
        ]
    }

    override func fetchActorLists(actor: String, account _: AppAccount, appPassword _: String?) async throws -> [BlueskyList] {
        try await Task.sleep(for: .milliseconds(80))
        return [
            BlueskyList(
                id: "\(actor)-mod-1",
                name: "Spam Watch",
                description: "Accounts frequently reported for spam patterns.",
                memberCount: 120,
                kind: .moderation,
                cid: "cid-mod-1"
            ),
            BlueskyList(
                id: "\(actor)-mod-2",
                name: "Reply Filters",
                description: "Aggressive reply actors tracked for moderation review.",
                memberCount: 42,
                kind: .moderation,
                cid: "cid-mod-2"
            ),
            BlueskyList(
                id: "\(actor)-list-1",
                name: "Trusted Sources",
                description: "Accounts curated for signal over noise.",
                memberCount: 65,
                kind: .regular,
                cid: "cid-list-1"
            ),
        ]
    }

    override func fetchList(
        uri: String,
        account: AppAccount,
        appPassword: String?
    ) async throws -> BlueskyList? {
        try await fetchLists(for: account, appPassword: appPassword).first { $0.id == uri }
    }

    override func fetchBlockedActors(
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> BlocklistResult {
        try await Task.sleep(for: .milliseconds(80))
        let actors = [
            BlueskyActor(did: "did:plc:blocked1", handle: "spam.bsky.social", displayName: "Spam Account"),
            BlueskyActor(did: "did:plc:blocked2", handle: "troll.bsky.social", displayName: "Troll Account"),
        ]
        return BlocklistResult(actors: actors, totalCount: actors.count)
    }

    override func fetchBlockedByActors(
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> BlocklistResult {
        try await Task.sleep(for: .milliseconds(80))
        return BlocklistResult(actors: [], totalCount: 0)
    }

    override func fetchBlockedByActors(
        account: AppAccount,
        appPassword: String?,
        onProgress _: (@MainActor @Sendable (Int) async -> Void)?,
        onActors _: (@MainActor @Sendable ([BlueskyActor]) async -> Void)?
    ) async throws -> BlocklistResult {
        try await fetchBlockedByActors(account: account, appPassword: appPassword)
    }

    override func fetchBlockingCount(for _: AppAccount, forceRefresh _: Bool = false) async throws -> Int {
        2
    }

    override func fetchBlockedByCount(for _: AppAccount, forceRefresh _: Bool = false) async throws -> Int {
        0
    }

    override func fetchUnblockedBlockersCount(for _: AppAccount) async throws -> Int {
        0
    }

    override func fetchBlockedDIDs(for _: AppAccount) async throws -> Set<String> {
        ["did:plc:blocked1", "did:plc:blocked2"]
    }

    override func fetchBlockerDIDs(for _: AppAccount) async throws -> Set<String> {
        []
    }

    override func blockActor(
        did _: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws {
        try await Task.sleep(for: .milliseconds(120))
    }

    override func fetchExistingBlockedDIDs(account _: AppAccount, appPassword _: String?) async throws -> Set<String> {
        try await Task.sleep(for: .milliseconds(50))
        return []
    }

    override func unblockActor(
        recordURI _: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws {
        try await Task.sleep(for: .milliseconds(120))
    }

    override func softBlockActor(
        did _: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws {
        try await Task.sleep(for: .milliseconds(250))
    }

    override func fetchExistingBlockRecordURIs(account _: AppAccount, appPassword _: String?) async throws -> [String: String] {
        try await Task.sleep(for: .milliseconds(50))
        return [:]
    }

    override func muteActor(
        did _: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws {
        try await Task.sleep(for: .milliseconds(120))
    }

    override func followActor(
        did _: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws -> String {
        try await Task.sleep(for: .milliseconds(120))
        return "at://preview/app.bsky.graph.follow/preview"
    }

    override func unfollowActor(
        recordURI _: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws {
        try await Task.sleep(for: .milliseconds(120))
    }

    override func unmuteActor(
        did _: String,
        account _: AppAccount,
        appPassword _: String?
    ) async throws {
        try await Task.sleep(for: .milliseconds(120))
    }

    override func searchPosts(q _: String, mentions _: String? = nil, sort _: String? = nil, cursor: String? = nil, limit _: Int = 25, account _: AppAccount, appPassword _: String?) async throws -> SearchPostsResponse {
        try await Task.sleep(for: .milliseconds(120))

        let previewEntries: [RichFeedEntry] = previewActors.enumerated().map { index, actor in
            RichFeedEntry(
                post: RichPost(
                    uri: "at://\(actor.did)/app.bsky.feed.post/\(UUID().uuidString)",
                    cid: "preview-cid-\(index)",
                    author: RichAuthor(did: actor.did, handle: actor.handle, displayName: actor.displayName, avatar: nil),
                    record: RichRecord(text: "Hey @user this is a mention! Check out this post \(index + 1)", createdAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-Double(index) * 3600))),
                    embed: nil,
                    viewer: nil,
                    replyCount: Int.random(in: 0 ... 10),
                    repostCount: Int.random(in: 0 ... 5),
                    likeCount: Int.random(in: 0 ... 20),
                    indexedAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-Double(index) * 3600))
                ),
                reply: nil
            )
        }

        let pageSize = 3
        let startIndex = Int(cursor ?? "0") ?? 0
        let endIndex = min(startIndex + pageSize, previewEntries.count)
        let nextCursor = endIndex < previewEntries.count ? String(endIndex) : nil

        return SearchPostsResponse(
            cursor: nextCursor,
            hitsTotal: previewEntries.count,
            posts: previewEntries[startIndex ..< endIndex].map(\.post)
        )
    }

    override func fetchListFeed(listURI _: String, cursor: String? = nil, limit: Int = 50, account _: AppAccount, appPassword _: String?) async throws -> RichFeedResponse {
        try await Task.sleep(for: .milliseconds(120))

        let previewEntries: [RichFeedEntry] = previewActors.enumerated().map { index, actor in
            RichFeedEntry(
                post: RichPost(
                    uri: "at://\(actor.did)/app.bsky.feed.post/list-preview-\(index + 1)",
                    cid: "preview-list-cid-\(index)",
                    author: RichAuthor(did: actor.did, handle: actor.handle, displayName: actor.displayName, avatar: nil),
                    record: RichRecord(text: "List timeline preview post \(index + 1)", createdAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-Double(index) * 3600))),
                    embed: nil,
                    viewer: nil,
                    replyCount: index % 3,
                    repostCount: index,
                    likeCount: index * 2,
                    indexedAt: ISO8601DateFormatter().string(from: Date().addingTimeInterval(-Double(index) * 3600))
                ),
                reply: nil
            )
        }

        let startIndex = Int(cursor ?? "0") ?? 0
        let endIndex = min(startIndex + max(1, limit), previewEntries.count)
        let nextCursor = endIndex < previewEntries.count ? String(endIndex) : nil

        return RichFeedResponse(
            cursor: nextCursor,
            feed: Array(previewEntries[startIndex ..< endIndex])
        )
    }

    private func previewMembers(for list: BlueskyList) -> [BlueskyListMember] {
        let now = Date()
        return previewActors.enumerated().map { index, actor in
            BlueskyListMember(
                recordURI: "at://did:plc:preview/\(list.id)/app.bsky.graph.listitem/\(index + 1)",
                actor: actor,
                createdAt: now.addingTimeInterval(-Double(index) * 86400 * 7)
            )
        }
    }
}
