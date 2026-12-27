import Combine
import Foundation
import UIKit
import UserNotifications

/// Manages Bluesky direct messaging conversations: loading, sending, event-driven
/// log processing, and push-driven incremental sync.
///
/// The store uses an event loop that responds to push notifications and
/// app-lifecycle signals. Polling is adaptive: 5 seconds while a chat view is
/// visible and 30 seconds otherwise. External actors trigger an immediate sync
/// via `signalSync()`.
@MainActor
final class ChatStore: ObservableObject {
    private struct ChatAccountContext: Equatable {
        let generation: UUID
        let accountID: AppAccount.ID
        let did: String?
    }

    /// Local-only per-account conversation flags persisted in `UserDefaults`.
    /// Pins, archives, local "mark as unread" marks and timed mutes have no server-side
    /// counterpart, so they live on-device and are scoped per account DID.
    private struct LocalConversationPreferences: Codable {
        var pinnedConvoIDs: Set<String> = []
        var archivedConvoIDs: Set<String> = []
        var locallyUnreadConvoIDs: Set<String> = []
        var muteUntilByConvoID: [String: Date] = [:]
    }

    /// All conversations, sorted by `lastMessageAt` descending.
    @Published private(set) var conversations: [ChatConversation] = []
    /// Messages keyed by conversation ID. Newest messages are at the end of each array.
    @Published private(set) var messages: [String: [ChatMessageKind]] = [:]
    /// `true` while the initial conversation list is loading.
    @Published private(set) var isLoadingConvos = false
    /// `true` while messages for a conversation are loading.
    @Published private(set) var isLoadingMessages = false
    /// `true` while older messages are being paginated.
    @Published private(set) var isLoadingMoreMessages = false
    /// `true` while a message is being sent.
    @Published private(set) var isSendingMessage = false
    /// Whether more paginated messages are available, keyed by conversation ID.
    @Published private(set) var hasMoreMessages: [String: Bool] = [:]
    /// The last conversation-level error that occurred.
    @Published var error: Error?
    /// The last message-level error that occurred.
    @Published var messageError: Error?
    /// Short user-visible status shown while switching chat accounts.
    @Published var statusMessage: String?
    /// Conversations the user pinned locally, scoped to the active account.
    @Published private(set) var pinnedConvoIDs: Set<String> = []
    /// Conversations the user archived locally, scoped to the active account.
    @Published private(set) var archivedConvoIDs: Set<String> = []
    /// Conversations marked unread locally, scoped to the active account.
    @Published private(set) var locallyUnreadConvoIDs: Set<String> = []
    /// Local mute expiry keyed by conversation ID. The chat API only knows an indefinite
    /// mute, so finite mute durations are tracked on-device and cleaned up when they lapse.
    @Published private(set) var muteUntilByConvoID: [String: Date] = [:]

    /// The underlying chat service (network layer).
    private let chatService: ChatServicing
    /// UserDefaults used to persist local conversation flags.
    private let defaults: UserDefaults
    /// Cursor for paginating the conversation list.
    private var convosCursor: String?
    /// Cursor for the chat event log (polling).
    private var logCursor: String?
    /// Cursors for paginating messages, keyed by conversation ID.
    private var messageCursors: [String: String] = [:]
    /// The polling task for real-time event delivery.
    private var pollingTask: Task<Void, Never>?
    /// Guards against rapid redundant syncs from push notifications.
    private var lastSyncDate: Date = .distantPast
    /// The current chat loading context. Any response from an older context is discarded.
    private var activeContext: ChatAccountContext?
    /// The stored account ID for the active chat context.
    private var activeAccountID: AppAccount.ID?
    /// The currently active account.
    private var activeAccount: AppAccount?
    /// The app password for the active account.
    private var activeAppPassword: String?
    /// The ID of the conversation currently visible in the UI (for incremental updates).
    private var visibleConversationID: String?
    /// The DID of the currently active account (used to compute unread increments).
    private(set) var currentAccountDID: String?
    /// The task responsible for dismissing transient status text.
    private var statusDismissTask: Task<Void, Never>?
    /// Identifies the status prompt currently on screen, so an older async flow can only end the
    /// prompt it started — never one a newer rebuild has since put up.
    private var statusToken = UUID()
    /// Upper bound for a sticky prompt. A stalled chat request must not pin the banner forever:
    /// the load keeps running in the background and polling retries on its own.
    /// Internal so tests can shorten it instead of waiting 15 s.
    static var statusPromptTimeout: Duration = .seconds(15)
    /// Tokens representing currently visible chat UI views (list or detail).
    /// When non-empty, the event-log poll runs at the fast interval.
    private var chatVisibleTokens: Set<String> = []
    /// Current polling interval. Defaults to 30s and switches to 5s while chat is visible.
    private var currentPollingInterval: UInt64 = 30_000_000_000

    // MARK: - Init

    init(chatService: ChatServicing, defaults: UserDefaults = .standard) {
        self.chatService = chatService
        self.defaults = defaults
    }

    // MARK: - Account

