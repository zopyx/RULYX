import Foundation
import Observation

// MARK: - TriageScope

/// Signal scopes available in Triage. Feeds (notifications, mentions, followers)
/// are filtered from one queue instead of living in separate tabs.
enum TriageScope: String, CaseIterable, Identifiable {
    case all
    case mentions
    case notifications
    case followers

    var id: String {
        rawValue
    }

    /// Whether a notification reason belongs to this scope.
    func includes(reason: String) -> Bool {
        switch self {
        case .all:
            true
        case .mentions:
            Self.mentionReasons.contains(reason)
        case .notifications:
            !Self.mentionReasons.contains(reason) && reason != "follow"
        case .followers:
            reason == "follow"
        }
    }

    /// Reasons that need a moderation decision by default.
    static let mentionReasons: Set<String> = ["mention", "reply", "quote"]
    static let decisionReasons: Set<String> = mentionReasons.union(["follow"])
}

// MARK: - TriageCategory

/// Queue grouping: items that ask for a decision vs. background activity.
enum TriageCategory {
    case decision
    case fyi
}

// MARK: - TriageItem

/// One card in the Triage queue, derived from a notification plus its related post.
struct TriageItem: Identifiable {
    let notification: NotificationItem
    let relatedPost: RichPost?
    let relatedPostURI: String?

    var id: String {
        notification.id
    }

    var reason: String {
        notification.reason
    }

    var category: TriageCategory {
        TriageScope.decisionReasons.contains(reason) ? .decision : .fyi
    }

    var authorDID: String {
        notification.author.did
    }

    var authorHandle: String {
        notification.author.handle
    }

    var authorDisplayName: String {
        notification.author.displayName.flatMap { $0.isEmpty ? nil : $0 } ?? notification.author.handle
    }

    var authorAvatarURL: URL? {
        URL(string: notification.author.avatar ?? "")
    }

    /// Post text to show on the card, when the notification carries a post.
    var postText: String? {
        let text = relatedPost?.record?.text ?? ""
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : text
    }

    /// Parsed timestamp of the notification.
    var createdAt: Date? {
        SharedDateFormatters.parseISO8601(notification.indexedAt)
    }

    /// Thread URI to open when tapping the quoted post.
    var openablePostURI: String? {
        relatedPost?.uri ?? relatedPostURI
    }
}

// MARK: - TriageUndo

/// A reversible action shown in the 5-second undo toast.
struct TriageUndo: Identifiable {
    let id = UUID()
    let message: String
    /// Runs the inverse mutation. Returns `false` when the inverse could not be
    /// applied (e.g. the block record URI was not found) so the UI can report it.
    let undo: @MainActor () async -> Bool
}

// MARK: - TriageViewModel

/// Drives the Triage root: loads notifications, builds the attention queue,
/// and performs moderation actions with a 5-second undo window.
@MainActor
@Observable
final class TriageViewModel {
    // MARK: - Published State

    private(set) var items: [TriageItem] = []
    private(set) var state: TimelineState = .initialLoading
    var scope: TriageScope = .all
    private(set) var resolvedIDs: Set<String> = []
    private(set) var dismissedIDs: Set<String> = []
    private(set) var busyIDs: Set<String> = []
    private(set) var undo: TriageUndo?
    private(set) var availableLists: [BlueskyList] = []
    var errorMessage: String?

    // MARK: - Private State

    private var cursor: String?
    private var undoTimer: Task<Void, Never>?

    // MARK: - Derived Data

    /// Items that are still open (not acted upon, not dismissed) within the active scope.
    var visibleItems: [TriageItem] {
        items.filter { item in
            !resolvedIDs.contains(item.id)
                && !dismissedIDs.contains(item.id)
                && scope.includes(reason: item.reason)
        }
    }

    /// Open items for one queue section within the active scope.
    func items(in category: TriageCategory) -> [TriageItem] {
        visibleItems.filter { $0.category == category }
    }

    /// Open-item count for a scope chip, independent of the active scope.
    func count(for scope: TriageScope) -> Int {
        items.reduce(0) { partial, item in
            let open = !resolvedIDs.contains(item.id) && !dismissedIDs.contains(item.id)
            return partial + (open && scope.includes(reason: item.reason) ? 1 : 0)
        }
    }

    // MARK: - Loading

    /// Initial load. Does nothing once items were loaded for this account.
    func load(account: AppAccount, appPassword: String?, using client: LiveBlueskyClient) async {
        guard state == .initialLoading else { return }
        await fetchNotifications(account: account, appPassword: appPassword, using: client, append: false)
    }

    /// Pull-to-refresh: reloads the newest notifications from scratch.
    func refresh(account: AppAccount, appPassword: String?, using client: LiveBlueskyClient) async {
        state = .refreshing
        await fetchNotifications(account: account, appPassword: appPassword, using: client, append: false)
    }

    /// Loads the next page of notifications.
    func loadMore(account: AppAccount, appPassword: String?, using client: LiveBlueskyClient) async {
        guard cursor != nil, state != .loadingMore else { return }
        state = .loadingMore
        await fetchNotifications(account: account, appPassword: appPassword, using: client, append: true)
    }

