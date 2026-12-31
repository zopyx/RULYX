import SwiftUI

/// Full profile detail/inspection view for a Bluesky actor.
///
/// Displays profile metadata, follower/following/posts/media stats,
/// moderation controls (block/mute/follow/list membership), block-back
/// functionality (beta), subscribed moderation lists, owned lists,
/// list memberships, handle history, and reporting.
struct BlueskyProfileView: View {
    let member: BlueskyListMember
    let list: BlueskyList?

    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var chatStore: ChatStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel = BlueskyProfileViewModel()
    @State private var actionsVM: BlueskyProfileActionsViewModel? = nil
    @StateObject private var moderationInbox = ProfileModerationInboxViewModel()

    // MARK: - Properties

    @State private var isShowingAvatarPreview = false // Full-screen avatar overlay
    @State private var showPostBrowser = false // Posts browser sheet
    @State private var showMediaBrowser = false // Media browser sheet
    @State private var shareFileURL: URL?
    @State private var loadTask: Task<Void, Never>?
    @State private var moderationTask: Task<Void, Never>?
    @State private var exportTask: Task<Void, Never>?
    @State private var blockedAccessType: BlockedAccessType? // Blocked-access info sheet
    @State private var showBlockBackConfirm1 = false
    @State private var showBlockBackConfirm2 = false
    @State private var showManagePosts = false
    @State private var showExportSheet = false
    @State private var downloadFormat: ExportFileFormat = .csv
    @State private var isExportActive = false
    @State private var showListedOnLists = false
    @State private var showOwnedLists = false
    @State private var reportReasonText = ""
    @State private var searchAccount: AppAccount?
    @State private var showCreateModerationList = false
    @State private var showCreateRegularList = false
    @State private var showModerationListsHelp = false
    @State private var showListsHelp = false
    @State private var pendingCreateKind: BlueskyList.Kind?
    @State private var showBlockingListsPanel = false
    @State private var showProfileEditor = false
    @State private var showUnfollowConfirmation = false

    @AppStorage("confirmUnfollow") private var confirmUnfollow = true
    @AppStorage("confirmBlocks") private var confirmBlocks = true

    // MARK: - Computed properties

    /// Returns the preferred search account or falls back to the active account.
    private var preferredSearchAccount: AppAccount? {
        if let prefID = accountStore.preferredSearchAccountID,
           let prefAccount = accountStore.accounts.first(where: { $0.id == prefID })
        {
            prefAccount
        } else {
            accountStore.activeAccount
        }
    }

    /// Identifies whether the user tried to access posts or media that are
    /// blocked by the target account.
    enum BlockedAccessType: String, Identifiable {
        case posts
        case media
        var id: String {
            rawValue
        }
    }

    // MARK: - Body