    /// Sets the active account and password. When the stored account changes, clears all
    /// chat state so the UI immediately shows loading / empty before fresh data arrives.
    func setAccount(_ account: AppAccount?, appPassword: String?) {
        let accountDidChange = activeAccountID != account?.id || currentAccountDID != account?.did

        activeAccountID = account?.id
        activeAccount = account
        activeAppPassword = appPassword
        currentAccountDID = account?.did

        if accountDidChange {
            activeContext = account.map { ChatAccountContext(generation: UUID(), accountID: $0.id, did: $0.did) }
            stopPolling()
            resetConversationState(isLoading: account != nil)
            loadLocalPreferences()
        } else if activeContext == nil, let account {
            activeContext = ChatAccountContext(generation: UUID(), accountID: account.id, did: account.did)
            loadLocalPreferences()
        }
    }

    /// Switches chat to `account` by discarding every cached conversation/message and
    /// rebuilding the visible conversation list from the chat service response.
    /// Stale rebuilds are discarded via generation check (`isCurrentContext`) + `Task.isCancelled`.
    func rebuildConversations(for account: AppAccount?, appPassword: String?, clearCaches: Bool = false, showPrompts: Bool = false) async {
        AppLogger.persistence.info("Chat rebuild started for \(account?.handle ?? "none", privacy: .private); clearCaches=\(clearCaches, privacy: .public); showPrompts=\(showPrompts, privacy: .public)")
        activeAccountID = account?.id
        activeAccount = account
        activeAppPassword = appPassword
        currentAccountDID = account?.did
        let context = account.map { ChatAccountContext(generation: UUID(), accountID: $0.id, did: $0.did) }
        activeContext = context
        stopPolling()

        if clearCaches {
            chatService.clearCaches()
        }

        resetConversationState(isLoading: account != nil)
        loadLocalPreferences()

        var promptToken: UUID?

        if showPrompts, clearCaches {
            promptToken = setStatusMessage("Caches Cleared", autoDismiss: false)
        }

        guard let account else {
            if !showPrompts {
                statusMessage = nil
            }
            return
        }

        if showPrompts {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard !Task.isCancelled, context.map(isCurrentContext) ?? false else { return }
            let token = setStatusMessage("Reloading for \(account.handle)", autoDismiss: false)
            promptToken = token
            scheduleStatusTimeout(for: token)
        }

        guard !Task.isCancelled else {
            if let promptToken {
                dismissStatus(promptToken)
            }
            return
        }
        let loadStartedAt = Date()
        await loadConvos()
        AppLogger.persistence.info(
            "Chat rebuild finished for \(account.handle, privacy: .private) in \(Date().timeIntervalSince(loadStartedAt), privacy: .public)s; error=\(self.error?.localizedDescription ?? "none", privacy: .public)"
        )

        // Always end the prompt this flow started — success, error or a superseded context alike.
        // Previously the dismissal was skipped when the context changed mid-load, which left
        // "Reloading for …" on screen until the next account switch.
        if let promptToken {
            dismissStatus(promptToken)
        }
    }

    /// Drops all in-memory chat state after credentials are rejected, preventing
    /// stale conversations from being presented while re-authentication is pending.
    func invalidateForAuthenticationFailure(message: String?) {
        stopPolling()
        resetConversationState(isLoading: false)
        let authError = BlueskyAPIError.unauthorized(message)
        error = authError
        messageError = authError
    }

    // MARK: - Conversations

    /// Loads the first page of conversations.
    func loadConvos() async {
        guard let account = activeAccount, let context = activeContext else { return }
        isLoadingConvos = true
        error = nil
        do {
            let result = try await chatService.listConvos(account: account, appPassword: activeAppPassword, status: nil, cursor: nil)
            guard isCurrentContext(context) else {
                return
            }
            conversations = result.conversations.sorted { $0.lastMessageAt > $1.lastMessageAt }
            convosCursor = result.cursor
            // Patch any conversations where the local message cache has a newer
            // message than the server's lastMessage (e.g., just-sent messages
            // that haven't propagated to the list endpoint yet).
            patchStaleLastMessages()
            isLoadingConvos = false
        } catch {
            guard isCurrentContext(context) else { return }
            guard !AppError.isCancellation(error) else {
                isLoadingConvos = false
                return
            }
            self.error = error
            isLoadingConvos = false
        }
    }

    /// Loads the next page of conversations using the stored cursor.
    func loadMoreConvos() async {
        guard let account = activeAccount, let context = activeContext, let cursor = convosCursor else { return }
        do {
            let result = try await chatService.listConvos(account: account, appPassword: activeAppPassword, status: nil, cursor: cursor)
            guard isCurrentContext(context) else { return }
            conversations = (conversations + result.conversations).sorted { $0.lastMessageAt > $1.lastMessageAt }
            convosCursor = result.cursor
        } catch {
            guard isCurrentContext(context) else { return }
            self.error = error
        }
    }

    // MARK: - Messages

    /// Loads messages for a conversation. Marks the conversation as read after loading.
    func loadMessages(convoId: String) async {
        guard let account = activeAccount, let context = activeContext else { return }
        isLoadingMessages = true
        messageError = nil
        do {
            let result = try await chatService.getMessages(convoId: convoId, cursor: nil, limit: 50, account: account, appPassword: activeAppPassword)
            guard isCurrentContext(context) else { return }
            messages[convoId] = result.messages.reversed()
            messageCursors[convoId] = result.cursor
            hasMoreMessages[convoId] = result.cursor != nil
            isLoadingMessages = false
            // Mark the conversation as read using the last message ID.
            if let lastMessageKind = result.messages.last {
                let lastId: String = switch lastMessageKind {
                case let .message(msg): msg.id
                case let .deleted(d): d.id
                case let .system(s): s.id
                }
                try? await chatService.updateRead(convoId: convoId, messageId: lastId, account: account, appPassword: activeAppPassword)
            }
            clearLocalUnread(convoId: convoId)
        } catch {
            guard isCurrentContext(context) else { return }
            AppLogger.persistence.error("Failed to load messages for \(convoId, privacy: .public): \(error.localizedDescription, privacy: .public)")
            messageError = error
            isLoadingMessages = false
        }
    }

