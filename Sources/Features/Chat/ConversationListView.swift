import SwiftUI

/// Lists all chat conversations for the active account with search,
/// swipe-to-mute/delete, batch edit (mute/unmute/delete), and navigation
/// to conversation detail or the new-conversation sheet.
struct ConversationListView: View {
    @EnvironmentObject var chatStore: ChatStore
    @EnvironmentObject var accountStore: AccountStore
    @EnvironmentObject var workspaceStore: ModerationWorkspaceStore
    @State private var showNewConvo = false
    @State private var searchText = ""
    @State private var navPath: [ChatConversation] = []
    @State private var editMode: EditMode = .inactive
    @State private var selectedConvos: Set<String> = []

    // MARK: - Computed properties

    /// Conversations filtered by the search text.
    /// Searches member names, group name, last message text, and any loaded message history.
    private var filteredConvos: [ChatConversation] {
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
                        .buttonStyle(.bordered)
                        if AppError.isAuthenticationFailure(chatError) {
                            Button {
                                ReauthenticationPromptState.shared.presentReauthentication()
                            } label: {
                                Label(loc("account.reauth.relogin"), systemImage: "person.crop.circle.badge.exclamationmark")
                            }
                            .buttonStyle(.borderedProminent)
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
                        .buttonStyle(.borderedProminent)
                        .padding(.top, 4)
                        Spacer()
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                } else {
                    List(selection: $selectedConvos) {
                        ForEach(filteredConvos) { convo in
                            NavigationLink(value: convo) {
                                ConversationRowView(conversation: convo, currentAccountDID: chatStore.currentAccountDID)
                            }
                            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                            .swipeActions(edge: .trailing) {
                                if convo.muted {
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
                            .foregroundStyle(Color.skyPrimary)
                            .frame(width: 52, height: 52)
                            .background(
                                Circle().fill(.ultraThinMaterial)
                            )
                            .overlay(
                                Circle().stroke(Color.skyPrimary.opacity(0.28), lineWidth: 0.75)
                            )
                            .shadow(color: .black.opacity(0.14), radius: 10, y: 4)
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
                await chatStore.loadConvos()
            }
            .task {
                openPendingConversationIfNeeded()
                guard chatStore.conversations.isEmpty, !chatStore.isLoadingConvos, accountStore.activeAccount != nil else { return }
                let pw = accountStore.activeAccount.flatMap { accountStore.appPassword(for: $0) }
                await chatStore.rebuildConversations(for: accountStore.activeAccount, appPassword: pw)
            }
            .onAppear {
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
            }
            .onChange(of: workspaceStore.pendingChatConversation) { _, _ in
                openPendingConversationIfNeeded()
            }
            .onChange(of: workspaceStore.selectedTab) { _, _ in
                openPendingConversationIfNeeded()
            }
        }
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
            navPath = [conversation]
            workspaceStore.pendingChatConversation = nil
            workspaceStore.pendingChatConversationID = nil
            return
        }

        guard let conversationID = workspaceStore.pendingChatConversationID,
              let conversation = chatStore.conversations.first(where: { $0.id == conversationID })
        else { return }

        navPath = [conversation]
        workspaceStore.pendingChatConversationID = nil
    }

    struct ConversationRowView: View {
        let conversation: ChatConversation
        let currentAccountDID: String?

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

        private var isUnread: Bool {
            conversation.unreadCount > 0
        }

        var body: some View {
            HStack(spacing: 10) {
                avatar

                VStack(alignment: .leading, spacing: 1) {
                    Text(displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)

                    Text(lastMessagePreview)
                        .font(.caption)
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
                        if conversation.muted {
                            Image(systemName: "bell.slash.fill")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        if conversation.unreadCount > 0 {
                            RulyxCountPill(count: conversation.unreadCount)
                        }
                    }
                }
            }
            .padding(.vertical, 2)
        }

        @ViewBuilder
        private var avatar: some View {
            if let url = avatarURL {
                FreshAvatarImage(url: url) {
                    avatarPlaceholder
                }
                .frame(width: 42, height: 42)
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
                .frame(width: 42, height: 42)
                .overlay {
                    Image(systemName: conversation.kind == .group ? "person.3.fill" : "person.fill")
                        .font(.subheadline.weight(.medium))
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
