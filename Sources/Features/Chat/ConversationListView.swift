import SwiftUI

/// Lists all chat conversations for the active account with search,
/// local pin/archive, mark read/unread, swipe-to-mute/delete, batch edit
/// (mute/unmute/delete), and navigation to conversation detail or the
/// new-conversation sheet.
struct ConversationListView: View {
    @EnvironmentObject var chatStore: ChatStore
    @EnvironmentObject var accountStore: AccountStore
    @EnvironmentObject var workspaceStore: ModerationWorkspaceStore
    @State private var showNewConvo = false
    @State private var searchText = ""
    @State private var navPath: [ChatConversation] = []
    @State private var editMode: EditMode = .inactive
    @State private var selectedConvos: Set<String> = []
    /// Whether locally archived conversations are revealed in the list.
    @State private var showArchived = false

    /// One visually grouped block of conversations in the list.
    private struct ConversationSection: Identifiable {
        let id: String
        let title: String?
        let conversations: [ChatConversation]
    }

    // MARK: - Computed properties

    /// Whether the user is actively searching.
    private var isSearching: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Conversations filtered by the search text.
    /// Searches member names, group name, last message text, and any loaded message history.
    private var searchedConvos: [ChatConversation] {
        guard !searchText.isEmpty else { return chatStore.conversations }
        let query = searchText.lowercased()
        return chatStore.conversations.filter { convo in
            // 1. Member display name / handle
            if convo.members.contains(where: { member in
                member.handle.lowercased().contains(query) ||
                    (member.displayName?.lowercased().contains(query) ?? false)
            }) {
                return true
            }
            // 2. Group name
            if let groupName = convo.groupInfo?.name.lowercased(), groupName.contains(query) {
                return true
            }
            // 3. Last message preview text
            if let lastMessage = convo.lastMessage {
                switch lastMessage {
                case let .message(msg):
                    if msg.text.lowercased().contains(query) {
                        return true
                    }
                case .deleted, .system:
                    break
                }
            }
            // 4. Loaded message history (conversations the user has opened)
            if let messages = chatStore.messages[convo.id] {
                for kind in messages {
                    switch kind {
                    case let .message(msg):
                        if msg.text.lowercased().contains(query) {
                            return true
                        }
                    case .deleted, .system:
                        break
                    }
                }
            }
            return false
        }
    }

    /// Conversations visible outside the archive: everything not archived locally.
    private var activeConvos: [ChatConversation] {
        searchedConvos.filter { !chatStore.isArchived($0.id) }
    }

    /// Conversations archived locally.
    private var archivedConvos: [ChatConversation] {
        searchedConvos.filter { chatStore.isArchived($0.id) }
    }

    /// Whether a conversation counts as unread, either by the server count or the
    /// local "mark as unread" flag.
    private func isUnread(_ convo: ChatConversation) -> Bool {
        convo.unreadCount > 0 || chatStore.isLocallyUnread(convo.id)
    }

    /// Sections rendered in the list. While searching the list stays flat; otherwise
    /// pinned conversations come first, then unread ones, then the rest, and archived
    /// conversations appear last when revealed.
    private var sections: [ConversationSection] {
        if isSearching {
            let visible = showArchived ? searchedConvos : activeConvos
            guard !visible.isEmpty else { return [] }
            return [ConversationSection(id: "results", title: nil, conversations: visible)]
        }

        var result: [ConversationSection] = []
        let pinned = activeConvos.filter { chatStore.isPinned($0.id) }
        let unpinned = activeConvos.filter { !chatStore.isPinned($0.id) }
        let unread = unpinned.filter { isUnread($0) }
        let rest = unpinned.filter { !isUnread($0) }

        if !pinned.isEmpty {
            result.append(ConversationSection(id: "pinned", title: loc("chat.section.pinned"), conversations: pinned))
        }
        if !unread.isEmpty {
            result.append(ConversationSection(id: "unread", title: loc("chat.section.unread"), conversations: unread))
        }
        if !rest.isEmpty {
            result.append(ConversationSection(id: "others", title: nil, conversations: rest))
        }
        if showArchived, !archivedConvos.isEmpty {
            result.append(ConversationSection(id: "archived", title: loc("chat.section.archived"), conversations: archivedConvos))
        }
        return result
    }