    /// Loads older (paginated) messages for a conversation. Deduplicates against existing messages.
    func loadMoreMessages(convoId: String) async {
        guard let account = activeAccount, let context = activeContext, let cursor = messageCursors[convoId], cursor != "", hasMoreMessages[convoId] != false else { return }
        isLoadingMoreMessages = true
        do {
            let result = try await chatService.getMessages(convoId: convoId, cursor: cursor, limit: 50, account: account, appPassword: activeAppPassword)
            guard isCurrentContext(context) else { return }
            messageCursors[convoId] = result.cursor
            hasMoreMessages[convoId] = result.cursor != nil
            let existing = messages[convoId] ?? []
            let existingSet = Set(existing.map { idForMessage($0) })
            let newMessages = result.messages.reversed().filter { !existingSet.contains(idForMessage($0)) }
            messages[convoId] = newMessages + existing
            isLoadingMoreMessages = false
        } catch {
            guard isCurrentContext(context) else { return }
            messageError = error
            isLoadingMoreMessages = false
        }
    }

    // MARK: - Send

    /// Sends a text message to a conversation with optimistic local insertion.
    /// The message appears immediately as pending; it's replaced with the server response on success.
    func sendMessage(convoId: String, text: String) async {
        guard let account = activeAccount, let context = activeContext, let senderDID = currentAccountDID else { return }
        let pendingId = "pending-\(UUID().uuidString)"
        let pendingMsg = ChatMessageKind.message(ChatMessage(
            id: pendingId,
            rev: "",
            text: text,
            senderDID: senderDID,
            sentAt: .now,
            reactions: []
        ))

        var current = messages[convoId] ?? []
        current.append(pendingMsg)
        messages[convoId] = current

        // Optimistically update the conversation's lastMessage so the list
        // preview shows the outgoing text immediately.
        if let idx = conversations.firstIndex(where: { $0.id == convoId }) {
            let existing = conversations[idx]
            conversations[idx] = ChatConversation(
                id: existing.id,
                rev: existing.rev,
                members: existing.members,
                lastMessage: pendingMsg,
                muted: existing.muted,
                status: existing.status,
                unreadCount: existing.unreadCount,
                kind: existing.kind,
                groupInfo: existing.groupInfo
            )
            conversations.sort { $0.lastMessageAt > $1.lastMessageAt }
        }

        isSendingMessage = true
        do {
            let result = try await chatService.sendMessage(convoId: convoId, text: text, account: account, appPassword: activeAppPassword)
            guard isCurrentContext(context) else { return }
            let confirmedMsg = ChatMessageKind.message(ChatMessage(
                id: result.id,
                rev: result.rev,
                text: result.text,
                senderDID: result.senderDID,
                sentAt: result.sentAt,
                reactions: []
            ))

            var updated = messages[convoId] ?? []
            if let pendingIndex = updated.firstIndex(where: { idForMessage($0) == pendingId }) {
                updated[pendingIndex] = confirmedMsg
            } else if !updated.contains(where: { idForMessage($0) == result.id }) {
                updated.append(confirmedMsg)
            }
            messages[convoId] = updated

            // Update the conversation's lastMessage and bump it to the top.
            if let idx = conversations.firstIndex(where: { $0.id == convoId }) {
                let existing = conversations[idx]
                conversations[idx] = ChatConversation(
                    id: existing.id,
                    rev: result.rev,
                    members: existing.members,
                    lastMessage: confirmedMsg,
                    muted: existing.muted,
                    status: existing.status,
                    unreadCount: existing.unreadCount,
                    kind: existing.kind,
                    groupInfo: existing.groupInfo
                )
                conversations.sort { $0.lastMessageAt > $1.lastMessageAt }
            }

            isSendingMessage = false
        } catch {
            guard isCurrentContext(context) else { return }
            var updated = messages[convoId] ?? []
            if let pendingIndex = updated.firstIndex(where: { idForMessage($0) == pendingId }), case var .message(m) = updated[pendingIndex] {
                m = ChatMessage(id: pendingId, rev: "failed", text: m.text, senderDID: m.senderDID, sentAt: m.sentAt, reactions: m.reactions)
                updated[pendingIndex] = .message(m)
            }
            messages[convoId] = updated
            self.error = error
            isSendingMessage = false
        }
    }

    // MARK: - Actions