    /// Pre-formatted media stats suffix ("2 images · 1 video"), nil when nothing was scanned or
    /// no media exists. Extracted from `body` so the compiler stays well under its type-check
    /// budget for this large view.
    private var mediaStatsSummary: String? {
        var parts: [String] = []
        if viewModel.mediaImageCount > 0 {
            parts.append("\(viewModel.mediaImageCount) image\(viewModel.mediaImageCount != 1 ? "s" : "")")
        }
        if viewModel.mediaVideoCount > 0 {
            parts.append("\(viewModel.mediaVideoCount) video\(viewModel.mediaVideoCount != 1 ? "s" : "")")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    var body: some View {
        Group {
            if let account = accountStore.activeAccount,
               let appPassword = accountStore.appPassword(for: account)
            {
                content(account: account, appPassword: appPassword)
            } else {
                ContentUnavailableView(
                    loc("list.detail.missing_creds"),
                    systemImage: "key.slash",
                    description: Text(loc: "list.detail.missing_creds.desc")
                )
            }
        }
        .pageTitle(member.actor.handle)
        .overlay {
            if isShowingAvatarPreview, let avatarURL = viewModel.profile?.avatarURL {
                Color.black.opacity(0.9)
                    .ignoresSafeArea()
                    .onTapGesture { isShowingAvatarPreview = false }
                    .overlay {
                        AsyncImage(url: avatarURL) { image in
                            image
                                .resizable()
                                .scaledToFit()
                                .padding(40)
                        } placeholder: {
                            ProgressView()
                                .tint(.white)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        Button {
                            isShowingAvatarPreview = false
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.title)
                                .foregroundStyle(.white.opacity(0.8))
                                .padding()
                        }
                    }
                    .transition(.opacity.animation(UIAccessibility.isReduceMotionEnabled ? nil : .easeInOut))
            }
        }
        .sheet(isPresented: $showPostBrowser) {
            if let profile = viewModel.profile {
                UserPostsView(
                    did: profile.did,
                    displayName: profile.displayName ?? profile.handle,
                    searchAccount: preferredSearchAccount
                )
                .environmentObject(accountStore)
            }
        }
        .sheet(isPresented: $showManagePosts) {
            ManagePostsView(did: member.actor.did)
                .environmentObject(accountStore)
        }
        .sheet(item: $shareFileURL) { url in
            ShareSheet(activityItems: [url])
        }
        .sheet(isPresented: $showExportSheet) {
            NavigationStack {
                VStack(spacing: 20) {
                    if let error = viewModel.exportError {
                        ContentUnavailableView(
                            label: { Label(loc("list.detail.alert_title"), systemImage: "exclamationmark.triangle") },
                            description: { Text(error) }
                        )
                    } else if isExportActive || viewModel.isExportingPosts {
                        ProgressView()
                            .scaleEffect(1.5)
                            .padding(.top, 40)
                        if let label = viewModel.exportProgressLabel {
                            Text(label)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Button(loc("actions.cancel"), role: .destructive) {
                            exportTask?.cancel()
                            exportTask = nil
                            showExportSheet = false
                        }
                        .buttonStyle(.bordered)
                    } else {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 48))
                            .foregroundStyle(Color.successGreen)
                        Text(loc("profile.export.complete"))
                            .font(.headline)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .navigationTitle(loc("profile.export.download_posts"))
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        ToolbarCloseButton()
                    }
                }
            }
            .presentationDetents([.height(260)])
        }
        .sheet(isPresented: $showMediaBrowser) {
            if let profile = viewModel.profile {
                MediaBrowserView(did: profile.did, handle: profile.handle)
                    .environmentObject(accountStore)
            }
        }
        .sheet(isPresented: $showListedOnLists) {
            ListedOnListsView(
                entries: viewModel.listedOnLists,
                isLoading: viewModel.isFetchingLists,
                progress: viewModel.listedOnProgress,
                errorMessage: viewModel.listError
            )
            .environmentObject(accountStore)
        }
        .sheet(isPresented: $showOwnedLists) {
            NavigationStack {
                if let ownedLists = viewModel.ownedLists {
                    if ownedLists.isEmpty {
                        ContentUnavailableView(loc("profile.stats.owned_lists.empty"), systemImage: "list.bullet", description: Text(loc: "profile.stats.owned_lists.empty_desc"))
                    } else {
                        List {
                            ForEach(ownedLists) { list in
                                NavigationLink {
                                    ListDetailView(
                                        list: list,
                                        onListUpdated: { _ in }
                                    )
                                    .environmentObject(accountStore)
                                    .environmentObject(workspaceStore)
                                } label: {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(list.name).font(.subheadline.weight(.semibold))
                                        Text(list.kind.title).font(.caption).foregroundStyle(.secondary)
                                        if let count = list.memberCount {
                                            Text(loc("profile.stats.owned_lists.member_count").replacingOccurrences(of: "{count}", with: "\(count)")).font(.caption).foregroundStyle(.secondary)
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                        .listStyle(.insetGrouped)
                    }
                } else {
                    ProgressView()
                }
            }
            .presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $viewModel.showReportSheet) {
            if let account = accountStore.activeAccount,
               let appPassword = accountStore.appPassword(for: account)
            {
                SimplifiedReportSheet(
                    title: loc("profile.report"),
                    selectedReason: $viewModel.selectedReportReason,
                    evidenceText: $reportReasonText,
                    isSubmitting: viewModel.isReporting,
                    makeSupportDraft: { makeProfileSupportDraft(for: viewModel.profile) },
                    onCancel: {
                        viewModel.showReportSheet = false
                    },
                    onSubmit: {
                        viewModel.showReportSheet = false
                        Task {
                            await viewModel.reportAccount(
                                reason: reportReasonText.nilIfBlank,
                                account: account,
                                appPassword: appPassword,
                                using: container.liveClient
                            )
                        }
                    }
                )
            }
        }
        .sheet(item: $blockedAccessType) { type in
            NavigationStack {
                VStack(spacing: 24) {
                    Spacer()

                    Image(systemName: "hand.raised.slash.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(Color.errorRed)
                        .symbolRenderingMode(.hierarchical)

                    VStack(spacing: 8) {
                        Text(loc: "profile.blocked.title")
                            .font(.title2.weight(.bold))
                        Text(loc: "profile.blocked.\(type.rawValue)_desc")
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .padding(.horizontal, 32)

                    Spacer()
                }
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(loc("actions.got_it")) { blockedAccessType = nil }
                    }
                }
            }
            .presentationDetents([.height(320)])
        }
        .sheet(isPresented: $showCreateModerationList) {
            if let sheetAccount = accountStore.activeAccount,
               let sheetAppPassword = accountStore.appPassword(for: sheetAccount)
            {
                ListMetadataSheet(mode: .create(kind: .moderation)) { name, description, _ in
                    Task {
                        await viewModel.createListAndAddActor(
                            name: name,
                            description: description,
                            kind: .moderation,
                            account: sheetAccount,
                            appPassword: sheetAppPassword,
                            using: container.liveClient
                        )
                    }
                }
                .environmentObject(accountStore)
            }
        }
        .sheet(isPresented: $showCreateRegularList) {
            if let sheetAccount = accountStore.activeAccount,
               let sheetAppPassword = accountStore.appPassword(for: sheetAccount)
            {
                ListMetadataSheet(mode: .create(kind: .regular)) { name, description, _ in
                    Task {
                        await viewModel.createListAndAddActor(
                            name: name,
                            description: description,
                            kind: .regular,
                            account: sheetAccount,
                            appPassword: sheetAppPassword,
                            using: container.liveClient
                        )
                    }
                }
                .environmentObject(accountStore)
            }
        }
        .sheet(isPresented: $showModerationListsHelp) {
            helpSheet(
                title: loc("profile.on_my_moderation_lists"),
                text: loc("profile.on_my_moderation_lists.help")
            )
        }
        .sheet(isPresented: $showListsHelp) {
            helpSheet(
                title: loc("profile.on_my_lists"),
                text: loc("profile.on_my_lists.help")
            )
        }
        .sheet(isPresented: $showBlockingListsPanel) {
            NavigationStack {
                List {
                    Section(loc("profile.blocking_lists.section_header")) {
                        ForEach(viewModel.blockingLists) { info in
                            if let uri = info.listURI {
                                NavigationLink {
                                    ListDetailView(
                                        list: BlueskyList(id: uri, name: info.name, description: "", memberCount: info.memberCount, kind: .moderation),
                                        onListUpdated: { _ in }
                                    )
                                    .environmentObject(accountStore)
                                    .environmentObject(workspaceStore)
                                } label: {
                                    Text(info.name)
                                }
                            } else {
                                Text(info.name)
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .navigationTitle(loc("profile.blocking_lists.panel_title"))
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        ToolbarCloseButton()
                    }
                }
            }
        }
        .sheet(isPresented: $showProfileEditor) {
            if let account = accountStore.activeAccount,
               let password = accountStore.appPassword(for: account)
            {
                ProfileEditView(account: account, appPassword: password)
                    .environmentObject(accountStore)
            }
        }
        .confirmationDialog(
            loc("profile.create_list_confirm.title"),
            isPresented: Binding(
                get: { pendingCreateKind != nil },
                set: {
                    if !$0 {
                        pendingCreateKind = nil
                    }
                }
            ),
            titleVisibility: .visible
        ) {
            Button(loc("profile.create_list_confirm.create")) {
                if pendingCreateKind == .moderation {
                    showCreateModerationList = true
                } else {
                    showCreateRegularList = true
                }
                pendingCreateKind = nil
            }
            Button(loc("actions.cancel"), role: .cancel) {
                pendingCreateKind = nil
            }
        }
        .confirmationDialog(
            loc("rel.unfollow_confirm"),
            isPresented: $showUnfollowConfirmation,
            titleVisibility: .visible
        ) {
            Button(loc("rel.unfollow"), role: .destructive) {
                showUnfollowConfirmation = false
                if let account = accountStore.activeAccount,
                   let appPassword = accountStore.appPassword(for: account)
                {
                    runModeration {
                        await viewModel.toggleFollow(
                            account: account,
                            appPassword: appPassword,
                            using: container.liveClient
                        )
                    }
                }
            }
            Button(loc("actions.cancel"), role: .cancel) {
                showUnfollowConfirmation = false
            }
        }
    }

    // MARK: - Content

    /// The account used for data-fetching (preferred search or active).
    private var dataAccount: AppAccount? {
        preferredSearchAccount ?? accountStore.activeAccount
    }

    /// The app password for `dataAccount`.
    private var dataAppPassword: String? {
        dataAccount.flatMap { accountStore.appPassword(for: $0) }
    }

    private func content(account: AppAccount, appPassword: String) -> some View {
        List {
            if let profile = viewModel.profile {
                Section {
                    VStack(alignment: .leading, spacing: 0) {
                        if let bannerURL = profile.bannerURL {
                            profileBanner(url: bannerURL)
                            profileHeaderBody(profile: profile, account: account, appPassword: appPassword)
                                .padding(.horizontal, RulyxSpacing.md)
                                .padding(.top, RulyxSpacing.sm)
                                .padding(.bottom, RulyxSpacing.md)
                        } else {
                            profileHeaderBody(profile: profile, account: account, appPassword: appPassword)
                                .padding(.horizontal, RulyxSpacing.md)
                                .padding(.vertical, RulyxSpacing.md)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: RulyxRadius.card, style: .continuous))
                    .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                Section {
                    metricGrid(profile: profile)

                    Menu {
                        Button {
                            guard let dataAccount, let dataPassword = dataAppPassword else { return }
                            downloadFormat = .csv
                            isExportActive = true
                            showExportSheet = true
                            runExport(.csv, account: dataAccount, appPassword: dataPassword)
                        } label: {
                            Label { Text(loc: "profile.export.csv") } icon: { Image(systemName: "arrow.down.doc") }
                        }
                        Button {
                            guard let dataAccount, let dataPassword = dataAppPassword else { return }
                            downloadFormat = .json
                            isExportActive = true
                            showExportSheet = true
                            runExport(.json, account: dataAccount, appPassword: dataPassword)
                        } label: {
                            Label { Text(loc: "profile.export.json") } icon: { Image(systemName: "arrow.down.doc") }
                        }
                    } label: {
                        HStack {
                            Text(loc: "profile.export.download_posts")
                            Spacer()
                            Image(systemName: "arrow.down.doc")
                                .foregroundStyle(.secondary)
                            Image(systemName: "chevron.right")
                                .flipsForRightToLeftLayoutDirection(true)
                                .appFont(.subheading)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                    Button {
                        if profile.viewerState?.blockedBy == true,
                           preferredSearchAccount?.id == accountStore.activeAccountID
                        {
                            // Only block if the preferred search account is the same as the
                            // active (blocked) viewer. If a different preferred search account
                            // is configured, let the media browser use it to fetch data.
                            blockedAccessType = .media
                        } else {
                            showMediaBrowser = true
                        }
                    } label: {
                        HStack {
                            Text(loc: "profile.stats.media")
                            Spacer()
                            if viewModel.isScanningMedia {
                                ProgressView()
                                    .scaleEffect(0.6)
                            } else if let mediaSummary = mediaStatsSummary {
                                Text(mediaSummary)
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .flipsForRightToLeftLayoutDirection(true)
                                    .appFont(.subheading)
                                    .foregroundStyle(.secondary)
                            } else if !viewModel.isScanningMedia {
                                Text(loc: "profile.media.empty")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    Button {
                        showOwnedLists = true
                    } label: {
                        HStack {
                            Text(loc: "profile.stats.owned_lists")
                            Spacer()
                            if viewModel.isFetchingOwnedLists {
                                ProgressView()
                                    .scaleEffect(0.6)
                            } else if let owned = viewModel.ownedLists {
                                Text("\(owned.count)")
                                    .foregroundStyle(.secondary)
                                Image(systemName: "chevron.right")
                                    .flipsForRightToLeftLayoutDirection(true)
                                    .appFont(.subheading)
                                    .foregroundStyle(.secondary)
                            } else if !viewModel.isLoading {
                                ProgressView()
                                    .scaleEffect(0.6)
                            }
                        }
                    }
                    .buttonStyle(.plain)

                    if let error = viewModel.listError {
                        HStack {
                            Spacer()
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(Color.errorRed)
                                .lineLimit(1)
                        }
                    }
                } header: {
                    Text(loc("profile.stats"))
                        .onTapGesture(count: 2) { showPostBrowser = true }
                }

                if !isOwnProfile {
                    Section {
                        if let viewerState = profile.viewerState {
                            Toggle(isOn: Binding(
                                get: { viewModel.pendingFollowingState ?? viewerState.isFollowing },
                                set: { _ in
                                    runModeration {
                                        await viewModel.toggleFollow(
                                            account: account,
                                            appPassword: appPassword,
                                            using: container.liveClient
                                        )
                                    }
                                }
                            )) {
                                Label {
                                    Text(loc("profile.following"))
                                } icon: {
                                    Image(systemName: "person.badge.plus")
                                        .symbolEffect(.bounce, value: viewerState.isFollowing)
                                }
                            }
                            .disabled(viewModel.isUpdatingModeration)
                            .accessibilityIdentifier("profile-action-follow")

                            Toggle(isOn: Binding(
                                get: { viewModel.pendingBlockState ?? viewerState.isBlocking },
                                set: { _ in
                                    toggleBlockWithUndo(
                                        wasBlocking: viewModel.pendingBlockState ?? viewerState.isBlocking,
                                        account: account,
                                        appPassword: appPassword
                                    )
                                }
                            )) {
                                Label {
                                    Text(loc: "profile.block")
                                } icon: {
                                    Image(systemName: "hand.raised")
                                        .symbolEffect(.bounce, value: viewerState.isBlocking)
                                }
                            }
                            .disabled(viewModel.isUpdatingModeration || viewModel.isBlockedByList)
                            .accessibilityIdentifier("profile-action-block")
                            .accessibilityHint(viewerState.isBlocking ? loc("profile.unblock.hint") : loc("profile.block.hint"))
                            if viewModel.isBlockedByList {
                                let displayText = Self.formattedBlockingList(viewModel.combinedBlockingNames)
                                Text(displayText)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .listRowInsets(EdgeInsets(top: 0, leading: 48, bottom: 0, trailing: 0))
                            }

                            Toggle(isOn: Binding(
                                get: { viewModel.pendingMuteState ?? viewerState.muted },
                                set: { _ in
                                    runModeration {
                                        await viewModel.toggleMute(
                                            account: account,
                                            appPassword: appPassword,
                                            using: container.liveClient
                                        )
                                    }
                                }
                            )) {
                                Label {
                                    Text(loc: "profile.mute")
                                } icon: {
                                    Image(systemName: "speaker.slash")
                                        .symbolEffect(.bounce, value: viewerState.muted)
                                }
                            }
                            .disabled(viewModel.isUpdatingModeration)
                            .accessibilityIdentifier("profile-action-mute")
                            .accessibilityHint(viewerState.muted ? loc("profile.unmute.hint") : loc("profile.mute.hint"))
                        }

                        if let statusMessage = viewModel.statusMessage {
                            Text(statusMessage)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text(loc: "profile.moderation_section")
                    }
                }

                if !isOwnProfile {
                    let moderationMemberships = viewModel.listMemberships.filter { $0.kind == .moderation }
                    let regularMemberships = viewModel.listMemberships.filter { $0.kind == .regular }

                    Section {
                        if viewModel.isFetchingMemberships {
                            ProgressView()
                                .scaleEffect(0.6)
                        } else {
                            ForEach(moderationMemberships) { membership in
                                HStack {
                                    Toggle(isOn: Binding(
                                        get: { viewModel.pendingListMemberStates[membership.listURI] ?? membership.isMember },
                                        set: { _ in
                                            runModeration {
                                                await viewModel.toggleListMembership(
                                                    membership,
                                                    account: account,
                                                    appPassword: appPassword,
                                                    using: container.liveClient
                                                )
                                            }
                                        }
                                    )) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(membership.name)
                                            if let count = membership.memberCount {
                                                Text("(\(count))")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .disabled(viewModel.isUpdatingListMembership)
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text(loc: "profile.on_my_moderation_lists")
                            HelpInfoButton(
                                action: { showModerationListsHelp = true },
                                accessibilityLabel: loc("profile.on_my_moderation_lists")
                            )
                            Spacer()
                            Button {
                                pendingCreateKind = .moderation
                            } label: {
                                Image(systemName: "plus")
                                    .font(.subheadline.weight(.semibold))
                                    .accessibilityLabel(loc("profile.create_moderation_list"))
                            }
                            .disabled(viewModel.isCreatingList)
                        }
                    }

                    Section {
                        if viewModel.isFetchingMemberships {
                            ProgressView()
                                .scaleEffect(0.6)
                        } else {
                            ForEach(regularMemberships) { membership in
                                HStack {
                                    Toggle(isOn: Binding(
                                        get: { viewModel.pendingListMemberStates[membership.listURI] ?? membership.isMember },
                                        set: { _ in
                                            runModeration {
                                                await viewModel.toggleListMembership(
                                                    membership,
                                                    account: account,
                                                    appPassword: appPassword,
                                                    using: container.liveClient
                                                )
                                            }
                                        }
                                    )) {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(membership.name)
                                            if let count = membership.memberCount {
                                                Text("(\(count))")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .disabled(viewModel.isUpdatingListMembership)
                                }
                            }
                        }
                    } header: {
                        HStack {
                            Text(loc: "profile.on_my_lists")
                            HelpInfoButton(
                                action: { showListsHelp = true },
                                accessibilityLabel: loc("profile.on_my_lists")
                            )
                            Spacer()
                            Button {
                                pendingCreateKind = .regular
                            } label: {
                                Image(systemName: "plus")
                                    .font(.subheadline.weight(.semibold))
                                    .accessibilityLabel(loc("profile.create_regular_list"))
                            }
                            .disabled(viewModel.isCreatingList)
                        }
                    }
                }

                if let profileURL = profile.profileURL {
                    Section {
                        Link(destination: profileURL) {
                            Label { Text(loc: "profile.open_bluesky") } icon: { Image(systemName: "arrow.up.right.square") }
                        }
                        .accessibilityHint(loc("profile.open_bluesky.hint"))
                    }
                }

                Section {
                    LabeledContent {
                        HStack(spacing: 4) {
                            Text(profile.handle)
                                .lineLimit(1)
                            Button {
                                UIPasteboard.general.string = profile.handle
                                viewModel.statusMessage = String.localized("profile.status.handle_copied")
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }
                    } label: {
                        Text(loc: "profile.stats.handle")
                    }
                    LabeledContent {
                        HStack(spacing: 4) {
                            Text(profile.did)
                                .lineLimit(1)
                                .font(.caption.monospaced())
                            Button {
                                UIPasteboard.general.string = profile.did
                                viewModel.statusMessage = String.localized("profile.status.did_copied")
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .font(.caption)
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }
                    } label: {
                        Text(loc: "profile.stats.did")
                    }
                    if let createdAt = profile.createdAt {
                        LabeledContent("profile.stats.joined", value: createdAt.formatted(date: .abbreviated, time: .omitted))
                    }
                    if !profile.labels.isEmpty {
                        LabeledContent("profile.stats.labels", value: profile.labels.map(localizedLabel).joined(separator: ", "))
                    }
                } header: {
                    Text(loc: "profile.account_info")
                }

                if !viewModel.handleHistory.isEmpty {
                    Section {
                        ForEach(viewModel.handleHistory) { entry in
                            HStack {
                                Text(entry.handle)
                                    .font(.caption.monospaced())
                                if entry.isCurrent {
                                    Text(loc: "profile.current_badge")
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(.green))
                                }
                                Spacer()
                                Text(entry.date.formatted(date: .abbreviated, time: .omitted))
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } header: {
                        Text(loc: "profile.handle_history")
                    }
                }

                if !isOwnProfile {
                    Section {
                        Button {
                            viewModel.selectedReportReason = .simplifiedDefault
                            reportReasonText = ""
                            viewModel.showReportSheet = true
                        } label: {
                            Label(loc("profile.report"), systemImage: "exclamationmark.shield")
                        }
                        .disabled(viewModel.isReporting)
                        .accessibilityHint(loc("profile.report.hint"))

                        if let list {
                            Label { Text(verbatim: loc("profile.member_of").replacingOccurrences(of: "{list}", with: list.name)) } icon: { Image(systemName: "person.2.badge.gearshape") }
                                .foregroundStyle(.secondary)
                        }

                        let isBlockingThem = profile.viewerState?.isBlocking == true || (profile.viewerState?.blockingByListName.isEmpty == false)
                        let isBlockedByThem = profile.viewerState?.blockedBy == true
                        let shouldDisableDM = isBlockingThem || isBlockedByThem
                        Button {
                            Task {
                                chatStore.setAccount(account, appPassword: appPassword)
                                if let convo = await chatStore.getOrCreateConvo(memberDID: member.actor.did) {
                                    workspaceStore.pendingChatConversation = convo
                                    workspaceStore.selectedTab = .chat
                                    dismiss()
                                }
                            }
                        } label: {
                            Label {
                                Text(loc: "profile.direct_message")
                            } icon: {
                                Image(systemName: "bubble.left.and.bubble.right")
                            }
                        }
                        .disabled(shouldDisableDM)
                        if isBlockingThem {
                            Text(loc: "profile.dm_blocked_notice")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if isBlockedByThem {
                            Text(loc: "profile.dm_blocked_by_notice")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }

                    } header: {
                        Text(loc: "profile.actions_section")
                    }
                }

                if isOwnProfile {
                    Section {
                        // "Blocking" comes from this account's own repo and "Blocked by"
                        // from the Constellation index, so both sides are independent of any
                        // third-party moderation service.
                        // Blocking count
                        HStack {
                            Text(loc: "profile.block_back.blocking")
                            Spacer()
                            if actionsVM?.isFetchingBlocking ?? false {
                                ProgressView().scaleEffect(0.7)
                            } else {
                                Text(BlueskyProfileActionsViewModel.countText(actionsVM?.blockingCount))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        // Blocked by count
                        HStack {
                            Text(loc: "profile.block_back.blocked_by")
                            Spacer()
                            if actionsVM?.isFetchingBlockedBy ?? false {
                                ProgressView().scaleEffect(0.7)
                            } else {
                                Text(BlueskyProfileActionsViewModel.countText(actionsVM?.blockedByCount))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Button {
                            Task { await actionsVM?.fetchBlockPreview() ?? () }
                        } label: {
                            HStack {
                                HStack {
                                    Text(loc: "profile.block_back.unblocked")
                                    Spacer()
                                    if actionsVM?.isFetchingUnblocked ?? false {
                                        ProgressView().scaleEffect(0.7)
                                    } else {
                                        Text(BlueskyProfileActionsViewModel.countText(actionsVM?.unblockedBlockersCount))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                if actionsVM?.blockBackPreviewAvailable ?? false {
                                    Image(systemName: "chevron.right")
                                        .flipsForRightToLeftLayoutDirection(true)
                                        .appFont(.subheading)
                                        .foregroundStyle(Color.skyPrimary.opacity(0.8))
                                }
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!(actionsVM?.blockBackPreviewAvailable ?? false))

                        if actionsVM?.isBlockingBack ?? false, actionsVM?.blockBackTotal ?? 0 > 0 {
                            VStack(spacing: 8) {
                                ProgressView(value: Double(actionsVM?.blockBackCompleted ?? 0), total: Double(actionsVM?.blockBackTotal ?? 0))
                                    .progressViewStyle(.linear)
                                    .tint(actionsVM?.blockBackFailureCount ?? 0 > 0 ? Color.orange : Color.skyPrimary)
                                HStack {
                                    Text(
                                        loc("profile.block_back.progress")
                                            .replacingOccurrences(of: "{completed}", with: "\(actionsVM?.blockBackCompleted ?? 0)")
                                            .replacingOccurrences(of: "{total}", with: "\(actionsVM?.blockBackTotal ?? 0)")
                                    )
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                HStack(spacing: 12) {
                                    Label("\(actionsVM?.blockBackSuccessCount ?? 0)", systemImage: "checkmark.circle.fill")
                                        .font(.caption)
                                        .foregroundStyle(Color.successGreen)
                                    if actionsVM?.blockBackFailureCount ?? 0 > 0 {
                                        Label("\(actionsVM?.blockBackFailureCount ?? 0)", systemImage: "xmark.circle.fill")
                                            .font(.caption)
                                            .foregroundStyle(Color.errorRed)
                                    }
                                    Spacer()
                                }
                                if let handle = actionsVM?.blockBackCurrentHandle {
                                    HStack(spacing: 4) {
                                        ProgressView()
                                            .scaleEffect(0.5)
                                        Text(
                                            loc("profile.block_back.progress.current")
                                                .replacingOccurrences(of: "{handle}", with: handle)
                                        )
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                        Spacer()
                                    }
                                    .transition(.opacity)
                                }
                            }
                            .padding(.vertical, 4)
                            .animation(.default.speed(1.5), value: actionsVM?.blockBackCurrentHandle)
                        } else if actionsVM?.isBlockingBack ?? false {
                            HStack(spacing: 8) {
                                ProgressView()
                                    .scaleEffect(0.7)
                                Text(loc("profile.block_back.preparing"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        } else if actionsVM?.showBlockBackResult ?? false {
                            HStack(spacing: 8) {
                                if actionsVM?.blockBackFailureCount ?? 0 == 0 {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Color.successGreen)
                                } else {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(Color.warningOrange)
                                }
                                Text(actionsVM?.blockBackResultSummary ?? "")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.vertical, 4)
                        } else if let blockedBy = actionsVM?.blockedByCount,
                                  let unblocked = actionsVM?.unblockedBlockersCount
                        {
                            if blockedBy == 0 {
                                Label(loc("profile.block_back.none_blocking"), systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(Color.successGreen)
                            } else if unblocked == 0 {
                                Label(loc("profile.block_back.all_clear"), systemImage: "checkmark.circle.fill")
                                    .foregroundStyle(Color.successGreen)
                            }
                        }

                        if let error = actionsVM?.blockBackError {
                            Text(error)
                                .font(.caption)
                                .foregroundStyle(Color.errorRed)
                        }
                    } header: {
                        HStack(spacing: 6) {
                            Text(loc: "profile.block_back.section")
                            Text(loc: "profile.beta")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.orange, in: RoundedRectangle(cornerRadius: 4))
                        }
                    }
                }

                if isOwnProfile {
                    let moderationSubscriptions = (viewModel.subscribedLists ?? []).filter { $0.kind == .moderation }

                    Section {
                        if viewModel.isFetchingSubscribedLists {
                            HStack {
                                ProgressView()
                                    .scaleEffect(0.7)
                                Text(loc("profile.subscribed_lists.loading"))
                                    .foregroundStyle(.secondary)
                            }
                        } else if moderationSubscriptions.isEmpty {
                            Text(loc("profile.subscribed_lists.empty"))
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(moderationSubscriptions) { sub in
                                NavigationLink {
                                    ListDetailView(
                                        list: BlueskyList(id: sub.listURI, name: sub.name, description: sub.description ?? "", memberCount: sub.memberCount, kind: sub.kind),
                                        onListUpdated: { _ in }
                                    )
                                    .environmentObject(accountStore)
                                    .environmentObject(workspaceStore)
                                } label: {
                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack {
                                            Text(sub.name)
                                                .lineLimit(1)
                                            Spacer()
                                            if let subscribedAt = sub.subscribedAt {
                                                Text(formatDateRelative(dateString: subscribedAt))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        if let desc = sub.description, !desc.isEmpty {
                                            Text(desc)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }
                                        HStack(spacing: 4) {
                                            Text(sub.ownerHandle)
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                            if let count = sub.memberCount {
                                                Text("·")
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                Text(loc("profile.subscribed_lists.member_count").replacingOccurrences(of: "{count}", with: "\(count)"))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                            }
                        }
                    } header: {
                        Text(loc("profile.subscribed_lists"))
                    }

                    ProfileModerationInboxSections(
                        model: moderationInbox,
                        account: account,
                        appPassword: appPassword,
                        client: container.liveClient
                    ) {
                        Task {
                            await moderationInbox.load(account: account, appPassword: appPassword, using: container.liveClient)
                        }
                    }

                    Section {
                        Button {
                            showManagePosts = true
                        } label: {
                            Label {
                                Text(loc("profile.manage_posts.title"))
                            } icon: {
                                Image(systemName: "pencil.and.list.clipboard")
                            }
                        }
                    }
                }
            } else if viewModel.isLoading {
                LoadingPanel(message: loc("profile.loading"))
            }

            if let errorMessage = viewModel.errorMessage {
                ErrorRetryBanner(message: errorMessage) {
                    viewModel.errorMessage = nil
                    startLoadTask {
                        await viewModel.load(
                            did: member.actor.did,
                            account: account,
                            viewerPassword: appPassword,
                            dataAccount: dataAccount ?? account,
                            dataPassword: dataAppPassword ?? appPassword,
                            using: container.liveClient
                        )
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
        .refreshable {
            let wasOwnProfile = isOwnProfile
            await runLoad {
                await viewModel.load(
                    did: member.actor.did,
                    account: account,
                    viewerPassword: appPassword,
                    dataAccount: dataAccount ?? account,
                    dataPassword: dataAppPassword ?? appPassword,
                    using: container.liveClient
                )
            }
            // Fetch block counts in the refreshable's own actor context,
            // not inside runLoad's @Sendable closure (avoids capture issues).
            if wasOwnProfile {
                await actionsVM?.fetchBlockCounts(isOwnProfile: true)
            }
        }
        .task {
            await runLoad {
                await viewModel.loadIfNeeded(
                    did: member.actor.did,
                    viewerAccount: account,
                    viewerPassword: appPassword,
                    dataAccount: dataAccount ?? account,
                    dataPassword: dataAppPassword ?? appPassword,
                    using: container.liveClient
                )
            }
        }
        .task {
            wireActionsVM()
        }
        .onDisappear {
            loadTask?.cancel()
            moderationTask?.cancel()
            exportTask?.cancel()
        }
        .task(id: viewModel.profile?.did) {
            searchAccount = preferredSearchAccount
            if isOwnProfile {
                await moderationInbox.load(account: account, appPassword: appPassword, using: container.liveClient)
            } else {
                moderationInbox.reset()
            }
            // Lazy-init actionsVM with real environment objects.
            // No appPassword needed — both blocklist sources are unauthenticated.
            let vm = actionsVM ?? {
                let v = BlueskyProfileActionsViewModel(
                    profileService: container.profile,
                    blocklistService: container.blocklist,
                    accountStore: accountStore
                )
                actionsVM = v
                return v
            }()
            async let blocks = vm.fetchBlockCounts(isOwnProfile: isOwnProfile)
            if let handle = viewModel.profile?.handle, let did = viewModel.profile?.did {
                async let listedOn = viewModel.fetchListedOnLists(handle: handle, did: did, using: container.liveClient)
                async let listedOnCount = viewModel.fetchListedOnCount(handle: handle, did: did, using: container.liveClient)
                if let acct = searchAccount, let password = accountStore.appPassword(for: acct) {
                    async let owned = viewModel.fetchOwnedLists(did: did, account: acct, appPassword: password, using: container.liveClient)
                    async let subscribed = fetchSubscribedListsIfOwn(account: acct, appPassword: password, targetDID: did)

                    _ = await (blocks, listedOn, listedOnCount, owned, subscribed)
                } else {
                    _ = await (blocks, listedOn, listedOnCount)
                }
            } else {
                await blocks
            }
        }
        .alert(Text(loc: "profile.block_back.confirm.first.title"), isPresented: $showBlockBackConfirm1) {
            Button(loc("actions.cancel"), role: .cancel) {}
            Button(loc("profile.block_back.action")) {
                showBlockBackConfirm2 = true
            }
        } message: {
            if let count = actionsVM?.unblockedBlockersCount {
                Text(loc("profile.block_back.confirm.first.message").replacingOccurrences(of: "{count}", with: "\(count)"))
            }
        }
        .alert(Text(loc: "profile.block_back.confirm.second.title"), isPresented: $showBlockBackConfirm2) {
            Button(loc("actions.cancel"), role: .cancel) {}
            Button(loc("profile.block_back.action"), role: .destructive) {
                Task {
                    let actors = actionsVM?.blockPreviewActors ?? []
                    await actionsVM?.blockBack(actors: actors)
                }
            }
        } message: {
            if let count = actionsVM?.unblockedBlockersCount {
                Text(loc("profile.block_back.confirm.second.message").replacingOccurrences(of: "{count}", with: "\(count)"))
            }
        }
        .sheet(isPresented: Binding(
            get: { actionsVM?.showBlockBackPreview ?? false },
            set: {
                if actionsVM != nil {
                    actionsVM!.showBlockBackPreview = $0
                }
            }
        )) {
            blockBackPreviewSheet
        }
    }

    // MARK: - Block back

    private var blockBackPreviewSheet: some View {
        NavigationStack {
            blockBackPreviewContent
        }
    }

    @ViewBuilder
    private var blockBackPreviewContent: some View {
        if actionsVM?.isFetchingBlockPreview ?? false {
            List {
                VStack(spacing: 16) {
                    Spacer()
                    ProgressView()
                        .scaleEffect(1.5)
                    Text(loc("profile.block_back.preview.loading"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Spacer()
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .listStyle(.insetGrouped)
            .navigationTitle(loc("profile.block_back.preview.title"))
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
        } else if (actionsVM?.blockPreviewActors ?? []).isEmpty {
            List {
                Text(loc("profile.block_back.preview.empty"))
                    .foregroundStyle(.secondary)
            }
            .listStyle(.insetGrouped)
            .navigationTitle(loc("profile.block_back.preview.title"))
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
        } else {
            blockBackPreviewList
        }
    }

    private var blockBackPreviewList: some View {
        List {
            Section {
                ForEach(actionsVM?.blockPreviewActors ?? []) { actor in
                    blockBackPreviewRow(actor: actor)
                }
            } header: {
                Text(
                    loc("profile.block_back.preview.count")
                        .replacingOccurrences(of: "{count}", with: "\\((actionsVM?.blockPreviewActors ?? []).count)")
                )
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(loc("profile.block_back.preview.title"))
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ToolbarCloseButton()
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(loc("profile.block_back.action")) {
                    if actionsVM != nil {
                        actionsVM!.showBlockBackPreview = false
                    }
                    // Re-fetch count so the confirmation shows the current state
                    Task { await actionsVM?.fetchBlockCounts(isOwnProfile: isOwnProfile) }
                    showBlockBackConfirm1 = true
                }
                .disabled((actionsVM?.blockPreviewActors ?? []).isEmpty)
            }
        }
    }

    private func blockBackPreviewRow(actor: BlueskyActor) -> some View {
        HStack(spacing: 10) {
            if let avatarURL = actor.avatarURL {
                AsyncImage(url: avatarURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Circle().fill(Color.skyPrimary.opacity(0.16))
                }
                .frame(width: 36, height: 36)
                .clipShape(Circle())
            } else {
                Circle()
                    .fill(Color.skyPrimary.opacity(0.16))
                    .frame(width: 36, height: 36)
                    .overlay {
                        Text(actor.title.prefix(1).uppercased())
                            .font(.headline)
                            .foregroundStyle(Color.skyPrimary)
                    }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(actor.title)
                    .appFont(.body)
                    .lineLimit(1)
                Text("@\(actor.handle)")
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Label(loc("profile.block_back.preview.blocks_me"), systemImage: "hand.raised.slash.fill")
                    .font(.caption2)
                    .foregroundStyle(Color.errorRed)
                Label(loc("profile.block_back.preview.not_blocked"), systemImage: "hand.raised.slash")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Helpers

    private func wireActionsVM() {
        actionsVM?.reconfigure(
            profileService: container.profile,
            blocklistService: container.blocklist,
            accountStore: accountStore
        )
    }

    private func makeProfileSupportDraft(for profile: BlueskyProfile?) -> SupportEmailDraft {
        let reason = viewModel.selectedReportReason.localizedTitle
        let handle = profile?.handle ?? member.actor.handle
        let profileURL = profile?.profileURL?.absoluteString ?? "https://bsky.app/profile/\(member.actor.handle)"
        return SupportEmailDraft(
            subject: "Bluesky Account Report — \(handle)",
            body: SupportEmailDraft.htmlBody(
                intro: "I am reporting the following Bluesky account for review.",
                fields: [
                    ("Handle", "@\(handle)"),
                    ("Display Name", profile?.title ?? member.actor.displayName ?? member.actor.handle),
                    ("DID", profile?.did ?? member.actor.did),
                    ("Profile URL", profileURL),
                    ("Reason", reason),
                    ("Additional Details", reportReasonText.nilIfBlank ?? "—"),
                ],
                footer: "Evidence screenshot attached below if provided."
            )
        )
    }

    private func profileBanner(url: URL) -> some View {
        Color.clear
            .frame(maxWidth: .infinity)
            .frame(height: 96)
            .overlay(
                AsyncImage(url: url) { phase in
                    switch phase {
                    case let .success(image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure:
                        Rectangle()
                            .fill(Color(.systemGray5))
                    case .empty:
                        Rectangle()
                            .fill(Color(.systemGray5))
                            .overlay {
                                ProgressView()
                                    .tint(.secondary)
                            }
                    @unknown default:
                        Rectangle()
                            .fill(Color(.systemGray5))
                    }
                }
            )
            .clipped()
    }

    private func profileAvatar(for profile: BlueskyProfile) -> some View {
        Button {
            isShowingAvatarPreview = true
        } label: {
            if let avatarURL = profile.avatarURL {
                ThumbnailImageView(url: avatarURL, maxPixelSize: 96) {
                    avatarPlaceholder(for: profile)
                }
                .scaledToFill()
                .frame(width: 40, height: 40)
                .clipShape(Circle())
                .overlay {
                    Circle()
                        .stroke(Color.white.opacity(0.2), lineWidth: 1)
                }
            } else {
                avatarPlaceholder(for: profile)
            }
        }
    }

    private func avatarPlaceholder(for profile: BlueskyProfile) -> some View {
        Circle()
            .fill(Color.skyPrimary.opacity(0.16))
            .frame(width: 40, height: 40)
            .overlay {
                Text(profile.title.prefix(1).uppercased())
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.skyPrimary)
            }
    }

    /// Compact header card body: avatar (40 pt) + name/handle + inline actions, bio and
    /// relationship state badges. Shared by the banner and no-banner layouts.
    private func profileHeaderBody(profile: BlueskyProfile, account: AppAccount, appPassword: String) -> some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.sm) {
            HStack(alignment: .center, spacing: RulyxSpacing.sm + 2) {
                profileAvatar(for: profile)

                VStack(alignment: .leading, spacing: 1) {
                    Text(profile.title)
                        .font(.headline)
                        .lineLimit(1)
                    Text("@\(profile.handle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: RulyxSpacing.xs)

                headerActions(profile: profile, account: account, appPassword: appPassword)
            }

            if let description = profile.description, !description.isEmpty {
                Text(postAttributedString(from: description))
                    .appFont(.body)
                    .environment(\.openURL, OpenURLAction { url in
                        if url.scheme == "mention" {
                            return .handled
                        }
                        return .systemAction
                    })
            }

            if !isOwnProfile, let state = profile.viewerState {
                relationshipBadges(state: state, blockingListNames: viewModel.combinedBlockingNames)
            }
        }
    }

    /// Inline primary/secondary actions in the header: Edit for the own profile, compact
    /// follow/block/mute buttons for other profiles (same handlers as the moderation section).
    @ViewBuilder
    private func headerActions(profile: BlueskyProfile, account: AppAccount, appPassword: String) -> some View {
        if isOwnProfile {
            Button {
                showProfileEditor = true
            } label: {
                Label(loc("profile.edit.title"), systemImage: "pencil")
                    .font(.caption.weight(.semibold))
            }
            .buttonStyle(.rulyxSecondary)
            .controlSize(.small)
        } else if let state = profile.viewerState {
            HStack(spacing: RulyxSpacing.xs) {
                let isFollowing = viewModel.pendingFollowingState ?? state.isFollowing
                let isBlocking = viewModel.pendingBlockState ?? state.isBlocking
                let isMuted = viewModel.pendingMuteState ?? state.muted

                compactHeaderAction(
                    systemImage: "person.badge.plus",
                    label: loc("profile.following"),
                    hint: isFollowing ? loc("rel.unfollow.hint") : nil,
                    tint: .skyPrimary,
                    isActive: isFollowing,
                    isDisabled: viewModel.isUpdatingModeration,
                    identifier: "profile-header-follow"
                ) {
                    runModeration {
                        await viewModel.toggleFollow(
                            account: account,
                            appPassword: appPassword,
                            using: container.liveClient
                        )
                    }
                }

                compactHeaderAction(
                    systemImage: "hand.raised",
                    label: loc("profile.block"),
                    hint: isBlocking ? loc("profile.unblock.hint") : loc("profile.block.hint"),
                    tint: .errorRed,
                    isActive: isBlocking,
                    isDisabled: viewModel.isUpdatingModeration || viewModel.isBlockedByList,
                    identifier: "profile-header-block"
                ) {
                    toggleBlockWithUndo(
                        wasBlocking: isBlocking,
                        account: account,
                        appPassword: appPassword
                    )
                }

                compactHeaderAction(
                    systemImage: "speaker.slash",
                    label: loc("profile.mute"),
                    hint: isMuted ? loc("profile.unmute.hint") : loc("profile.mute.hint"),
                    tint: .warningOrange,
                    isActive: isMuted,
                    isDisabled: viewModel.isUpdatingModeration,
                    identifier: "profile-header-mute"
                ) {
                    runModeration {
                        await viewModel.toggleMute(
                            account: account,
                            appPassword: appPassword,
                            using: container.liveClient
                        )
                    }
                }
            }
        }
    }

    /// Compact icon action (44 pt hit target, 34 pt visual) used by the profile header actions.
    private func compactHeaderAction(
        systemImage: String,
        label: String,
        hint: String?,
        tint: Color,
        isActive: Bool,
        isDisabled: Bool,
        identifier: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.caption.weight(.semibold))
                .foregroundStyle(isActive ? Color.white : tint)
                .frame(width: 34, height: 34)
                .background(
                    isActive ? tint : tint.opacity(0.12),
                    in: RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                        .strokeBorder(tint.opacity(isActive ? 0 : 0.28), lineWidth: 1)
                )
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(isDisabled)
        .accessibilityLabel(label)
        .accessibilityHint(hint ?? "")
        .accessibilityAddTraits(isActive ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

    /// Four-cell metric strip (followers · following · posts · lists). Followers/following open
    /// the relationships view, posts opens the post browser, lists opens the listed-on sheet.
    @ViewBuilder
    private func metricGrid(profile: BlueskyProfile) -> some View {
        let columns = [
            GridItem(.flexible(), spacing: 0),
            GridItem(.flexible(), spacing: 0),
        ]
        LazyVGrid(columns: columns, spacing: 0) {
            NavigationLink {
                RelationshipsView(
                    mode: .followers,
                    initialCount: profile.followersCount,
                    profileDID: profile.did,
                    profileHandle: profile.handle
                )
            } label: {
                ProfileMetricCell(
                    label: loc("profile.stats.followers"),
                    value: statText(profile.followersCount),
                    showBottomDivider: true,
                    showTrailingDivider: true
                )
            }
            .buttonStyle(.plain)

            NavigationLink {
                RelationshipsView(
                    mode: .following,
                    initialCount: profile.followsCount,
                    profileDID: profile.did,
                    profileHandle: profile.handle
                )
            } label: {
                ProfileMetricCell(
                    label: loc("profile.stats.following"),
                    value: statText(profile.followsCount),
                    showBottomDivider: true
                )
            }
            .buttonStyle(.plain)

            Button {
                showPostBrowser = true
            } label: {
                ProfileMetricCell(
                    label: loc("profile.stats.posts"),
                    value: statText(profile.postsCount),
                    showTrailingDivider: true
                )
            }
            .buttonStyle(.plain)

            Button {
                showListedOnLists = true
            } label: {
                ProfileMetricCell(
                    label: loc("profile.stats.lists"),
                    value: listedOnMetricValue,
                    isLoading: listedOnMetricLoading,
                    progress: listedOnMetricProgress
                )
            }
            .buttonStyle(.plain)
        }
        .listRowInsets(EdgeInsets())
    }

    /// Displayed value of the "lists" metric (index total first, then the resolved entries).
    private var listedOnMetricValue: String? {
        if let count = viewModel.listedOnCount {
            return "\(count)"
        }
        if !viewModel.listedOnLists.isEmpty {
            return "\(viewModel.listedOnLists.count)"
        }
        return nil
    }

    /// Spinner while the first list count/membership answer is still outstanding.
    private var listedOnMetricLoading: Bool {
        guard listedOnMetricValue == nil else { return false }
        return viewModel.isFetchingLists || viewModel.isFetchingListsCount
            || (viewModel.listError == nil && !viewModel.isLoading)
    }

    /// Inline progress of the per-owner metadata walk once the index count is known.
    private var listedOnMetricProgress: ListedOnProgress? {
        guard viewModel.listedOnCount != nil, viewModel.isFetchingLists else { return nil }
        return viewModel.listedOnProgress
    }

    private func statText(_ value: Int?) -> String {
        if let value {
            return "\(value)"
        }

        return "-"
    }

    private var isOwnProfile: Bool {
        guard let profile = viewModel.profile,
              let activeAccount = accountStore.activeAccount else { return false }
        if let activeDID = activeAccount.did, activeDID == profile.did {
            return true
        }
        return activeAccount.handle.lowercased() == profile.handle.lowercased()
    }

    private func fetchSubscribedListsIfOwn(account: AppAccount, appPassword: String, targetDID: String? = nil) async {
        await viewModel.fetchSubscribedLists(account: account, appPassword: appPassword, using: container.liveClient, targetDID: targetDID)
    }

    @ViewBuilder
    private func relationshipBadges(state: BlueskyViewerState, blockingListNames: [String]) -> some View {
        let badges = Self.computeBadges(state: state, blockingListNames: blockingListNames)
        if !badges.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(badges.indices, id: \.self) { index in
                    let badge = badges[index]
                    if badge.icon == "list.bullet" {
                        Button {
                            showBlockingListsPanel = true
                        } label: {
                            badgeContent(label: badge.label, icon: badge.icon, color: badge.color)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(badge.label)
                        .accessibilityAddTraits(.isButton)
                    } else {
                        badgeContent(label: badge.label, icon: badge.icon, color: badge.color)
                    }
                }
            }
        }
    }

    private func badgeContent(label: String, icon: String, color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.caption2)
            Text(label)
                .appFont(.caption)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(color)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(color.opacity(0.12), in: Capsule())
    }

    private static func computeBadges(state: BlueskyViewerState, blockingListNames: [String]) -> [(label: String, icon: String, color: Color)] {
        var badges: [(label: String, icon: String, color: Color)] = []
        if state.followsYou {
            badges.append((loc("profile.badge.follows_me"), "person.crop.circle.badge.checkmark", .green))
        }
        if state.blockedBy {
            badges.append((loc("profile.badge.blocks_me"), "hand.raised.slash.fill", .red))
        }
        if state.isFollowing {
            badges.append((loc("profile.badge.following"), "heart.fill", .blue))
        }
        if !blockingListNames.isEmpty {
            let count = blockingListNames.count
            let label = loc("profile.badge.blocking_by_my_lists").replacingOccurrences(of: "{n}", with: "\(count)")
            badges.append((label, "list.bullet", .orange))
        }
        if state.isBlocking {
            badges.append((loc("profile.badge.blocking"), "hand.raised.fill", .orange))
        }
        return badges
    }

    private static func formattedBlockingList(_ names: [String]) -> String {
        guard !names.isEmpty else { return "" }
        return loc("profile.block.by_list_notice").replacingOccurrences(of: "{list}", with: names.joined(separator: ", "))
    }

    private func statusChip(title: String, tint: Color, emphasized: Bool) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(emphasized ? tint : Color.secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .glassTintedBackground(
                tint: emphasized ? tint : Color.secondary,
                in: Capsule(),
                opaqueFallback: (emphasized ? tint : Color.secondary).opacity(0.12)
            )
    }

    private func runModeration(_ operation: @escaping @Sendable () async -> Void) {
        moderationTask?.cancel()
        moderationTask = Task {
            await operation()
        }
    }

    /// Toggles the block state and, on success, posts an undo snackbar that runs the
    /// inverse action, gives haptic feedback, and records the action in the audit log.
    private func toggleBlockWithUndo(wasBlocking: Bool, account: AppAccount, appPassword: String) {
        moderationTask?.cancel()
        moderationTask = Task { @MainActor [viewModel, container, workspaceStore, member] in
            await viewModel.toggleBlock(
                account: account,
                appPassword: appPassword,
                using: container.liveClient
            )

            // `pendingBlockState` only equals the expected new state when the call succeeded;
            // on failure the view model restores the previous state.
            let expectedState = !wasBlocking
            guard viewModel.pendingBlockState == expectedState else {
                AppHaptics.error()
                return
            }

            if wasBlocking {
                AppHaptics.success()
            } else {
                AppHaptics.warning()
            }

            let handle = viewModel.profile?.handle ?? member.actor.handle
            let messageKey = wasBlocking ? "undo.unblocked" : "undo.blocked"
            let message = loc(messageKey).replacingOccurrences(of: "{handle}", with: handle)

            UndoBarCenter.shared.show(message: message) {
                Task { @MainActor [viewModel, container, workspaceStore] in
                    await viewModel.toggleBlock(
                        account: account,
                        appPassword: appPassword,
                        using: container.liveClient
                    )
                    guard viewModel.pendingBlockState == wasBlocking else {
                        AppHaptics.error()
                        return
                    }
                    workspaceStore.recordOperation(
                        ModerationOperationLogEntry(
                            title: loc(wasBlocking ? "undo.audit.unblock" : "undo.audit.block"),
                            summary: loc("undo.audit.summary").replacingOccurrences(of: "{handle}", with: handle),
                            succeededHandles: [handle],
                            failedHandles: []
                        )
                    )
                }
            }

            workspaceStore.recordOperation(
                ModerationOperationLogEntry(
                    title: loc(wasBlocking ? "undo.audit.unblock" : "undo.audit.block"),
                    summary: loc("undo.audit.summary").replacingOccurrences(of: "{handle}", with: handle),
                    succeededHandles: [handle],
                    failedHandles: []
                )
            )
        }
    }

    private func runExport(_ format: ExportFileFormat, account: AppAccount, appPassword: String) {
        exportTask?.cancel()
        exportTask = Task {
            defer { isExportActive = false }
            if let url = await viewModel.exportPosts(as: format, account: account, appPassword: appPassword, using: container.liveClient) {
                try? await Task.sleep(for: .milliseconds(600))
                shareFileURL = url
                showExportSheet = false
            }
        }
    }

    private func runLoad(
        operation: @escaping @Sendable () async -> Void
    ) async {
        let task = startLoadTask(operation: operation)
        await task.value
    }

    @discardableResult
    private func startLoadTask(
        operation: @escaping @Sendable () async -> Void
    ) -> Task<Void, Never> {
        loadTask?.cancel()
        let task = Task {
            await operation()
        }
        loadTask = task
        return task
    }

    private func formatDateRelative(dateString: Date) -> String {
        let daysSince = Calendar.current.dateComponents([.day], from: dateString, to: Date()).day ?? 0
        if daysSince < 28 {
            let relativeFormatter = RelativeDateTimeFormatter()
            relativeFormatter.unitsStyle = .short
            relativeFormatter.locale = Locale(identifier: LocalizationManager.shared.currentLanguage)
            return relativeFormatter.localizedString(for: dateString, relativeTo: Date())
        }
        return dateString.formatted(date: .numeric, time: .omitted)
    }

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
}

private struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}

/// One cell of the profile metric strip: caption label + chevron, large rounded monospaced
/// number, optional inline progress accessory (for the still-running "lists" lookup) and
/// hairline dividers that draw the 2×2 grid.
private struct ProfileMetricCell<Accessory: View>: View {
    let label: String
    let value: String?
    var isLoading: Bool = false
    var showBottomDivider: Bool = false
    var showTrailingDivider: Bool = false
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xxs) {
            HStack(spacing: RulyxSpacing.xxs) {
                Text(label)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption2.weight(.bold))
                    .flipsForRightToLeftLayoutDirection(true)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            if isLoading {
                ProgressView()
                    .controlSize(.small)
                    .frame(height: 30)
                    .accessibilityLabel(loc("state.loading"))
            } else {
                HStack(spacing: RulyxSpacing.xs) {
                    Text(value ?? "–")
                        .font(.system(size: 22, weight: .heavy, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    accessory()
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(label): \(value ?? "–")")
            }
        }
        .padding(.horizontal, RulyxSpacing.md + 2)
        .padding(.vertical, RulyxSpacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .bottom) {
            if showBottomDivider {
                Rectangle().fill(Color.rulyxSeparator).frame(height: 1)
            }
        }
        .overlay(alignment: .trailing) {
            if showTrailingDivider {
                Rectangle().fill(Color.rulyxSeparator).frame(width: 1)
            }
        }
    }
}

private extension ProfileMetricCell where Accessory == EmptyView {
    init(
        label: String,
        value: String?,
        isLoading: Bool = false,
        showBottomDivider: Bool = false,
        showTrailingDivider: Bool = false
    ) {
        self.init(
            label: label,
            value: value,
            isLoading: isLoading,
            showBottomDivider: showBottomDivider,
            showTrailingDivider: showTrailingDivider
        ) {
            EmptyView()
        }
    }
}

/// Convenience initializer for the lists cell that carries the inline lookup progress.
private extension ProfileMetricCell where Accessory == ListedOnProgressIndicator? {
    init(
        label: String,
        value: String?,
        isLoading: Bool,
        progress: ListedOnProgress?,
        showBottomDivider: Bool = false,
        showTrailingDivider: Bool = false
    ) {
        self.init(
            label: label,
            value: value,
            isLoading: isLoading,
            showBottomDivider: showBottomDivider,
            showTrailingDivider: showTrailingDivider
        ) {
            if let progress {
                ListedOnProgressIndicator(progress: progress)
            }
        }
    }
}

#Preview {
    NavigationStack {
        BlueskyProfileView(
            member: BlueskyListMember(
                recordURI: "at://did:plc:preview/app.bsky.graph.listitem/1",
                actor: BlueskyActor(did: "did:plc:1", handle: "alice.bsky.social", displayName: "Alice Chen")
            ),
            list: BlueskyList(
                id: "at://did:plc:preview/app.bsky.graph.list/123",
                name: "Trusted Sources",
                description: "Accounts curated for signal over noise.",
                memberCount: 67,
                kind: .regular
            )
        )
    }
    .environmentObject(AccountStore(preview: true))
    .environmentObject(PreviewBlueskyClient())
}
