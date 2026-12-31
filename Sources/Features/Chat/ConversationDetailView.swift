import PhotosUI
import SwiftUI
import UIKit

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
    @State private var showPhotoPicker = false
    @State private var photoPickerItem: PhotosPickerItem?
    @State private var pendingPhoto: UIImage?
    @State private var showGIFPicker = false
    @State private var pendingGIF: GIFResult?
    @FocusState private var isFocused: Bool

    let conversation: ChatConversation

    /// Messages for the current conversation.
    private var convoMessages: [ChatMessageKind] {
        chatStore.messages[conversation.id] ?? []
    }

    /// Live server-side muted state for this conversation (the `conversation` snapshot
    /// may be stale after a mute/unmute).
    private var isConversationMuted: Bool {
        chatStore.conversations.first(where: { $0.id == conversation.id })?.muted ?? conversation.muted
    }

    /// Whether the conversation is muted locally for a finite duration.
    private var isTimedMuted: Bool {
        chatStore.isTimedMuted(conversation.id)
    }

    /// Whether the conversation is muted at all (server mute or local timed mute).
    private var isMuted: Bool {
        isConversationMuted || isTimedMuted
    }

    /// Whether an attachment is staged in the composer.
    private var hasAttachment: Bool {
        pendingPhoto != nil || pendingGIF != nil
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
                    .buttonStyle(.rulyxSecondary)
                    if AppError.isAuthenticationFailure(error) {
                        Button {
                            ReauthenticationPromptState.shared.presentReauthentication()
                        } label: {
                            Label(loc("account.reauth.relogin"), systemImage: "person.crop.circle.badge.exclamationmark")
                        }
                        .buttonStyle(.rulyxPrimary)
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
            chatStore.expireTimedMutes()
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
                            avatarView(url: member.avatarURL, size: 28)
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
                    if isMuted {
                        Button {
                            Task { await chatStore.unmute(convoId: conversation.id) }
                        } label: {
                            Label(loc("chat.unmute"), systemImage: "bell")
                        }
                        if let until = chatStore.muteExpiry(convoId: conversation.id) {
                            Button {} label: {
                                Label(
                                    loc("chat.muted_until").replacingOccurrences(of: "{time}", with: mutedUntilText(until)),
                                    systemImage: "clock"
                                )
                            }
                            .disabled(true)
                        }
                    } else {
                        Section(loc("chat.mute")) {
                            Button(loc("chat.mute.1h")) {
                                chatStore.mute(convoId: conversation.id, until: Date().addingTimeInterval(3600))
                            }
                            Button(loc("chat.mute.8h")) {
                                chatStore.mute(convoId: conversation.id, until: Date().addingTimeInterval(8 * 3600))
                            }
                            Button(loc("chat.mute.1w")) {
                                chatStore.mute(convoId: conversation.id, until: Date().addingTimeInterval(7 * 86400))
                            }
                            Button(loc("chat.mute.forever")) {
                                Task { await chatStore.mute(convoId: conversation.id) }
                            }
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
                .accessibilityLabel(loc("chat.more_actions"))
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
                                Image(systemName: "xmark")
                                    .font(.body.weight(.semibold))
                                    .frame(minWidth: 44, minHeight: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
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
                            Image(systemName: "xmark")
                                .font(.body.weight(.semibold))
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(loc("actions.done"))
                    }
                }
            }
            .interactiveDismissDisabled(false)
        }
        .photosPicker(isPresented: $showPhotoPicker, selection: $photoPickerItem, matching: .images, photoLibrary: .shared())
        .sheet(isPresented: $showGIFPicker) {
            GIFPickerView { gif in
                pendingGIF = gif
                pendingPhoto = nil
                photoPickerItem = nil
            }
            .environmentObject(localizationManager)
        }
        .onChange(of: photoPickerItem) { _, item in
            guard let item else { return }
            Task { await loadPhoto(from: item) }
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
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Color.skyPrimary)
                            .frame(width: 36, height: 36)
                            .background(Color.rulyxCard, in: Circle())
                            .overlay(Circle().strokeBorder(Color.rulyxCardBorder, lineWidth: 1))
                            .frame(minWidth: 44, minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .padding(.trailing, 12)
                    .padding(.bottom, 8)
                    .transition(.scale.combined(with: .opacity))
                }
            }
        }
    }

    /// Bottom input bar: optional attachment preview above a growing multi-line field in a
    /// rounded surface, an attachment picker button, and a circular send button that turns
    /// brand-blue only when there is something to send.
    private var sendBar: some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            if hasAttachment {
                attachmentPreview
            }
            HStack(alignment: .bottom, spacing: RulyxSpacing.xs + 2) {
                attachmentMenu

                TextField(loc("chat.message.placeholder"), text: $messageText, axis: .vertical)
                    .lineLimit(1 ... 5)
                    .focused($isFocused)
                    .disabled(chatStore.isSendingMessage)
                    .font(.subheadline)
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.vertical, RulyxSpacing.sm)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color.rulyxInset)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(Color.rulyxCardBorder, lineWidth: 0.5)
                    )

                sendButton
            }
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, RulyxSpacing.xs + 1)
        .background(.bar)
    }

    /// Circular send button. Disabled while an attachment is staged because the chat API
    /// layer has no image/embed send support yet.
    private var sendButton: some View {
        Button {
            let text = messageText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, !hasAttachment else { return }
            messageText = ""
            Task { await chatStore.sendMessage(convoId: conversation.id, text: text) }
        } label: {
            if chatStore.isSendingMessage {
                ProgressView()
                    .frame(width: 34, height: 34)
            } else {
                let isDisabled = messageText.trimmingCharacters(in: .whitespaces).isEmpty || hasAttachment
                Image(systemName: "arrow.up")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isDisabled ? Color.secondary : Color(red: 0.02, green: 0.067, blue: 0.11))
                    .frame(width: 34, height: 34)
                    .background {
                        if isDisabled {
                            Circle().fill(Color.rulyxInset)
                        } else {
                            Circle().fill(LinearGradient.skyPrimaryGradient)
                        }
                    }
                    .overlay(Circle().strokeBorder(Color.rulyxCardBorder, lineWidth: 0.5))
            }
        }
        .disabled(messageText.trimmingCharacters(in: .whitespaces).isEmpty || hasAttachment || chatStore.isSendingMessage)
        .accessibilityLabel(loc("chat.send"))
    }

    /// Attachment picker menu: photo library or GIF search.
    private var attachmentMenu: some View {
        Menu {
            Button {
                showPhotoPicker = true
            } label: {
                Label(loc("chat.attach.photo"), systemImage: "photo")
            }
            Button {
                showGIFPicker = true
            } label: {
                Label(loc("chat.attach.gif"), systemImage: "face.smiling")
            }
        } label: {
            Image(systemName: "plus.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.skyPrimary)
                .frame(width: 34, height: 34)
        }
        .accessibilityLabel(loc("chat.attach.add"))
    }

    /// Removable preview of the staged photo or GIF shown above the text field.
    private var attachmentPreview: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                attachmentThumbnail

                VStack(alignment: .leading, spacing: 1) {
                    Text(pendingGIF != nil ? loc("chat.attach.gif") : loc("chat.attach.photo"))
                        .font(.subheadline.weight(.medium))
                    if let gif = pendingGIF, !gif.title.isEmpty {
                        Text(gif.title)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 8)

                Button {
                    clearAttachment()
                } label: {
                    Image(systemName: "xmark")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.black.opacity(0.65)))
                        .overlay(Circle().strokeBorder(.white.opacity(0.22), lineWidth: 0.5))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(loc("chat.attach.remove"))
            }

            Text(loc("chat.attach.unsupported"))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(RulyxSpacing.sm)
        .background(
            RoundedRectangle(cornerRadius: RulyxRadius.card, style: .continuous)
                .fill(Color.rulyxInset)
        )
        .overlay(
            RoundedRectangle(cornerRadius: RulyxRadius.card, style: .continuous)
                .strokeBorder(Color.rulyxCardBorder, lineWidth: 0.5)
        )
    }

    /// Small square preview of the staged attachment.
    @ViewBuilder
    private var attachmentThumbnail: some View {
        if let image = pendingPhoto {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: 56, height: 56)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        } else if let gif = pendingGIF {
            AsyncImage(url: URL(string: gif.previewURL)) { phase in
                switch phase {
                case let .success(image):
                    image.resizable().scaledToFill()
                default:
                    Image(systemName: "photo")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(.quaternary)
                }
            }
            .frame(width: 56, height: 56)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    /// Clears any staged attachment.
    private func clearAttachment() {
        pendingPhoto = nil
        pendingGIF = nil
        photoPickerItem = nil
    }

    /// Loads, downsamples, and stages the picked photo.
    private func loadPhoto(from item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else { return }
        pendingPhoto = downsampleImage(image, maxDimension: 1600)
        pendingGIF = nil
    }

    /// Downsamples an image so its longest side stays within `maxDimension` points.
    private func downsampleImage(_ image: UIImage, maxDimension: CGFloat) -> UIImage {
        let longest = max(image.size.width, image.size.height)
        guard longest > maxDimension, longest > 0 else { return image }
        let scale = maxDimension / longest
        let targetSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }

    /// Formats the expiry of a timed mute for the menu caption.
    private func mutedUntilText(_ date: Date) -> String {
        date.formatted(
            .dateTime.month(.abbreviated).day().hour().minute()
                .locale(Locale(identifier: localizationManager.currentLanguage))
        )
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
                .background(Color.rulyxInset, in: Capsule())
                .overlay(Capsule().strokeBorder(Color.rulyxCardBorder, lineWidth: 0.5))
            Spacer()
        }
        .padding(.vertical, RulyxSpacing.xs + 1)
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
                .padding(.horizontal, RulyxSpacing.md)
                .background(Color.rulyxInset, in: Capsule())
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