    /// Marks a conversation as read. Updates the unread count to 0 locally.
    func markRead(convoId: String, messageId: String?) async {
        guard let account = activeAccount, let context = activeContext else { return }
        try? await chatService.updateRead(convoId: convoId, messageId: messageId, account: account, appPassword: activeAppPassword)
        guard isCurrentContext(context) else { return }
        clearLocalUnread(convoId: convoId)
        if let idx = conversations.firstIndex(where: { $0.id == convoId }) {
            var updated = conversations[idx]
            updated = ChatConversation(
                id: updated.id,
                rev: updated.rev,
                members: updated.members,
                lastMessage: updated.lastMessage,
                muted: updated.muted,
                status: updated.status,
                unreadCount: 0,
                kind: updated.kind,
                groupInfo: updated.groupInfo
            )
            conversations[idx] = updated
        }
    }

    /// Mutes a conversation locally and on the server.
    func mute(convoId: String) async {
        guard let account = activeAccount, let context = activeContext else { return }
        try? await chatService.muteConvo(convoId: convoId, account: account, appPassword: activeAppPassword)
        guard isCurrentContext(context) else { return }
        if let idx = conversations.firstIndex(where: { $0.id == convoId }) {
            var updated = conversations[idx]
            updated = ChatConversation(
                id: updated.id,
                rev: updated.rev,
                members: updated.members,
                lastMessage: updated.lastMessage,
                muted: true,
                status: updated.status,
                unreadCount: updated.unreadCount,
                kind: updated.kind,
                groupInfo: updated.groupInfo
            )
            conversations[idx] = updated
        }
    }

    /// Unmutes a conversation locally and on the server, clearing any timed mute.
    func unmute(convoId: String) async {
        guard let account = activeAccount, let context = activeContext else { return }
        if muteUntilByConvoID.removeValue(forKey: convoId) != nil {
            persistLocalPreferences()
        }
        try? await chatService.unmuteConvo(convoId: convoId, account: account, appPassword: activeAppPassword)
        guard isCurrentContext(context) else { return }
        if let idx = conversations.firstIndex(where: { $0.id == convoId }) {
            var updated = conversations[idx]
            updated = ChatConversation(
                id: updated.id,
                rev: updated.rev,
                members: updated.members,
                lastMessage: updated.lastMessage,
                muted: false,
                status: updated.status,
                unreadCount: updated.unreadCount,
                kind: updated.kind,
                groupInfo: updated.groupInfo
            )
            conversations[idx] = updated
        }
    }

    /// Leaves a conversation. Removes it from the local cache.
    func leave(convoId: String) async {
        guard let account = activeAccount, let context = activeContext else { return }
        try? await chatService.leaveConvo(convoId: convoId, account: account, appPassword: activeAppPassword)
        guard isCurrentContext(context) else { return }
        conversations.removeAll { $0.id == convoId }
        messages.removeValue(forKey: convoId)
        clearLocalFlags(convoId: convoId)
    }

    // MARK: - Local Conversation Flags

    /// Whether the conversation is pinned locally.
    func isPinned(_ convoId: String) -> Bool {
        pinnedConvoIDs.contains(convoId)
    }

    /// Whether the conversation is archived locally.
    func isArchived(_ convoId: String) -> Bool {
        archivedConvoIDs.contains(convoId)
    }

    /// Whether the conversation was marked unread locally.
    func isLocallyUnread(_ convoId: String) -> Bool {
        locallyUnreadConvoIDs.contains(convoId)
    }

    /// Whether the conversation is locally muted for a finite duration that has not lapsed yet.
    func isTimedMuted(_ convoId: String) -> Bool {
        guard let until = muteUntilByConvoID[convoId] else { return false }
        return until > Date()
    }

    /// The expiry of an active local timed mute, if any.
    func muteExpiry(convoId: String) -> Date? {
        guard let until = muteUntilByConvoID[convoId], until > Date() else { return nil }
        return until
    }

    /// Whether the conversation should be treated as muted: either muted on the server or
    /// muted locally for a finite duration.
    func isEffectivelyMuted(_ convoId: String) -> Bool {
        let serverMuted = conversations.first(where: { $0.id == convoId })?.muted ?? false
        return serverMuted || isTimedMuted(convoId)
    }

    /// Pins or unpins a conversation locally.
    func setPinned(convoId: String, pinned: Bool) {
        if pinned {
            pinnedConvoIDs.insert(convoId)
        } else {
            pinnedConvoIDs.remove(convoId)
        }
        persistLocalPreferences()
    }

    /// Archives or unarchives a conversation locally. Archiving drops a pending pin.
    func setArchived(convoId: String, archived: Bool) {
        if archived {
            archivedConvoIDs.insert(convoId)
            pinnedConvoIDs.remove(convoId)
        } else {
            archivedConvoIDs.remove(convoId)
        }
        persistLocalPreferences()
    }

    /// Marks a conversation unread locally. The server unread count is untouched.
    func markUnread(convoId: String) {
        locallyUnreadConvoIDs.insert(convoId)
        persistLocalPreferences()
    }

    /// Clears the local "mark as unread" flag.
    func clearLocalUnread(convoId: String) {
        guard locallyUnreadConvoIDs.remove(convoId) != nil else { return }
        persistLocalPreferences()
    }

    /// Locally mutes a conversation until `date`. The chat API only supports an indefinite
    /// mute, so finite durations are stored on-device and expire on their own.
    func mute(convoId: String, until date: Date) {
        muteUntilByConvoID[convoId] = date
        persistLocalPreferences()
    }