    /// Loads the lists available as "Add to list" targets (owned Bluesky lists).
    func loadLists(account: AppAccount, appPassword: String?, using client: LiveBlueskyClient) async {
        guard availableLists.isEmpty else { return }
        do {
            let lists = try await client.fetchLists(for: account, appPassword: appPassword)
            availableLists = lists.sorted { lhs, rhs in
                if lhs.kind != rhs.kind { return lhs.kind.sortOrder < rhs.kind.sortOrder }
                return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
            }
        } catch {
            AppLogger.moderation.error("Triage list load failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Clears all state (account switch).
    func reset() {
        undoTimer?.cancel()
        undoTimer = nil
        items = []
        state = .initialLoading
        cursor = nil
        resolvedIDs = []
        dismissedIDs = []
        busyIDs = []
        undo = nil
        availableLists = []
        errorMessage = nil
    }

    // MARK: - Actions

    /// Blocks the item's author. Undo removes the block record if it can be resolved.
    func block(
        _ item: TriageItem,
        account: AppAccount,
        appPassword: String?,
        using client: LiveBlueskyClient,
        workspaceStore: ModerationWorkspaceStore
    ) async {
        guard beginAction(for: item) else { return }
        defer { busyIDs.remove(item.id) }
        let did = item.authorDID
        do {
            try await client.blockActor(did: did, account: account, appPassword: appPassword)
            Haptics.success()
            workspaceStore.recordOperation(ModerationOperationLogEntry(
                title: loc("actions.block"),
                summary: item.authorHandle,
                succeededHandles: [item.authorHandle],
                failedHandles: []
            ))
            resolve(item)
            setUndo(message: loc("triage.toast.blocked").replacingOccurrences(of: "{handle}", with: item.authorHandle)) { [weak self] in
                guard let uris = try? await client.fetchExistingBlockRecordURIs(account: account, appPassword: appPassword),
                      let recordURI = uris[did]
                else { return false }
                do {
                    try await client.unblockActor(recordURI: recordURI, account: account, appPassword: appPassword)
                    self?.restore(item)
                    return true
                } catch {
                    return false
                }
            }
        } catch {
            fail(error)
        }
    }

    /// Mutes the item's author. Undo unmutes.
    func mute(
        _ item: TriageItem,
        account: AppAccount,
        appPassword: String?,
        using client: LiveBlueskyClient,
        workspaceStore: ModerationWorkspaceStore
    ) async {
        guard beginAction(for: item) else { return }
        defer { busyIDs.remove(item.id) }
        let did = item.authorDID
        do {
            try await client.muteActor(did: did, account: account, appPassword: appPassword)
            Haptics.success()
            workspaceStore.recordOperation(ModerationOperationLogEntry(
                title: loc("actions.mute"),
                summary: item.authorHandle,
                succeededHandles: [item.authorHandle],
                failedHandles: []
            ))
            resolve(item)
            setUndo(message: loc("triage.toast.muted").replacingOccurrences(of: "{handle}", with: item.authorHandle)) { [weak self] in
                do {
                    try await client.unmuteActor(did: did, account: account, appPassword: appPassword)
                    self?.restore(item)
                    return true
                } catch {
                    return false
                }
            }
        } catch {
            fail(error)
        }
    }

    /// Adds the item's author to a list (internal lists included). Undo removes the membership.
    func addToList(
        _ item: TriageItem,
        list: BlueskyList,
        account: AppAccount,
        appPassword: String?,
        using client: LiveBlueskyClient,
        internalListStore: InternalListStore,
        workspaceStore: ModerationWorkspaceStore
    ) async {
        guard beginAction(for: item) else { return }
        defer { busyIDs.remove(item.id) }
        let did = item.authorDID
        do {
            if list.kind == .internal {
                let listID = internalListStore.listID(from: list.id)
                internalListStore.addMember(
                    did: did,
                    handle: item.authorHandle,
                    displayName: item.authorDisplayName,
                    avatarURL: item.notification.author.avatar,
                    to: listID
                )
                resolve(item)
                setUndo(
                    message: loc("triage.toast.added_to_list")
                        .replacingOccurrences(of: "{handle}", with: item.authorHandle)
                        .replacingOccurrences(of: "{list}", with: list.name)
                ) { [weak self] in
                    internalListStore.removeMember(did: did, from: listID)
                    self?.restore(item)
                    return true
                }
            } else {
                let recordURI = try await client.addActor(did: did, to: list, account: account, appPassword: appPassword)
                resolve(item)
                setUndo(
                    message: loc("triage.toast.added_to_list")
                        .replacingOccurrences(of: "{handle}", with: item.authorHandle)
                        .replacingOccurrences(of: "{list}", with: list.name)
                ) { [weak self] in
                    do {
                        try await client.removeMember(recordURI: recordURI, account: account, appPassword: appPassword)
                        self?.restore(item)
                        return true
                    } catch {
                        return false
                    }
                }
            }
            Haptics.success()
            workspaceStore.recordOperation(ModerationOperationLogEntry(
                title: loc("actions.add_to_list"),
                summary: "\(item.authorHandle) → \(list.name)",
                succeededHandles: [item.authorHandle],
                failedHandles: []
            ))
        } catch {
            fail(error)
        }
    }

    /// Locally dismisses an item from the queue (no network call).
    func dismiss(_ item: TriageItem) {
        dismissedIDs.insert(item.id)
        Haptics.selection()
    }

    /// Runs the pending undo action and clears the toast.
    func performUndo() async {
        guard let action = undo else { return }
        clearUndo()
        let succeeded = await action.undo()
        if succeeded {
            Haptics.success()
        } else {
            Haptics.error()
            errorMessage = loc("triage.undo.failed")
        }
    }

    /// Clears the transient error banner.
    func clearError() {
        errorMessage = nil
    }

    // MARK: - Private Helpers

    private func beginAction(for item: TriageItem) -> Bool {
        guard !busyIDs.contains(item.id), !resolvedIDs.contains(item.id) else { return false }
        busyIDs.insert(item.id)
        return true
    }

    private func resolve(_ item: TriageItem) {
        resolvedIDs.insert(item.id)
    }

    private func restore(_ item: TriageItem) {
        resolvedIDs.remove(item.id)
    }

    private func fail(_ error: Error) {
        Haptics.error()
        errorMessage = AppError.userMessage(from: error)
    }

    private func setUndo(message: String, undo action: @escaping @MainActor () async -> Bool) {
        undoTimer?.cancel()
        let newUndo = TriageUndo(message: message, undo: action)
        undo = newUndo
        undoTimer = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            if self?.undo?.id == newUndo.id {
                self?.undo = nil
            }
        }
    }

    private func clearUndo() {
        undoTimer?.cancel()
        undoTimer = nil
        undo = nil
    }

    private func fetchNotifications(
        account: AppAccount,
        appPassword: String?,
        using client: LiveBlueskyClient,
        append: Bool
    ) async {
        do {
            let response = try await client.fetchNotifications(
                cursor: append ? cursor : nil,
                account: account,
                appPassword: appPassword
            )
            let newItems = await buildItems(for: response.notifications, account: account, appPassword: appPassword, using: client)
            if append {
                let existing = Set(items.map(\.id))
                items.append(contentsOf: newItems.filter { !existing.contains($0.id) })
            } else {
                items = newItems
            }
            cursor = response.cursor
            if items.isEmpty {
                state = .empty
            } else {
                state = response.cursor == nil ? .exhausted : .loaded
            }
        } catch {
            guard !AppError.isCancellation(error) else { return }
            if append {
                state = .loadMoreFailed(AppError.userMessage(from: error))
            } else {
                state = .failed(AppError.userMessage(from: error))
            }
        }
    }

    /// Enriches notifications with their related posts in one batch request.
    private func buildItems(
        for notifications: [NotificationItem],
        account _: AppAccount,
        appPassword _: String?,
        using client: LiveBlueskyClient
    ) async -> [TriageItem] {
        let uris = notifications.compactMap { Self.postURI(for: $0) }
        var posts: [String: RichPost] = [:]
        if !uris.isEmpty, let fetched = try? await client.fetchPosts(uris: Array(Set(uris))) {
            for post in fetched {
                posts[post.uri] = post
            }
        }
        return notifications.map { notification in
            let uri = Self.postURI(for: notification)
            return TriageItem(
                notification: notification,
                relatedPost: uri.flatMap { posts[$0] },
                relatedPostURI: uri
            )
        }
    }

    /// Extracts the post URI relevant for a notification reason.
    static func postURI(for notification: NotificationItem) -> String? {
        switch notification.reason {
        case "like":
            if notification.isRepostSubject {
                return notification.record?.subjectUri ?? notification.reasonSubject
            }
            return notification.reasonSubject
        case "repost":
            return notification.reasonSubject
        case "like-via-repost", "repost-via-repost":
            return notification.record?.subjectUri ?? notification.reasonSubject
        case "reply", "quote", "mention":
            return notification.uri
        case "follow":
            return nil
        default:
            return notification.reasonSubject ?? notification.uri
        }
    }

    /// Localized reason text, reusing the notification reason strings.
    static func reasonText(for reason: String) -> String {
        switch reason {
        case "like": loc("notifications.reason.like")
        case "like-via-repost": loc("notifications.reason.like_repost")
        case "repost": loc("notifications.reason.repost")
        case "repost-via-repost": loc("notifications.reason.repost_repost")
        case "follow": loc("notifications.reason.follow")
        case "reply": loc("notifications.reason.reply")
        case "quote": loc("notifications.reason.quote")
        case "mention": loc("notifications.reason.mention")
        case "starterpack_joined": loc("notifications.reason.starterpack_joined")
        case "subscribed-post": loc("notifications.reason.subscribed_post")
        default: reason
        }
    }
}