    /// Flat list of every conversation currently visible in the list. Used by batch
    /// actions and select-all so they only touch what the user can see.
    private var filteredConvos: [ChatConversation] {
        sections.flatMap(\.conversations)
    }

    // MARK: - Body

    var body: some View {
        NavigationStack(path: $navPath) {
            Group {
                if chatStore.isLoadingConvos, chatStore.conversations.isEmpty {
                    LoadingPanel(message: loc("chat.loading"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let chatError = chatStore.error, chatStore.conversations.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 38, weight: .medium))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Color.warningOrange)
                        Text(loc: "chat.error.title")
                            .font(.headline)
                        Text(chatError.localizedDescription)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button(loc("state.error.retry")) {
                            Task { await chatStore.loadConvos() }
                        }
                        .buttonStyle(.rulyxSecondary)
                        if AppError.isAuthenticationFailure(chatError) {
                            Button {
                                ReauthenticationPromptState.shared.presentReauthentication()
                            } label: {
                                Label(loc("account.reauth.relogin"), systemImage: "person.crop.circle.badge.exclamationmark")
                            }
                            .buttonStyle(.rulyxPrimary)
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                } else if chatStore.conversations.isEmpty {
                    VStack(spacing: 14) {
                        Spacer()
                        Image(systemName: "bubble.left.and.bubble.right")
                            .font(.system(size: 40, weight: .medium))
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(Color.skyPrimary)
                        Text(loc: "chat.empty.title")
                            .font(.headline)
                        Text(loc: "chat.empty.desc")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                        Button {
                            showNewConvo = true
                        } label: {
                            Label {
                                Text(loc: "chat.new")
                            } icon: {
                                Image(systemName: "square.and.pencil")
                            }
                        }
                        .buttonStyle(.rulyxPrimary)
                        .padding(.top, 4)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                } else if sections.isEmpty, !isSearching {
                    archivedEmptyState
                } else {
                    conversationList
                }
            }
            .searchable(text: $searchText, prompt: loc("chat.search.placeholder"))
            .safeAreaInset(edge: .top) {
                if let error = chatStore.error, !chatStore.conversations.isEmpty {
                    inlineErrorBanner(error)
                }
            }
            .navigationDestination(for: ChatConversation.self) { convo in
                ConversationDetailView(conversation: convo)
                    .environmentObject(chatStore)
                    .environmentObject(accountStore)
            }
            .pageTitle(Text(loc: "tab.chat"))
            .toolbar {
                if !chatStore.conversations.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        if editMode.isEditing {
                            Button(loc("chat.select_all")) {
                                let allIDs = Set(filteredConvos.map(\.id))
                                if selectedConvos == allIDs {
                                    selectedConvos = []
                                } else {
                                    selectedConvos = allIDs
                                }
                            }
                            .font(.body.weight(.medium))
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if editMode.isEditing {
                            Button(loc("actions.done")) {
                                withAnimation {
                                    selectedConvos = []
                                    editMode = .inactive
                                }
                            }
                            .font(.body.weight(.medium))
                        } else {
                            Button(loc("chat.edit")) {
                                withAnimation { editMode = .active }
                            }
                            .font(.subheadline)
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if !editMode.isEditing {
                            Menu {
                                Toggle(isOn: $showArchived) {
                                    Label(loc("chat.show_archived"), systemImage: "archivebox")
                                }
                            } label: {
                                Image(systemName: "ellipsis")
                                    .font(.body.weight(.semibold))
                            }
                            .accessibilityLabel(loc("chat.more_actions"))
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom) {
                if editMode.isEditing, !selectedConvos.isEmpty {
                    HStack(spacing: 16) {
                        Button {
                            let toMute = filteredConvos.filter { selectedConvos.contains($0.id) && !$0.muted }
                            for convo in toMute {
                                Task { await chatStore.mute(convoId: convo.id) }
                            }
                            withAnimation { selectedConvos = [] }
                        } label: {
                            Label(loc("chat.mute"), systemImage: "bell.slash")
                        }
                        .buttonStyle(.bordered)

                        Button {
                            let toUnmute = filteredConvos.filter { selectedConvos.contains($0.id) && $0.muted }
                            for convo in toUnmute {
                                Task { await chatStore.unmute(convoId: convo.id) }
                            }
                            withAnimation { selectedConvos = [] }
                        } label: {
                            Label(loc("chat.unmute"), systemImage: "bell")
                        }
                        .buttonStyle(.bordered)

                        Spacer()

                        Button(role: .destructive) {
                            for convo in filteredConvos where selectedConvos.contains(convo.id) {
                                Task { await chatStore.leave(convoId: convo.id) }
                            }
                            withAnimation { selectedConvos = [] }
                        } label: {
                            Label(loc("chat.delete"), systemImage: "trash")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(.red)
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(.bar)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !editMode.isEditing {
                    Button {
                        showNewConvo = true
                    } label: {
                        Image(systemName: "square.and.pencil")
                            .font(.title3.weight(.semibold))
                            .foregroundStyle(Color(red: 0.02, green: 0.067, blue: 0.11))
                            .frame(width: 52, height: 52)
                            .background(
                                LinearGradient.skyPrimaryGradient,
                                in: Circle()
                            )
                    }
                    .accessibilityLabel(loc("chat.new"))
                    .padding(.trailing, 16)
                    .padding(.bottom, 16)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .sheet(isPresented: $showNewConvo) {
                NewConversationSheet { convo in
                    showNewConvo = false
                    if let convo {
                        workspaceStore.pendingChatConversation = convo
                    }
                    Task { await chatStore.loadConvos() }
                }
                .environmentObject(accountStore)
                .environmentObject(chatStore)
            }
            .refreshable {
                chatStore.expireTimedMutes()
                await chatStore.loadConvos()
            }
            .task {
                openPendingConversationIfNeeded()
                guard chatStore.conversations.isEmpty, !chatStore.isLoadingConvos, accountStore.activeAccount != nil else { return }
                let pw = accountStore.activeAccount.flatMap { accountStore.appPassword(for: $0) }
                await chatStore.rebuildConversations(for: accountStore.activeAccount, appPassword: pw)
            }
            .onAppear {
                chatStore.expireTimedMutes()
                openPendingConversationIfNeeded()
                chatStore.setChatViewVisible(true, token: "conversationList")
            }
            .onDisappear {
                chatStore.setChatViewVisible(false, token: "conversationList")
            }
            .onChange(of: accountStore.activeAccountID) { _, _ in
                navPath = []
                selectedConvos = []
                editMode = .inactive
                searchText = ""
                showArchived = false
            }
            .onChange(of: workspaceStore.pendingChatConversation) { _, _ in
                openPendingConversationIfNeeded()
            }
            .onChange(of: workspaceStore.selectedTab) { _, _ in
                openPendingConversationIfNeeded()
            }
        }
    }

    // MARK: - List

    /// Grouped conversation list: pinned, unread, rest, and archived sections.
    private var conversationList: some View {
        List(selection: $selectedConvos) {
            ForEach(sections) { section in
                Section {
                    ForEach(section.conversations) { convo in
                        conversationRow(convo)
                    }
                } header: {
                    if let title = section.title {
                        Text(title)
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .textCase(nil)
                    }
                }
            }

            if chatStore.conversations.count >= 50 {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .task { await chatStore.loadMoreConvos() }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
        .environment(\.editMode, $editMode)
    }

    /// Single conversation row with navigation, swipe actions, and a context menu.
    private func conversationRow(_ convo: ChatConversation) -> some View {
        NavigationLink(value: convo) {
            ConversationRowView(
                conversation: convo,
                currentAccountDID: chatStore.currentAccountDID,
                isPinned: chatStore.isPinned(convo.id),
                isTimedMuted: chatStore.isTimedMuted(convo.id),
                isLocallyUnread: chatStore.isLocallyUnread(convo.id)
            )
        }
        .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 2, trailing: 12))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            conversationActions(for: convo)
        }
        .contextMenu {
            conversationActions(for: convo)
        }
    }

    /// Pin, archive, read state, mute, and delete actions shared by swipe actions and
    /// the context menu.
    @ViewBuilder
    private func conversationActions(for convo: ChatConversation) -> some View {
        let pinned = chatStore.isPinned(convo.id)
        let archived = chatStore.isArchived(convo.id)
        let muted = chatStore.isEffectivelyMuted(convo.id)

        if isUnread(convo) {
            Button {
                markRead(convo)
            } label: {
                Label(loc("chat.mark_read"), systemImage: "envelope.open")
            }
            .tint(.green)
        } else {
            Button {
                chatStore.markUnread(convoId: convo.id)
            } label: {
                Label(loc("chat.mark_unread"), systemImage: "envelope.badge")
            }
            .tint(.green)
        }

        Button {
            chatStore.setPinned(convoId: convo.id, pinned: !pinned)
        } label: {
            Label(loc(pinned ? "chat.unpin" : "chat.pin"), systemImage: pinned ? "pin.slash" : "pin")
        }
        .tint(.blue)

        Button {
            chatStore.setArchived(convoId: convo.id, archived: !archived)
        } label: {
            Label(loc(archived ? "chat.unarchive" : "chat.archive"), systemImage: "archivebox")
        }
        .tint(.indigo)

        if muted {
            Button {
                Task { await chatStore.unmute(convoId: convo.id) }
            } label: {
                Label(loc("chat.unmute"), systemImage: "bell")
            }
            .tint(.orange)
        } else {
            Button {
                Task { await chatStore.mute(convoId: convo.id) }
            } label: {
                Label(loc("chat.mute"), systemImage: "bell.slash")
            }
            .tint(.orange)
        }

        Button(role: .destructive) {
            Task { await chatStore.leave(convoId: convo.id) }
        } label: {
            Label(loc("chat.delete"), systemImage: "trash")
        }
    }

    /// Shown when every remaining conversation is archived and the archive is hidden.
    private var archivedEmptyState: some View {
        VStack(spacing: 14) {
            Spacer()
            Image(systemName: "archivebox")
                .font(.system(size: 38, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(.secondary)
            Text(loc: "chat.empty.archived")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button {
                withAnimation { showArchived = true }
            } label: {
                Label(loc("chat.show_archived"), systemImage: "archivebox")
            }
            .buttonStyle(.bordered)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }

    /// Marks a conversation read, passing the last known message ID when available.
    private func markRead(_ convo: ChatConversation) {
        Task { await chatStore.markRead(convoId: convo.id, messageId: lastMessageID(of: convo)) }
    }

    /// Extracts the ID of the newest message in a conversation's last-message preview.
    private func lastMessageID(of convo: ChatConversation) -> String? {
        guard case let .some(.message(message)) = convo.lastMessage else { return nil }
        return message.id
    }

    /// Inline, dismissible error strip shown above an existing conversation list instead of
    /// a blocking modal alert.
    private func inlineErrorBanner(_ error: Error) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Color.warningOrange)
            Text(error.localizedDescription)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 8)
            Button(loc("state.error.retry")) {
                Task { await chatStore.loadConvos() }
            }
            .font(.caption.weight(.semibold))
            Button {
                chatStore.error = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel(loc("actions.close"))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func openPendingConversationIfNeeded() {
        guard workspaceStore.selectedTab == .chat else { return }

        if let conversation = workspaceStore.pendingChatConversation {
            if chatStore.isArchived(conversation.id) {
                showArchived = true
            }
            navPath = [conversation]
            workspaceStore.pendingChatConversation = nil
            workspaceStore.pendingChatConversationID = nil
            return
        }

        guard let conversationID = workspaceStore.pendingChatConversationID,
              let conversation = chatStore.conversations.first(where: { $0.id == conversationID })
        else { return }

        if chatStore.isArchived(conversation.id) {
            showArchived = true
        }
        navPath = [conversation]
        workspaceStore.pendingChatConversationID = nil
    }

    struct ConversationRowView: View {
        let conversation: ChatConversation
        let currentAccountDID: String?
        var isPinned = false
        var isTimedMuted = false
        var isLocallyUnread = false

        private var partnerMembers: [ChatMemberProfile] {
            guard let did = currentAccountDID else { return conversation.members }
            return conversation.members.filter { $0.did != did }
        }

        private var displayName: String {
            if let groupInfo = conversation.groupInfo, !groupInfo.name.isEmpty {
                return groupInfo.name
            }
            let others = partnerMembers
            if others.count == 1 {
                return others[0].displayName ?? others[0].handle
            }
            let names = others.prefix(3).map { $0.displayName ?? $0.handle }
            if others.count > 3 {
                return (names + ["+\(others.count - 3)"]).joined(separator: ", ")
            }
            if others.isEmpty {
                return loc("chat.unknown")
            }
            return names.joined(separator: ", ")
        }

        private var avatarURL: URL? {
            if conversation.kind == .group {
                return nil
            }
            return partnerMembers.first?.avatarURL
        }

        private var lastMessagePreview: String {
            guard let last = conversation.lastMessage else { return "" }
            switch last {
            case let .message(m): return m.text
            case .deleted: return loc("chat.message.deleted")
            case let .system(s): return systemMessageText(s)
            }
        }

        private var lastMessageTime: String {
            guard let last = conversation.lastMessage else { return "" }
            let date: Date = switch last {
            case let .message(m): m.sentAt
            case let .deleted(d): d.sentAt
            case let .system(s): s.sentAt
            }
            return formatRelativeTime(date)
        }

        /// Unread when the server reports unread messages or the conversation was
        /// marked unread locally.
        private var isUnread: Bool {
            conversation.unreadCount > 0 || isLocallyUnread
        }

        /// Whether the conversation should show the muted bell (server mute or timed mute).
        private var isMuted: Bool {
            conversation.muted || isTimedMuted
        }

        /// Local "mark as unread" without a server count still needs a visible marker.
        private var showsLocalUnreadDot: Bool {
            isLocallyUnread && conversation.unreadCount == 0
        }

        var body: some View {
            HStack(spacing: 10) {
                avatar

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        if isPinned {
                            Image(systemName: "pin.fill")
                                .font(.caption2)
                                .foregroundStyle(Color.skyPrimary)
                                .accessibilityHidden(true)
                        }
                        Text(displayName)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }

                    Text(lastMessagePreview)
                        .font(isUnread ? .caption.weight(.medium) : .caption)
                        .foregroundStyle(isUnread ? Color(.label) : Color(.secondaryLabel))
                        .lineLimit(1)
                }

                Spacer(minLength: 8)

                VStack(alignment: .trailing, spacing: 3) {
                    Text(lastMessageTime)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()

                    HStack(spacing: 4) {
                        if isMuted {
                            Image(systemName: "bell.slash.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                        if conversation.unreadCount > 0 {
                            RulyxCountPill(count: conversation.unreadCount)
                        } else if showsLocalUnreadDot {
                            Circle()
                                .fill(Color.skyPrimary)
                                .frame(width: 8, height: 8)
                                .accessibilityLabel(loc("profile.moderation.unread"))
                        }
                    }
                }
            }
            .padding(.vertical, 6)
            .padding(.horizontal, RulyxSpacing.xs)
            .contentShape(Rectangle())
        }

        @ViewBuilder
        private var avatar: some View {
            if let url = avatarURL {
                FreshAvatarImage(url: url) {
                    avatarPlaceholder
                }
                .frame(width: 36, height: 36)
                .clipShape(Circle())
                .overlay {
                    Circle().stroke(Color.white.opacity(0.18), lineWidth: 1)
                }
            } else {
                avatarPlaceholder
            }
        }

        private var avatarPlaceholder: some View {
            Circle()
                .fill(Color.skyPrimary.opacity(0.14))
                .frame(width: 36, height: 36)
                .overlay {
                    Image(systemName: conversation.kind == .group ? "person.3.fill" : "person.fill")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Color.skyPrimary)
                }
        }

        private func systemMessageText(_ msg: ChatSystemMessage) -> String {
            switch msg.data {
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

        private func formatRelativeTime(_ date: Date) -> String {
            let diff = Date().timeIntervalSince(date)
            if diff < 60 {
                return loc("time.just_now")
            }
            if diff < 3600 {
                return "\(Int(diff / 60))m"
            }
            if diff < 86400 {
                return "\(Int(diff / 3600))h"
            }
            if diff < 604_800 {
                return "\(Int(diff / 86400))d"
            }
            return date.formatted(date: .numeric, time: .omitted)
        }
    }
}