    /// Removes timed mutes whose expiry has passed. Returns `true` when state changed.
    @discardableResult
    func expireTimedMutes(now: Date = .now) -> Bool {
        let expired = muteUntilByConvoID.filter { $0.value <= now }.map(\.key)
        guard !expired.isEmpty else { return false }
        for convoId in expired {
            muteUntilByConvoID.removeValue(forKey: convoId)
        }
        persistLocalPreferences()
        return true
    }

    /// Removes a single message from the local cache by its ID. Used for retry of failed messages.
    func removeMessage(_ messageId: String, from convoId: String) {
        var current = messages[convoId] ?? []
        current.removeAll { idForMessage($0) == messageId }
        messages[convoId] = current
    }

    /// Retries sending a previously failed message.
    func resendFailedMessage(convoId: String, messageId: String, text: String) async {
        removeMessage(messageId, from: convoId)
        await sendMessage(convoId: convoId, text: text)
    }

    /// Toggles an emoji reaction on a message: adds it when the current account has
    /// not reacted with this emoji yet, otherwise removes the existing reaction.
    /// Applies the change optimistically and reverts it on server failure.
    func toggleReaction(convoId: String, messageId: String, value: String) async {
        guard let account = activeAccount, let context = activeContext, let senderDID = currentAccountDID else { return }

        let message = (messages[convoId] ?? []).first { kind in
            if case let .message(m) = kind {
                return m.id == messageId
            }
            return false
        }
        var alreadyReacted = false
        if case let .message(m) = message {
            alreadyReacted = m.reactions.contains { $0.senderDID == senderDID && $0.value == value }
        }

        let optimistic = ChatReaction(value: value, senderDID: senderDID, createdAt: .now)
        if alreadyReacted {
            applyRemoveReaction(convoId: convoId, messageId: messageId, reaction: optimistic)
        } else {
            applyReaction(convoId: convoId, messageId: messageId, reaction: optimistic)
        }

        do {
            if alreadyReacted {
                try await chatService.removeReaction(convoId: convoId, messageId: messageId, value: value, account: account, appPassword: activeAppPassword)
            } else {
                try await chatService.addReaction(convoId: convoId, messageId: messageId, value: value, account: account, appPassword: activeAppPassword)
            }
        } catch {
            guard isCurrentContext(context) else { return }
            // Revert the optimistic change.
            if alreadyReacted {
                applyReaction(convoId: convoId, messageId: messageId, reaction: optimistic)
            } else {
                applyRemoveReaction(convoId: convoId, messageId: messageId, reaction: optimistic)
            }
            messageError = error
        }
    }

    /// Gets or creates a 1:1 conversation with a member by their DID.
    func getOrCreateConvo(memberDID: String) async -> ChatConversation? {
        guard let account = activeAccount, let context = activeContext else { return nil }
        do {
            let conversation = try await chatService.getConvoForMembers(members: [memberDID], account: account, appPassword: activeAppPassword)
            guard isCurrentContext(context) else { return nil }
            upsertConversation(conversation)
            return conversation
        } catch {
            guard isCurrentContext(context) else { return nil }
            self.error = error
            return nil
        }
    }

