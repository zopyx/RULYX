import SwiftUI

// MARK: - ConversationDetailView

/// Full conversation view with scrollable message list, send bar,
/// profile navigation, mute/leave actions, and scroll-to-bottom button.
struct ConversationDetailView: View {
    @EnvironmentObject var chatStore: ChatStore
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var messageText = ""
    @State private var showProfile = false
    @State private var mentionProfileActor: BlueskyActor?
    @State private var showScrollToBottom = false
    @State private var reactionPickerMessageID: String?
    @FocusState private var isFocused: Bool

    let conversation: ChatConversation

    /// Messages for the current conversation.
    private var convoMessages: [ChatMessageKind] {
        chatStore.messages[conversation.id] ?? []
    }

    /// The other participant in a 1:1 conversation.
    private var otherMember: ChatMemberProfile? {
        conversation.members.first { $0.did != chatStore.currentAccountDID }
    }

    /// User-facing name: group name, other member's name, or fallback.
    private var displayName: String {
        if let groupInfo = conversation.groupInfo, !groupInfo.name.isEmpty {
            return groupInfo.name
        }
        if let member = otherMember {
            return member.displayName ?? member.handle
        }
        return conversation.members.first?.handle ?? loc("chat.unknown")
    }

    // MARK: - Body

    var body: some View {
        ZStack(alignment: .bottom) {
            if let error = chatStore.messageError, convoMessages.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.title2)
                        .foregroundStyle(Color.warningOrange)
                    Text(error.localizedDescription)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button(loc("state.error.retry")) {
                        Task { await chatStore.loadMessages(convoId: conversation.id) }
                    }
                    .buttonStyle(.bordered)
                    if AppError.isAuthenticationFailure(error) {
                        Button {
                            ReauthenticationPromptState.shared.presentReauthentication()
                        } label: {
                            Label(loc("account.reauth.relogin"), systemImage: "person.crop.circle.badge.exclamationmark")
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            } else {
                scrollView
                    .padding(.bottom, 52)
            }

            sendBar
        }
        .pageTitle(displayName)
        .task {
            chatStore.error = nil
            chatStore.setVisibleConversation(conversation.id)
            await chatStore.loadMessages(convoId: conversation.id)
            await chatStore.markRead(convoId: conversation.id, messageId: lastMessageId)
        }
        .onAppear {
            chatStore.setChatViewVisible(true, token: "conversationDetail")
        }
        .onDisappear {
            if chatStore.currentAccountDID != nil {
                chatStore.setVisibleConversation(nil)
            }
            chatStore.setChatViewVisible(false, token: "conversationDetail")
        }
        .toolbar {
            ToolbarItem(placement: .principal) {
                if let member = otherMember {
                    Button {
                        showProfile = true
                    } label: {
                        HStack(spacing: 6) {
                            avatarView(url: member.avatarURL, size: 32)
                            Text(displayName)
                                .font(.headline)
                                .lineLimit(1)
                        }
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(displayName)
                        .font(.headline)
                }
            }

            ToolbarItem(placement: .primaryAction) {
                Menu {
                    if conversation.muted {
                        Button {
                            Task { await chatStore.unmute(convoId: conversation.id) }
                        } label: {
                            Label(loc("chat.unmute"), systemImage: "bell")
                        }
                    } else {
                        Button {
                            Task { await chatStore.mute(convoId: conversation.id) }
                        } label: {
                            Label(loc("chat.mute"), systemImage: "bell.slash")
                        }
                    }
                    Button {
                        Haptics.impact(.light)
                        Task { await chatStore.loadMessages(convoId: conversation.id) }
                    } label: {
                        Label(loc("chat.reload"), systemImage: "arrow.clockwise")
                    }
                    Button(role: .destructive) {
                        Task { await chatStore.leave(convoId: conversation.id) }
                    } label: {
                        Label(loc("chat.delete"), systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                }
            }
        }
        .sheet(isPresented: $showProfile) {
            if let member = otherMember {
                NavigationStack {
                    BlueskyProfileView(
                        member: BlueskyListMember(
                            recordURI: "chat:\(member.did)",
                            actor: BlueskyActor(
                                did: member.did,
                                handle: member.handle,
                                displayName: member.displayName,
                                avatarURL: member.avatarURL
                            )
                        ),
                        list: nil
                    )
                    .environmentObject(accountStore)
                    .environmentObject(workspaceStore)
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                showProfile = false
                            } label: {
                                Image(systemName: "chevron.down.circle.fill")
                            }
                            .accessibilityLabel(loc("actions.done"))
                        }
                    }
                }
                .interactiveDismissDisabled(false)
            }
        }
        .sheet(item: $mentionProfileActor) { actor in
            NavigationStack {
                BlueskyProfileView(
                    member: BlueskyListMember(
                        recordURI: "profile:\(actor.did)",
                        actor: actor
                    ),
                    list: nil
                )
                .environmentObject(accountStore)
                .environmentObject(workspaceStore)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            mentionProfileActor = nil
                        } label: {
                            Image(systemName: "chevron.down.circle.fill")
                        }
                        .accessibilityLabel(loc("actions.done"))
                    }
                }
            }
            .interactiveDismissDisabled(false)
        }
    }

    // MARK: - Subviews

    /// Scrollable message list with auto-scroll and load-more trigger.
    private var scrollView: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    if chatStore.isLoadingMessages, convoMessages.isEmpty {
                        VStack {
                            Spacer()
                            ProgressView()
                            Spacer()
                        }
                        .frame(maxHeight: .infinity)
                    }

                    if chatStore.hasMoreMessages[conversation.id] == true {
                        HStack {
                            Spacer()
                            if chatStore.isLoadingMoreMessages {
                                ProgressView()
                            } else {
                                Button(loc("chat.load_older")) {
                                    Task { await chatStore.loadMoreMessages(convoId: conversation.id) }
                                }
                                .font(.subheadline)
                                .buttonStyle(.bordered)
                            }
                            Spacer()
                        }
                        .padding(.vertical, 8)
                        .task {
                            guard chatStore.hasMoreMessages[conversation.id] == true else { return }
                            await chatStore.loadMoreMessages(convoId: conversation.id)
                        }
                    }

                    ForEach(renderItems) { item in
                        VStack(spacing: 0) {
                            if let dayLabel = item.dayLabel {
                                daySeparatorView(dayLabel)
                            }
                            if item.isBeforeUnreadDivider {
                                unreadDividerView
                            }
                            messageView(for: item.kind, showsTimestamp: item.showsTimestamp)
                                .padding(.top, item.isFirstInGroup ? 6 : 2)
                        }
                        .id(item.id)
                    }

                    Color.clear
                        .frame(height: 1)
                        .id("bottom")
                        .onAppear { showScrollToBottom = false }
                        .onDisappear { showScrollToBottom = true }
                }
            }
            .task(id: convoMessages.count) {
                guard convoMessages.count > 0, convoMessages.count <= 50 else { return }
                withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
            }
            .simultaneousGesture(
                TapGesture().onEnded {
                    guard reactionPickerMessageID != nil else { return }
                    withAnimation { reactionPickerMessageID = nil }
                }
            )
            .overlay(alignment: .bottomTrailing) {
                if showScrollToBottom {
                    Button {
                        withAnimation { proxy.scrollTo("bottom", anchor: .bottom) }
                        showScrollToBottom = false
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color.skyPrimary)
                            .frame(width: 40, height: 40)
                            .background(Circle().fill(.bar))
                            .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                    }
                    .padding(.trailing, 16)
                    .padding(.bottom, 8)
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
    }

    /// Bottom input bar: growing multi-line field in a rounded surface plus a circular send
    /// button that turns brand-blue only when there is something to send.
    private var sendBar: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField(loc("chat.message.placeholder"), text: $messageText, axis: .vertical)
                .lineLimit(1 ... 5)
                .focused($isFocused)
                .disabled(chatStore.isSendingMessage)
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(Color(.secondarySystemBackground))
                )

            Button {
                let text = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { return }
                messageText = ""
                Task { await chatStore.sendMessage(convoId: conversation.id, text: text) }
            } label: {
                if chatStore.isSendingMessage {
                    ProgressView()
                        .frame(width: 34, height: 34)
                } else {
                    let isEmpty = messageText.trimmingCharacters(in: .whitespaces).isEmpty
                    Image(systemName: "arrow.up")
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 34, height: 34)
                        .background(
                            Circle().fill(isEmpty ? Color(.systemGray3) : Color.skyPrimary)
                        )
                }
            }
            .disabled(messageText.trimmingCharacters(in: .whitespaces).isEmpty || chatStore.isSendingMessage)
            .accessibilityLabel(loc("chat.send"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    /// Async avatar image with person.circle.fill fallback.
    @ViewBuilder
    private func avatarView(url: URL?, size: CGFloat) -> some View {
        if let url {
            AsyncImage(url: url) { phase in
                switch phase {
                case let .success(image):
                    image.resizable().scaledToFill()
                default:
                    Image(systemName: "person.circle.fill")
                        .resizable()
                }
            }
            .frame(width: size, height: size)
            .clipShape(Circle())
        } else {
            Image(systemName: "person.circle.fill")
                .resizable()
                .frame(width: size, height: size)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Timeline Grouping

    /// One rendered row in the message timeline: carries day separator and grouping hints so
    /// consecutive messages from the same sender collapse visually.
    private struct ChatRenderItem: Identifiable {
        let id: String
        let kind: ChatMessageKind
        let dayLabel: String?
        let showsTimestamp: Bool
        let isFirstInGroup: Bool
        let isBeforeUnreadDivider: Bool
    }

    private func itemInfo(_ kind: ChatMessageKind) -> (date: Date, sender: String?) {
        switch kind {
        case let .message(m): (m.sentAt, m.senderDID)
        case let .deleted(d): (d.sentAt, nil)
        case let .system(s): (s.sentAt, nil)
        }
    }

    private var renderItems: [ChatRenderItem] {
        let msgs = convoMessages
        let calendar = Calendar.current
        let unread = conversation.unreadCount
        let unreadStart = unread > 0 && unread < msgs.count ? msgs.count - unread : nil
        return msgs.enumerated().map { index, kind in
            let current = itemInfo(kind)
            let previous = index > 0 ? itemInfo(msgs[index - 1]) : nil
            let next = index + 1 < msgs.count ? itemInfo(msgs[index + 1]) : nil

            func sameSender(_ other: (date: Date, sender: String?)?) -> Bool {
                guard let other, let sender = current.sender, other.sender == sender else { return false }
                return calendar.isDate(other.date, inSameDayAs: current.date)
                    && abs(other.date.timeIntervalSince(current.date)) < 300
            }

            let newDay = previous.map { !calendar.isDate($0.date, inSameDayAs: current.date) } ?? true
            return ChatRenderItem(
                id: "msg-\(idFor(kind))-\(index)",
                kind: kind,
                dayLabel: newDay ? dayLabel(for: current.date) : nil,
                showsTimestamp: !sameSender(next),
                isFirstInGroup: !sameSender(previous),
                isBeforeUnreadDivider: unreadStart == index
            )
        }
    }

    private func dayLabel(for date: Date) -> String {
        let calendar = Calendar.current
        if calendar.isDateInToday(date) {
            return loc("profile.manage_posts.relative.today")
        }
        if calendar.isDateInYesterday(date) {
            return loc("chat.day.yesterday")
        }
        return date.formatted(
            .dateTime.day().month(.abbreviated).year()
                .locale(Locale(identifier: localizationManager.currentLanguage))
        )
    }

    /// Small capsule chip separating messages by calendar day.
    private func daySeparatorView(_ label: String) -> some View {
        HStack {
            Spacer()
            Text(label)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color(.tertiarySystemFill)))
            Spacer()
        }
        .padding(.vertical, 8)
    }

    /// Thin divider marking where the unread messages start.
    private var unreadDividerView: some View {
        HStack(spacing: 8) {
            Rectangle()
                .fill(Color.skyPrimary.opacity(0.35))
                .frame(height: 1)
            Text(loc: "profile.moderation.unread")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(Color.skyPrimary)
            Rectangle()
                .fill(Color.skyPrimary.opacity(0.35))
                .frame(height: 1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// Renders a message bubble, deleted placeholder, or system message.
    @ViewBuilder
    private func messageView(for kind: ChatMessageKind, showsTimestamp: Bool = true) -> some View {
        switch kind {
        case let .message(msg):
            ChatMessageBubble(
                message: msg,
                isOutgoing: msg.senderDID == chatStore.currentAccountDID,
                currentUserDID: chatStore.currentAccountDID,
                onOpenProfile: { handle in openProfile(handle) },
                onRetry: msg.rev == "failed" ? { Task { await retrySend(msg) } } : nil,
                onReact: { emoji in
                    Task { await chatStore.toggleReaction(convoId: conversation.id, messageId: msg.id, value: emoji) }
                },
                isReactionPickerPresented: reactionPickerMessageID == msg.id,
                showsTimestamp: showsTimestamp,
                onToggleReactionPicker: {
                    withAnimation {
                        reactionPickerMessageID = reactionPickerMessageID == msg.id ? nil : msg.id
                    }
                },
                onDismissReactionPicker: {
                    withAnimation { reactionPickerMessageID = nil }
                }
            )
            .zIndex(reactionPickerMessageID == msg.id ? 1 : 0)
        case let .deleted(d):
            deletedMessageView(d)
        case let .system(s):
            systemMessageView(s)
        }
    }

    /// Centered "message deleted" placeholder.
    private func deletedMessageView(_: ChatDeletedMessage) -> some View {
        HStack {
            Spacer()
            Text(loc: "chat.message.deleted")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 8)
            Spacer()
        }
    }

    /// Styled system event notification (join, leave, lock, etc.).
    private func systemMessageView(_ msg: ChatSystemMessage) -> some View {
        HStack {
            Spacer()
            Text(systemText(msg.data))
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 4)
                .padding(.horizontal, 12)
                .background(.ultraThinMaterial, in: Capsule())
            Spacer()
        }
        .padding(.vertical, 4)
    }

    /// Localized text for a system message type.
    private func systemText(_ data: ChatSystemMessageData) -> String {
        switch data {
        case .addMember: loc("chat.system.added")
        case .removeMember: loc("chat.system.removed")
        case .memberJoin: loc("chat.system.joined")
        case .memberLeave: loc("chat.system.left")
        case .lockConvo: loc("chat.system.locked")
        case .unlockConvo: loc("chat.system.unlocked")
        case .lockConvoPermanently: loc("chat.system.locked_permanent")
        case .editGroup: loc("chat.system.group_updated")
        case .unknown: ""
        }
    }

    /// ID of the most recent message for marking as read.
    private var lastMessageId: String? {
        convoMessages.last.map { idFor($0) }
    }

    /// Extracts a stable ID regardless of message variant.
    private func idFor(_ kind: ChatMessageKind) -> String {
        switch kind {
        case let .message(m): m.id
        case let .deleted(d): d.id
        case let .system(s): s.id
        }
    }

    /// Opens the profile for the tapped mention handle after resolving its DID.
    private func openProfile(_ handle: String) {
        Task {
            do {
                let did = try await container.liveClient.resolveHandle(handle)
                mentionProfileActor = BlueskyActor(did: did, handle: handle, displayName: nil)
            } catch {
                mentionProfileActor = BlueskyActor(did: handle, handle: handle, displayName: nil)
            }
        }
    }

    /// Retry sending a failed message.
    private func retrySend(_ msg: ChatMessage) async {
        await chatStore.resendFailedMessage(convoId: conversation.id, messageId: msg.id, text: msg.text)
    }
}
