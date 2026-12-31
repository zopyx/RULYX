import SwiftUI

/// Main moderation lists view — the primary screen of the Moderation tab.
///
/// Displays the active account summary, follower/following/blocking/blocked-by
/// relationship counts, the user's Bluesky moderation + regular lists, internal
/// (local-only) lists, and advanced search tools (mentions, custom search,
/// direct replies).
struct ListsView: View {
    @EnvironmentObject var accountStore: AccountStore
    @EnvironmentObject var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State var viewModel = ListsViewModel()

    // MARK: - Properties

    @State private var presentationState = PresentationState()
    @State private var isShowingUserSearch = false
    @State var exportFormat: ListsExportFormat?
    @State var isShowingListPicker = false
    @State var shareFileURL: URL?
    @State var isExporting = false
    @State var exportProgressMessage: String?
    @State var exportProgressFraction: Double?
    @State var showShareSheet = false
    @State private var showModerationListsHelp = false
    @State private var showListsHelp = false
    @State private var showAdvancedHelp = false

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Group {
                if accountStore.accounts.isEmpty {
                    EmptyStatePanel(
                        title: localizationManager.localized("lists.no_account.title"),
                        message: localizationManager.localized("lists.no_account.desc")
                    )
                } else if viewModel.isLoading, !viewModel.isRefreshing, viewModel.listsByKind.isEmpty {
                    LoadingPanel(message: localizationManager.localized("lists.loading"))
                } else {
                    List {
                        if let activeAccount = accountStore.activeAccount {
                            Section {
                                Button {
                                    presentationState.showProfile = true
                                } label: {
                                    AccountSummaryCard(
                                        account: activeAccount,
                                        avatarURL: viewModel.activeProfile?.avatarURL
                                    )
                                }
                                .buttonStyle(.plain)
                                .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                                .listRowBackground(Color.clear)
                            }
                        }

                        Section {
                            metricCard
                        }
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listSectionSeparator(.hidden)

                        Section {
                            if let lists = viewModel.listsByKind[.moderation], !lists.isEmpty {
                                ForEach(lists) { list in
                                    NavigationLink {
                                        ListDetailView(list: list, onListUpdated: { updatedList in
                                            viewModel.updateList(updatedList)
                                        }, onListDeleted: { deletedList in
                                            viewModel.removeList(deletedList)
                                        })
                                    } label: {
                                        ListRowView(list: list)
                                            .accessibilityLabel(String.localized("list.row.label", replacements: ["name": list.name, "count": "\(list.memberCount ?? 0)"]))
                                    }
                                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                    .buttonStyle(.plain)
                                }
                            } else {
                                Button {
                                    presentationState.createListKind = .moderation
                                    presentationState.isShowingCreateList = true
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "plus.circle")
                                            .font(.body)
                                            .foregroundStyle(.secondary)
                                        Text(loc: "lists.create_first_mod")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        } header: {
                            HStack(spacing: 8) {
                                Text(loc: "lists.moderation_lists")
                                HelpInfoButton(
                                    action: { showModerationListsHelp = true },
                                    accessibilityLabel: loc("lists.moderation_lists")
                                )
                                Spacer()
                                Button {
                                    presentationState.createListKind = .moderation
                                    presentationState.isShowingCreateList = true
                                } label: {
                                    Image(systemName: "plus")
                                }
                                .accessibilityLabel(loc("lists.create_moderation"))
                            }
                        }

                        Section {
                            if let lists = viewModel.listsByKind[.regular], !lists.isEmpty {
                                ForEach(lists) { list in
                                    NavigationLink {
                                        ListDetailView(list: list, onListUpdated: { updatedList in
                                            viewModel.updateList(updatedList)
                                        }, onListDeleted: { deletedList in
                                            viewModel.removeList(deletedList)
                                        })
                                    } label: {
                                        ListRowView(list: list)
                                            .accessibilityLabel(String.localized("list.row.label", replacements: ["name": list.name, "count": "\(list.memberCount ?? 0)"]))
                                    }
                                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                                    .buttonStyle(.plain)
                                }
                            } else {
                                Button {
                                    presentationState.createListKind = .regular
                                    presentationState.isShowingCreateList = true
                                } label: {
                                    HStack(spacing: 8) {
                                        Image(systemName: "plus.circle")
                                            .font(.body)
                                            .foregroundStyle(.secondary)
                                        Text(loc: "lists.create_first")
                                            .font(.subheadline)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        } header: {
                            HStack(spacing: 8) {
                                Text(loc: "lists.lists")
                                HelpInfoButton(
                                    action: { showListsHelp = true },
                                    accessibilityLabel: loc("lists.lists")
                                )
                                Spacer()
                                Button {
                                    presentationState.createListKind = .regular
                                    presentationState.isShowingCreateList = true
                                } label: {
                                    Image(systemName: "plus")
                                }
                                .accessibilityLabel(loc("lists.create_regular"))
                            }
                        }

                        Section {
                            Button {
                                presentationState.showMentionsSearch = true
                            } label: {
                                HStack(spacing: 12) {
                                    Text(loc: "lists.advanced.mentions_button")
                                        .font(.subheadline)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .flipsForRightToLeftLayoutDirection(true)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 3)
                            }
                            Button {
                                presentationState.showCustomSearch = true
                            } label: {
                                HStack(spacing: 12) {
                                    Text(loc: "lists.advanced.customsearch_button")
                                        .font(.subheadline)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .flipsForRightToLeftLayoutDirection(true)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 3)
                            }
                            Button {
                                presentationState.showDirectReplies = true
                            } label: {
                                HStack(spacing: 12) {
                                    Text(loc: "lists.advanced.directreplies_button")
                                        .font(.subheadline)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .flipsForRightToLeftLayoutDirection(true)
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 3)
                            }
                        } header: {
                            HStack(spacing: 8) {
                                Text(loc: "lists.advanced")
                                HelpInfoButton(
                                    action: { showAdvancedHelp = true },
                                    accessibilityLabel: loc("lists.advanced")
                                )
                            }
                        }

                        if let errorMessage = viewModel.errorMessage {
                            ErrorRetryBanner(message: errorMessage) {
                                viewModel.errorMessage = nil
                                Task {
                                    await reload()
                                }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                    .listSectionSpacing(.compact)
                    .refreshable {
                        await reload()
                    }
                }
            }
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .sheet(isPresented: $presentationState.isShowingBulkLookup) {
                NavigationStack {
                    BulkProfileLookupView()
                        .environmentObject(accountStore)
                }
            }
            .sheet(isPresented: $presentationState.isShowingCreateList) {
                ListMetadataSheet(mode: .create(kind: presentationState.createListKind)) { name, description, kind in
                    if let account = accountStore.activeAccount,
                       let appPassword = accountStore.appPassword(for: account)
                    {
                        Task {
                            do {
                                let newList = try await container.list.createList(
                                    name: name,
                                    description: description,
                                    kind: kind,
                                    account: account,
                                    appPassword: appPassword
                                )
                                viewModel.addList(newList)
                            } catch {
                                viewModel.errorMessage = AppError.userMessage(from: error)
                            }
                        }
                    }
                }
                .environmentObject(accountStore)
            }
            .sheet(isPresented: $isShowingUserSearch) {
                NavigationStack {
                    UserSearchSheet()
                        .environmentObject(accountStore)
                }
            }
            .sheet(isPresented: $isShowingListPicker) {
                exportListPickerSheet
            }
            .sheet(isPresented: $showModerationListsHelp) {
                helpSheet(
                    title: loc("lists.moderation_lists"),
                    text: loc("lists.moderation_lists.help")
                )
            }
            .sheet(isPresented: $showListsHelp) {
                helpSheet(
                    title: loc("lists.lists"),
                    text: loc("lists.lists.help")
                )
            }
            .sheet(isPresented: $showAdvancedHelp) {
                helpSheet(
                    title: loc("lists.advanced"),
                    text: loc("lists.advanced.help")
                )
            }
            .task(id: accountStore.activeAccountID) {
                await loadInitial()
            }
            .onChange(of: accountStore.activeAccountID) { _, newValue in
                viewModel.reset()
                if newValue != nil {
                    Task { await loadInitial() }
                }
            }
            .onReceive(NotificationCenter.default.publisher(for: .listsDidChange)) { notification in
                guard let account = notification.object as? AppAccount,
                      account.id == accountStore.activeAccount?.id else { return }
                Task { await reload() }
            }
            .navigationDestination(isPresented: $presentationState.showProfile) {
                if let activeAccount = accountStore.activeAccount {
                    BlueskyProfileView(
                        member: activeAccountMember(activeAccount),
                        list: nil
                    )
                    .environmentObject(accountStore)
                }
            }
            .navigationDestination(isPresented: $presentationState.showFollowers) {
                RelationshipsView(mode: .followers, initialCount: viewModel.activeProfile?.followersCount)
                    .environmentObject(accountStore)
            }
            .navigationDestination(isPresented: $presentationState.showFollowing) {
                RelationshipsView(
                    mode: .following,
                    initialCount: viewModel.activeProfile?.followsCount,
                    onCountUpdate: updateRelationshipCount
                )
                .environmentObject(accountStore)
            }
            .navigationDestination(isPresented: $presentationState.showBlocking) {
                RelationshipsView(
                    mode: .blocking,
                    initialCount: viewModel.blockingCount,
                    onCountUpdate: updateRelationshipCount
                )
                .environmentObject(accountStore)
            }
            .navigationDestination(isPresented: $presentationState.showBlockedBy) {
                RelationshipsView(
                    mode: .blockedBy,
                    initialCount: viewModel.blockedByCount,
                    onCountUpdate: updateRelationshipCount
                )
                .environmentObject(accountStore)
            }
            .navigationDestination(isPresented: $presentationState.showMentionsSearch) {
                if let activeAccount = accountStore.activeAccount {
                    MentionsSearchView(
                        did: activeAccount.did ?? activeAccount.handle,
                        handle: activeAccount.handle,
                        displayName: activeAccount.displayName
                    )
                    .environmentObject(accountStore)
                }
            }
            .navigationDestination(isPresented: $presentationState.showCustomSearch) {
                CustomSearchView()
                    .environmentObject(accountStore)
            }
            .navigationDestination(isPresented: $presentationState.showDirectReplies) {
                if let activeAccount = accountStore.activeAccount {
                    DirectRepliesView(
                        did: activeAccount.did ?? activeAccount.handle,
                        handle: activeAccount.handle,
                        displayName: activeAccount.displayName
                    )
                    .environmentObject(accountStore)
                }
            }
        }
        .id(workspaceStore.moderationNavigationResetToken)
        .onChange(of: workspaceStore.moderationNavigationResetToken) { _, _ in
            presentationState = PresentationState()
            exportFormat = nil
            isShowingListPicker = false
            shareFileURL = nil
            isExporting = false
            exportProgressMessage = nil
            exportProgressFraction = nil
            showShareSheet = false
        }
    }

    // MARK: - Helpers

    private func helpSheet(title: String, text: String) -> some View {
        NavigationStack {
            List {
                Section {
                    Text(text)
                        .font(.body)
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(title)
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
        }
    }

    private func loadInitial() async {
        let password = accountStore.activeAccount.flatMap { accountStore.appPassword(for: $0) }
        await viewModel.load(
            for: accountStore.activeAccount,
            appPassword: password,
            using: container.liveClient
        )
    }

    private func reload() async {
        let password = accountStore.activeAccount.flatMap { accountStore.appPassword(for: $0) }
        await viewModel.load(
            for: accountStore.activeAccount,
            appPassword: password,
            using: container.liveClient,
            isExplicitRefresh: true
        )
    }

    private func updateRelationshipCount(_ mode: RelationshipMode, _ count: Int) {
        viewModel.updateRelationshipCount(mode, count: count, for: accountStore.activeAccount)
    }

    /// The 2×2 relationship metric card: one neutral card with hairline dividers instead of
    /// four separate gradient tiles.
    private var metricCard: some View {
        let blockingLoading = viewModel.blockingCount == nil && (viewModel.isLoading || viewModel.isRefreshing)
        let blockedByLoading = viewModel.blockedByCount == nil && (viewModel.isLoading || viewModel.isRefreshing)
        return LazyVGrid(columns: [GridItem(.flexible(), spacing: 0), GridItem(.flexible(), spacing: 0)], spacing: 0) {
            metricButton(
                label: loc("lists.followers"),
                count: viewModel.activeProfile?.followersCount,
                showBottomDivider: true,
                showTrailingDivider: true
            ) { presentationState.showFollowers = true }

            metricButton(
                label: loc("lists.following"),
                count: viewModel.followingCount ?? viewModel.activeProfile?.followsCount,
                showBottomDivider: true
            ) { presentationState.showFollowing = true }

            metricButton(
                label: loc("lists.blocking"),
                count: viewModel.blockingCount,
                isLoading: blockingLoading,
                showTrailingDivider: true
            ) { presentationState.showBlocking = true }

            metricButton(
                label: loc("lists.blocked_by"),
                count: viewModel.blockedByCount,
                isLoading: blockedByLoading
            ) { presentationState.showBlockedBy = true }
        }
        .background(Color.rulyxCard, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.rulyxCardBorder, lineWidth: 1)
        )
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: .black.opacity(0.05), radius: 10, y: 6)
    }

    private func metricButton(
        label: String,
        count: Int?,
        isLoading: Bool = false,
        showBottomDivider: Bool = false,
        showTrailingDivider: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            RulyxMetricCell(
                label: label,
                value: count.map { "\($0)" },
                isLoading: isLoading,
                showBottomDivider: showBottomDivider,
                showTrailingDivider: showTrailingDivider
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(label), \(count.map { "\($0)" } ?? "-")")
        .accessibilityHint(loc("rel.view.hint"))
    }

    private func activeAccountMember(_ account: AppAccount) -> BlueskyListMember {
        BlueskyListMember(
            recordURI: "account:\(account.id.uuidString)",
            actor: BlueskyActor(
                did: account.did ?? account.handle,
                handle: account.handle,
                displayName: account.displayName,
                avatarURL: viewModel.activeProfile?.avatarURL
            )
        )
    }
}

#Preview {
    ListsView()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
}