    /// Refreshes messages for a conversation (replaces the full message list).
    private func refreshMessages(convoId: String) async {
        guard let account = activeAccount, let context = activeContext else { return }
        do {
            let result = try await chatService.getMessages(convoId: convoId, cursor: nil, limit: 50, account: account, appPassword: activeAppPassword)
            guard isCurrentContext(context) else { return }
            messages[convoId] = result.messages.reversed()
        } catch {
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return
            }
        }
    }

    /// Sets the currently visible conversation ID (used for incremental unread tracking).
    func setVisibleConversation(_ convoId: String?) {
        visibleConversationID = convoId
    }

    /// Triggers an immediate log sync. Called by `PushNotificationCoordinator`
    /// when a push notification arrives, or by lifecycle handlers when the app
    /// becomes active.
    ///
    /// Rapid calls are debounced: if less than one second has elapsed since the
    /// last completed sync, the call is skipped.
    func signalSync() {
        let now = Date()
        guard now.timeIntervalSince(lastSyncDate) >= 1.0 else { return }
        lastSyncDate = now
        Task { await processLog() }
    }

    // MARK: - Event-Driven Log Processing

    /// Fetches the latest event-log entries from the server and applies them
    /// as fine-grained local mutations. Falls back to a full conversation-list
    /// reload only when structural changes (convo added/removed) are detected.
    private func processLog() async {
        guard let account = activeAccount, let context = activeContext else { return }
        expireTimedMutes()
        do {
            let (events, newCursor) = try await chatService.getLog(cursor: logCursor, account: account, appPassword: activeAppPassword)
            guard isCurrentContext(context) else { return }
            logCursor = newCursor

            let actions = parseEvents(events)
            try await applyActions(actions, context: context)

            updateAppBadge()
        } catch {
            guard isCurrentContext(context) else { return }
            if let urlError = error as? URLError, urlError.code == .cancelled {
                return
            }
            AppLogger.persistence.error("Chat processLog failed: \(error.localizedDescription, privacy: .public)")
            self.error = error
        }
    }

    /// Translates raw `ChatLogEvent` values into a list of `ChatLocalAction`
    /// mutations. Reactions, deletes, reads, and mutes are mapped to targeted
    /// actions; structural changes trigger a full conversation-list reload.
    private func parseEvents(_ events: [ChatLogEvent]) -> [ChatLocalAction] {
        var actions: [ChatLocalAction] = []
        for event in events {
            switch event.kind {
            case let .createMessage(convoId, message):
                actions.append(.appendMessage(convoId: convoId, message: message))
                if !conversations.contains(where: { $0.id == convoId }) {
                    actions.append(.reloadConvos)
                }
            case let .deleteMessage(convoId, deletedMessage):
                if messages[convoId] != nil {
                    actions.append(.deleteMessage(convoId: convoId, messageId: deletedMessage.id))
                }
            case let .addReaction(convoId, messageId, reaction):
                if messages[convoId] != nil {
                    actions.append(.addReaction(convoId: convoId, messageId: messageId, reaction: reaction))
                }
            case let .removeReaction(convoId, messageId, reaction):
                if messages[convoId] != nil {
                    actions.append(.removeReaction(convoId: convoId, messageId: messageId, reaction: reaction))
                }
            case .beginConvo, .acceptConvo, .leaveConvo, .addMember, .removeMember:
                actions.append(.reloadConvos)
            case let .muteConvo(convoId):
                actions.append(.updateMuted(convoId: convoId, muted: true))
            case let .unmuteConvo(convoId):
                actions.append(.updateMuted(convoId: convoId, muted: false))
            case let .readConvo(convoId, _):
                actions.append(.markRead(convoId: convoId))
            }
        }
        return actions
    }

    /// Applies a list of `ChatLocalAction` values, performing a full conversation
    /// list reload if any action requires it. Refreshes messages for the visible
    /// conversation after all actions are applied.
    private func applyActions(_ actions: [ChatLocalAction], context: ChatAccountContext) async throws {
        var needsReload = false

        for action in actions {
            switch action {
            case let .appendMessage(convoId, message):
                applyIncomingMessage(message, to: convoId)
                if !conversations.contains(where: { $0.id == convoId }) {
                    needsReload = true
                }

            case let .deleteMessage(convoId, messageId):
                if messages[convoId] != nil {
                    applyDeleteMessage(messageId, in: convoId)
                }

            case let .addReaction(convoId, messageId, reaction):
                applyReaction(convoId: convoId, messageId: messageId, reaction: reaction)

            case let .removeReaction(convoId, messageId, reaction):
                applyRemoveReaction(convoId: convoId, messageId: messageId, reaction: reaction)

            case let .markRead(convoId):
                if let idx = conversations.firstIndex(where: { $0.id == convoId }) {
                    let existing = conversations[idx]
                    conversations[idx] = ChatConversation(
                        id: existing.id,
                        rev: existing.rev,
                        members: existing.members,
                        lastMessage: existing.lastMessage,
                        muted: existing.muted,
                        status: existing.status,
                        unreadCount: 0,
                        kind: existing.kind,
                        groupInfo: existing.groupInfo
                    )
                }

            case let .updateMuted(convoId, muted):
                if muteUntilByConvoID.removeValue(forKey: convoId) != nil {
                    persistLocalPreferences()
                }
                if let idx = conversations.firstIndex(where: { $0.id == convoId }) {
                    let existing = conversations[idx]
                    conversations[idx] = ChatConversation(
                        id: existing.id,
                        rev: existing.rev,
                        members: existing.members,
                        lastMessage: existing.lastMessage,
                        muted: muted,
                        status: existing.status,
                        unreadCount: existing.unreadCount,
                        kind: existing.kind,
                        groupInfo: existing.groupInfo
                    )
                }

            case .reloadConvos:
                needsReload = true
            }
        }

        // Always reload the conversation list from the server when events were
        // processed. This ensures the list view is always in sync with the server,
        // even though targeted mutations give immediate responsiveness for the
        // message detail view.
        if needsReload || !actions.isEmpty {
            try await Task.sleep(nanoseconds: 500_000_000)
            guard isCurrentContext(context), let account = activeAccount else { return }
            let result = try await chatService.listConvos(account: account, appPassword: activeAppPassword, status: nil, cursor: nil)
            guard isCurrentContext(context) else { return }
            conversations = result.conversations.sorted { $0.lastMessageAt > $1.lastMessageAt }
            convosCursor = result.cursor
            patchStaleLastMessages()
        }

        // Refresh the visible conversation's messages if we're viewing one.
        if let visibleID = visibleConversationID {
            try? await Task.sleep(nanoseconds: 100_000_000)
            await refreshMessages(convoId: visibleID)
        }
    }

    /// Updates the app icon badge to the total unread count across all conversations.
    private func updateAppBadge() {
        let totalUnread = conversations.reduce(0) { $0 + $1.unreadCount }
        Task { try? await UNUserNotificationCenter.current().setBadgeCount(totalUnread) }
    }

    // MARK: - Private Helpers

    /// Extracts the stable message ID from a `ChatMessageKind`.
    private func idForMessage(_ kind: ChatMessageKind) -> String {
        switch kind {
        case let .message(m): m.id
        case let .deleted(d): d.id
        case let .system(s): s.id
        }
    }

    // MARK: - Local Preference Persistence

    /// UserDefaults key for the active account's local conversation flags.
    private var localPreferencesKey: String? {
        currentAccountDID.map { "chat.localPreferences.\($0)" }
    }

    /// Loads local conversation flags for the active account and prunes expired timed mutes.
    private func loadLocalPreferences() {
        guard let key = localPreferencesKey,
              let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode(LocalConversationPreferences.self, from: data)
        else {
            pinnedConvoIDs = []
            archivedConvoIDs = []
            locallyUnreadConvoIDs = []
            muteUntilByConvoID = [:]
            return
        }
        pinnedConvoIDs = decoded.pinnedConvoIDs
        archivedConvoIDs = decoded.archivedConvoIDs
        locallyUnreadConvoIDs = decoded.locallyUnreadConvoIDs
        muteUntilByConvoID = decoded.muteUntilByConvoID
        expireTimedMutes()
    }

    /// Persists local conversation flags for the active account.
    private func persistLocalPreferences() {
        guard let key = localPreferencesKey else { return }
        let preferences = LocalConversationPreferences(
            pinnedConvoIDs: pinnedConvoIDs,
            archivedConvoIDs: archivedConvoIDs,
            locallyUnreadConvoIDs: locallyUnreadConvoIDs,
            muteUntilByConvoID: muteUntilByConvoID
        )
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        defaults.set(data, forKey: key)
    }

    /// Drops every local flag for a conversation that left the account.
    private func clearLocalFlags(convoId: String) {
        var changed = pinnedConvoIDs.remove(convoId) != nil
        changed = archivedConvoIDs.remove(convoId) != nil || changed
        changed = locallyUnreadConvoIDs.remove(convoId) != nil || changed
        changed = muteUntilByConvoID.removeValue(forKey: convoId) != nil || changed
        if changed {
            persistLocalPreferences()
        }
    }

    /// Clears all per-account chat data.
    private func resetConversationState(isLoading: Bool) {
        statusDismissTask?.cancel()
        statusDismissTask = nil
        statusMessage = nil
        conversations = []
        messages = [:]
        convosCursor = nil
        logCursor = nil
        messageCursors = [:]
        hasMoreMessages = [:]
        visibleConversationID = nil
        error = nil
        messageError = nil
        isLoadingConvos = isLoading
        isLoadingMessages = false
        isLoadingMoreMessages = false
        isSendingMessage = false
    }

    /// Returns whether an async response still belongs to the current chat context.
    private func isCurrentContext(_ context: ChatAccountContext) -> Bool {
        activeContext == context
    }

    /// Patches any conversations where the local message cache has a newer
    /// message than what the server returned as `lastMessage`.
    ///
    /// This handles cases where a message has been sent or received and stored
    /// in `messages[convoId]` but the `listConvos` endpoint hasn't propagated
    /// the update yet.
    private func patchStaleLastMessages() {
        for (index, convo) in conversations.enumerated() {
            guard let msgs = messages[convo.id], let newest = msgs.last else { continue }
            let newestDate: Date = switch newest {
            case let .message(m): m.sentAt
            case let .deleted(d): d.sentAt
            case let .system(s): s.sentAt
            }
            guard newestDate > convo.lastMessageAt else { continue }
            conversations[index] = ChatConversation(
                id: convo.id,
                rev: convo.rev,
                members: convo.members,
                lastMessage: newest,
                muted: convo.muted,
                status: convo.status,
                unreadCount: convo.unreadCount,
                kind: convo.kind,
                groupInfo: convo.groupInfo
            )
        }
    }

    @discardableResult
    private func setStatusMessage(_ message: String, autoDismiss: Bool) -> UUID {
        statusDismissTask?.cancel()
        statusDismissTask = nil
        let token = UUID()
        statusToken = token
        statusMessage = message
        AppLogger.persistence.info("Chat status prompt: \(message, privacy: .public)")

        guard autoDismiss else { return token }
        scheduleStatusDismissal(for: token)
        return token
    }

    /// Ends the prompt identified by `token` after the usual 2 s. A token that no longer matches
    /// the on-screen prompt is ignored, so a newer rebuild keeps its own message.
    private func dismissStatus(_ token: UUID) {
        guard statusToken == token, statusMessage != nil else { return }
        scheduleStatusDismissal(for: token)
    }

    private func scheduleStatusDismissal(for token: UUID) {
        statusDismissTask?.cancel()
        statusDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            guard !Task.isCancelled, self?.statusToken == token else { return }
            self?.statusMessage = nil
            self?.statusDismissTask = nil
        }
    }

    /// Guarantees a sticky prompt cannot outlive a stalled network call: after
    /// `statusPromptTimeout` the banner steps aside even though the request is still in flight.
    private func scheduleStatusTimeout(for token: UUID) {
        AppLogger.persistence.info("Chat prompt watchdog armed for \(Self.statusPromptTimeout, privacy: .public)")
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: Self.statusPromptTimeout)
            guard !Task.isCancelled else { return }
            self?.dismissStatus(token)
        }
    }

    /// Polls the chat event log and applies incremental updates.
    /// Rebuilds the conversation list if structural changes are detected.
    /// Applies a message deletion to the local cache.
    private func applyDeleteMessage(_ messageId: String, in convoId: String) {
        guard var current = messages[convoId] else { return }
        current.removeAll { idForMessage($0) == messageId }
        messages[convoId] = current
    }

    /// Applies a reaction addition to a message in the local cache.
    private func applyReaction(convoId: String, messageId: String, reaction: ChatReaction) {
        guard var current = messages[convoId] else { return }
        for (index, kind) in current.enumerated() {
            guard case var .message(msg) = kind, msg.id == messageId else { continue }
            var updatedReactions = msg.reactions
            if !updatedReactions.contains(where: { $0.senderDID == reaction.senderDID && $0.value == reaction.value }) {
                updatedReactions.append(reaction)
            }
            msg = ChatMessage(id: msg.id, rev: msg.rev, text: msg.text, senderDID: msg.senderDID, sentAt: msg.sentAt, reactions: updatedReactions)
            current[index] = .message(msg)
            messages[convoId] = current
            return
        }
    }

    /// Applies a reaction removal from a message in the local cache.
    private func applyRemoveReaction(convoId: String, messageId: String, reaction: ChatReaction) {
        guard var current = messages[convoId] else { return }
        for (index, kind) in current.enumerated() {
            guard case var .message(msg) = kind, msg.id == messageId else { continue }
            msg = ChatMessage(
                id: msg.id, rev: msg.rev, text: msg.text, senderDID: msg.senderDID,
                sentAt: msg.sentAt,
                reactions: msg.reactions.filter { $0.senderDID != reaction.senderDID || $0.value != reaction.value }
            )
            current[index] = .message(msg)
            messages[convoId] = current
            return
        }
    }

    /// Applies an incoming message to the local cache and updates the conversation's last message.
    /// Increments the unread count if the message is from someone else and the conversation is not visible.
    /// Posts a local notification when a new message arrives from another user.
    private func applyIncomingMessage(_ message: ChatMessage, to convoId: String) {
        let incomingKind = ChatMessageKind.message(message)

        // Append to message list if not a duplicate.
        var currentMessages = messages[convoId] ?? []
        if !currentMessages.contains(where: { idForMessage($0) == message.id }) {
            currentMessages.append(incomingKind)
            messages[convoId] = currentMessages
        }

        // Update the conversation's last message and unread count.
        guard let index = conversations.firstIndex(where: { $0.id == convoId }) else { return }

        let existing = conversations[index]
        let shouldIncrementUnread = visibleConversationID != convoId && message.senderDID != currentAccountDID
        let updated = ChatConversation(
            id: existing.id,
            rev: message.rev,
            members: existing.members,
            lastMessage: incomingKind,
            muted: existing.muted,
            status: existing.status,
            unreadCount: shouldIncrementUnread ? existing.unreadCount + 1 : 0,
            kind: existing.kind,
            groupInfo: existing.groupInfo
        )
        var updatedConversations = conversations
        updatedConversations[index] = updated
        updatedConversations.sort { $0.lastMessageAt > $1.lastMessageAt }
        conversations = updatedConversations

        if shouldIncrementUnread, !existing.muted, !isTimedMuted(convoId) {
            postLocalNotification(for: message, in: existing)
        }
    }

    /// Posts a local notification for an incoming chat message from another user.
    private func postLocalNotification(for message: ChatMessage, in conversation: ChatConversation) {
        let senderName = conversation.members
            .first { $0.did == message.senderDID }
            .flatMap { $0.displayName ?? $0.handle } ?? message.senderDID

        let content = UNMutableNotificationContent()
        content.title = senderName
        content.body = message.text
        content.sound = .default
        content.threadIdentifier = conversation.id

        let request = UNNotificationRequest(
            identifier: "chat_\(message.id)",
            content: content,
            trigger: nil
        )

        Task {
            try? await UNUserNotificationCenter.current().add(request)
        }
    }

    /// Inserts or replaces a conversation in the local list, then re-sorts by `lastMessageAt`.
    private func upsertConversation(_ conversation: ChatConversation) {
        if let index = conversations.firstIndex(where: { $0.id == conversation.id }) {
            conversations[index] = conversation
        } else {
            conversations.append(conversation)
        }
        conversations.sort { $0.lastMessageAt > $1.lastMessageAt }
    }
}

