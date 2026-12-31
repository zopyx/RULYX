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
    @State private var kindFilter: ListKindFilter = .all
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Segmented filter applied to the dashboard's list sections.
    enum ListKindFilter: String, CaseIterable, Hashable {
        case all
        case moderation
        case regular
    }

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
                    dashboardContent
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

    // MARK: - Dashboard content

    private var dashboardContent: some View {
        ScrollView {
            LazyVStack(spacing: RulyxSpacing.sm) {
                heroStrip

                if let activeAccount = accountStore.activeAccount {
                    accountCard(activeAccount)
                }

                metricCard

                kindSegmentedRow

                if let errorMessage = viewModel.errorMessage {
                    RulyxBanner(message: errorMessage, style: .error, actionTitle: loc("actions.retry")) {
                        viewModel.errorMessage = nil
                        Task {
                            await reload()
                        }
                    }
                }

                if kindFilter != .regular {
                    moderationListsSection
                }

                if kindFilter != .moderation {
                    regularListsSection
                }

                advancedToolsSection
            }
            .padding(.horizontal, RulyxSpacing.md)
            .padding(.top, RulyxSpacing.xs)
            .padding(.bottom, RulyxSpacing.xl)
        }
        .scrollIndicators(.hidden)
        .background(Color.rulyxCanvas.ignoresSafeArea())
        .refreshable {
            await reload()
        }
    }

    private var moderationLists: [BlueskyList] {
        viewModel.listsByKind[.moderation] ?? []
    }

    private var regularLists: [BlueskyList] {
        viewModel.listsByKind[.regular] ?? []
    }

    private var visibleListsCount: Int {
        switch kindFilter {
        case .all: moderationLists.count + regularLists.count
        case .moderation: moderationLists.count
        case .regular: regularLists.count
        }
    }

    private func filterTitle(_ filter: ListKindFilter) -> String {
        switch filter {
        case .all: loc("rel.filter.all")
        case .moderation: loc("lists.moderation")
        case .regular: loc("lists.regular")
        }
    }

    private var heroLabel: String {
        switch kindFilter {
        case .all: loc("sidebar.all_lists")
        case .moderation: loc("lists.moderation_lists")
        case .regular: loc("lists.lists")
        }
    }

    /// Compact hero strip: count of the lists shown for the active filter, plus progress while
    /// the dashboard is refreshing.
    private var heroStrip: some View {
        RulyxHeroStrip(
            value: "\(visibleListsCount)",
            label: heroLabel,
            systemImage: "list.bullet.rectangle.portrait.fill",
            progressText: viewModel.isRefreshing ? loc("lists.loading") : nil,
            isLoading: viewModel.isRefreshing
        )
    }

    /// Dense segmented filter: All · Moderation · Regular.
    private var kindSegmentedRow: some View {
        HStack(spacing: 2) {
            ForEach(ListKindFilter.allCases, id: \.self) { filter in
                let isActive = kindFilter == filter
                Button {
                    withAnimation(reduceMotion ? nil : RulyxMotion.standard) {
                        kindFilter = filter
                    }
                } label: {
                    Text(filterTitle(filter))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(isActive ? Color(red: 0.02, green: 0.067, blue: 0.11) : Color.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if isActive {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(LinearGradient.skyPrimaryGradient)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isActive ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Color.rulyxInset, in: RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                .strokeBorder(Color.rulyxCardBorder, lineWidth: 1)
        )
    }

    /// Compact account card: avatar, display name and handle; taps through to the own profile.
    private func accountCard(_ account: AppAccount) -> some View {
        Button {
            presentationState.showProfile = true
        } label: {
            HStack(spacing: RulyxSpacing.sm + 2) {
                accountAvatar(url: viewModel.activeProfile?.avatarURL, name: account.displayName)
                VStack(alignment: .leading, spacing: 1) {
                    Text(account.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(account.handle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: RulyxSpacing.xxs)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.semibold))
                    .flipsForRightToLeftLayoutDirection(true)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, RulyxSpacing.md)
            .padding(.vertical, RulyxSpacing.sm)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        .accessibilityLabel("\(account.displayName), \(account.handle)")
        .accessibilityHint(loc("lists.account_summary.hint"))
        .accessibilityAddTraits(.isButton)
    }

    @ViewBuilder
    private func accountAvatar(url: URL?, name: String) -> some View {
        if url != nil {
            FreshAvatarImage(url: url) {
                accountAvatarPlaceholder(name: name)
            }
            .frame(width: 30, height: 30)
            .clipShape(Circle())
            .overlay(Circle().stroke(Color.white.opacity(0.18), lineWidth: 1))
            .accessibilityHidden(true)
        } else {
            accountAvatarPlaceholder(name: name)
                .accessibilityHidden(true)
        }
    }

    private func accountAvatarPlaceholder(name: String) -> some View {
        Circle()
            .fill(Color.skyPrimary.opacity(0.16))
            .frame(width: 30, height: 30)
            .overlay {
                Text(name.prefix(1).uppercased())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.skyPrimary)
            }
    }

    private var moderationListsSection: some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            RulyxSectionHeader(
                loc("lists.moderation_lists"),
                count: moderationLists.count,
                helpAction: { showModerationListsHelp = true }
            ) {
                createListButton(kind: .moderation, label: loc("lists.create_moderation"))
            }
            listCard(moderationLists, emptyKey: "lists.create_first_mod", kind: .moderation)
        }
    }

    private var regularListsSection: some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            RulyxSectionHeader(
                loc("lists.lists"),
                count: regularLists.count,
                helpAction: { showListsHelp = true }
            ) {
                createListButton(kind: .regular, label: loc("lists.create_regular"))
            }
            listCard(regularLists, emptyKey: "lists.create_first", kind: .regular)
        }
    }

    private func createListButton(kind: BlueskyList.Kind, label: String) -> some View {
        Button {
            presentationState.createListKind = kind
            presentationState.isShowingCreateList = true
        } label: {
            Image(systemName: "plus")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Color.skyPrimary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    @ViewBuilder
    private func listCard(_ lists: [BlueskyList], emptyKey: String, kind: BlueskyList.Kind) -> some View {
        if lists.isEmpty {
            Button {
                presentationState.createListKind = kind
                presentationState.isShowingCreateList = true
            } label: {
                HStack(spacing: RulyxSpacing.sm + 2) {
                    RulyxIconTile(systemImage: "plus", tint: .skyPrimary, size: 30)
                    Text(loc(emptyKey))
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer(minLength: RulyxSpacing.xxs)
                }
                .padding(.horizontal, RulyxSpacing.md)
                .padding(.vertical, RulyxSpacing.xs + 1)
                .frame(minHeight: 44)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        } else {
            cardContainer {
                ForEach(Array(lists.enumerated()), id: \.element.id) { index, list in
                    if index > 0 {
                        rowSeparator
                    }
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
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var advancedToolsSection: some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            RulyxSectionHeader(loc("lists.advanced"), helpAction: { showAdvancedHelp = true })
            cardContainer {
                advancedRow(icon: "at", title: loc("lists.advanced.mentions_button")) {
                    presentationState.showMentionsSearch = true
                }
                rowSeparator
                advancedRow(icon: "magnifyingglass", title: loc("lists.advanced.customsearch_button")) {
                    presentationState.showCustomSearch = true
                }
                rowSeparator
                advancedRow(icon: "arrowshape.turn.up.left", title: loc("lists.advanced.directreplies_button")) {
                    presentationState.showDirectReplies = true
                }
            }
        }
    }

    private func advancedRow(icon: String, title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            RulyxListRow(title: title, systemImage: icon, tint: .skyPrimary)
        }
        .buttonStyle(.plain)
    }

    /// Card container for a group of dense rows: card fill, hairline border, 12 pt radius.
    private func cardContainer(@ViewBuilder content: () -> some View) -> some View {
        VStack(spacing: 0, content: content)
            .background(Color.rulyxCard, in: RoundedRectangle(cornerRadius: RulyxRadius.card, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: RulyxRadius.card, style: .continuous)
                    .strokeBorder(Color.rulyxCardBorder, lineWidth: 1)
            )
    }

    private var rowSeparator: some View {
        Rectangle()
            .fill(Color.rulyxSeparator)
            .frame(height: 1)
            .padding(.leading, 54)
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
        .clipShape(RoundedRectangle(cornerRadius: RulyxRadius.card, style: .continuous))
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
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