// MARK: - Polling

extension ChatStore {
    /// Starts a polling loop that checks the chat event log. Polling is adaptive:
    /// 5 seconds while a chat view (list or detail) is visible, 30 seconds otherwise.
    /// Push-driven `signalSync()` still triggers immediate processing.
    func startPolling() {
        stopPolling()
        pollingTask = Task { [weak self] in
            while !Task.isCancelled {
                await self?.processLog()
                guard let self else { return }
                try? await Task.sleep(nanoseconds: currentPollingInterval)
            }
        }
    }

    /// Registers or unregisters a visible chat UI view (e.g., list or detail).
    /// When any chat view is visible, polling speeds up to 5 seconds.
    func setChatViewVisible(_ visible: Bool, token: String) {
        if visible {
            chatVisibleTokens.insert(token)
        } else {
            chatVisibleTokens.remove(token)
        }
        updatePollingInterval()
    }

    private func updatePollingInterval() {
        let newInterval: UInt64 = chatVisibleTokens.isEmpty ? 30_000_000_000 : 5_000_000_000
        guard newInterval != currentPollingInterval else { return }
        currentPollingInterval = newInterval
        // Restart the loop so the new interval takes effect immediately.
        if pollingTask != nil {
            startPolling()
        }
    }

    /// Stops the polling loop.
    func stopPolling() {
        pollingTask?.cancel()
        pollingTask = nil
    }
}
