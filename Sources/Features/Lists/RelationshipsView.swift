import Observation
import SwiftUI
import UniformTypeIdentifiers

// MARK: - RelationshipMode

/// The type of relationship list to display.
enum RelationshipMode: String, CaseIterable {
    case followers
    case following
    case blocking
    case blockedBy

    /// User-facing title for this relationship mode.
    var title: String {
        switch self {
        case .followers: "My followers"
        case .following: "My followings"
        case .blocking: "Blocking"
        case .blockedBy: "Blocked by"
        }
    }

    /// Returns the title with a count suffix.
    func titled(_ count: Int) -> String {
        "\(title) (\(count))"
    }
}

// MARK: - RelationshipFilter

/// Client-side filter chips that narrow the visible relationship rows. Combined with the
/// search query; "Blocked me" is only offered when at least one loaded actor blocks the viewer.
private enum RelationshipFilter: String, CaseIterable, Hashable {
    case all
    case followsYou
    case notFollowing
    case blockedMe
    case newAccounts

    var locKey: String {
        switch self {
        case .all: "rel.filter.all"
        case .followsYou: "rel.filter.follows_you"
        case .notFollowing: "rel.filter.not_following"
        case .blockedMe: "rel.filter.blocked_me"
        case .newAccounts: "rel.filter.new"
        }
    }
}

// MARK: - RelationshipsView

/// Displays a list of actors for a given relationship (followers, following,
/// blocking, blocked by) with search, export, block, and add-to-list actions.
struct RelationshipsView: View {
    let mode: RelationshipMode
    let initialCount: Int?
    var onCountUpdate: ((RelationshipMode, Int) -> Void)?
    var profileDID: String?
    var profileHandle: String?
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @EnvironmentObject private var internalListStore: InternalListStore
    @AppStorage("debugMode") private var debugMode = false
    @AppStorage("showDangerousOperations") private var showDangerousOperations = false
    @AppStorage("showActorDescriptions") private var showActorDescriptions = false
    @AppStorage("showActorStats") private var showActorStats = false
    @AppStorage("confirmBlocks") private var confirmBlocks = true
    @State private var actors: [BlueskyActor] = []
    @State private var isLoading = true
    @State private var isRefreshing = false
    @State private var searchQuery = ""
    /// Top-most row identity, kept so a refetch after a batch action does not scroll the list
    /// back to the top.
    @State private var scrollPositionID: String?
    @State private var errorMessage: String?
    @State private var statusMessage: String?
    @State private var profileStats: [String: (followers: Int, following: Int, posts: Int, description: String)] = [:]
    @State private var isLoadingStats = false
    @State private var filterNoPosts = false
    @State private var showBlockNoPostsConfirm = false
    @State private var blockNoPostsCount = 0
    @State private var selectedActorForList: BlueskyActor?
    @State private var isShowingListPicker = false
    @State private var isShowingBlockConfirm = false
    @State private var actorToBlock: BlueskyActor?
    @State private var shareFileURL: URL?
    @State private var isExporting = false
    @State private var exportProgressMessage: String?
    @State private var exportProgressFraction: Double?
    @State private var sourceTotal: Int?
    @State private var availableTargetLists: [BlueskyList] = []
    @State private var batchOperationConfig: BatchOperationConfig?
    @State private var listsLoaded = false
    @State private var isShowingJSONImportPicker = false
    @State private var importedJSONTargets: [PendingLikerTarget] = []
    @State private var isChoosingJSONImportList = false
    @State private var jsonImportError: String?

    // MARK: - Multi-Select, Filter, and Cached-Data State

    /// True while the multi-select mode is active (bottom action bar shown, row taps toggle).
    @State private var isSelecting = false
    /// DIDs of the currently selected actors while in multi-select mode.
    @State private var selectedDIDs: Set<String> = []
    /// Active relationship filter chip.
    @State private var activeFilter: RelationshipFilter = .all
    @State private var showBulkBlockConfirm = false
    @State private var showBulkUnblockConfirm = false
    @State private var showBulkAddToListDialog = false
    @State private var isBulkProcessing = false
    @State private var bulkProcessedCount = 0
    @State private var bulkTotalCount = 0
    /// True while actors come from the on-disk cache and the fresh fetch has not completed yet.
    @State private var isShowingCachedData = false

    /// DID → block record URI for unblocking (Blocking mode). Only populated when mode == .blocking.
    @State private var blockRecordURIs: [String: String] = [:]

    /// Actor selected for profile navigation (single tap).
    @State private var selectedActor: BlueskyActor?

    // MARK: - Optimistic Follow State (double-tap)

    /// DIDs for which the user has double-tapped to follow (optimistic).
    @State private var pendingFollowActions: Set<String> = []
    /// DIDs for which the user has double-tapped to unfollow (optimistic).
    @State private var pendingUnfollowActions: Set<String> = []
    /// Follow record URIs captured from successful follow calls (needed for unfollow before next API reload).
    @State private var optimisticFollowRecordURIs: [String: String] = [:]

    /// Block-all-back state — uses shared VM
    @State private var actionsVM: BlueskyProfileActionsViewModel?

    private func wireActionsVM() {
        let vm = actionsVM ?? {
            let v = BlueskyProfileActionsViewModel(
                profileService: container.profile,
                blocklistService: container.blocklist,
                accountStore: accountStore
            )
            v.resultDisplayDuration = 0 // fast transition in list view
            actionsVM = v
            return v
        }()
        // Ensure dependencies are current (safe to call if already wired)
        vm.reconfigure(
            profileService: container.profile,
            blocklistService: container.blocklist,
            accountStore: accountStore
        )
    }

    @State private var showBlockBackConfirm1 = false
    @State private var showBlockBackConfirm2 = false
    @State private var showBlockBackAllClear = false

    /// Filters actors by handle or display name matching the search query,
    /// and optionally by no-posts filter for following mode.
    private var filteredActors: [BlueskyActor] {
        let trimmed = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var result = actors
        if !trimmed.isEmpty {
            result = result.filter {
                $0.handle.lowercased().contains(trimmed) ||
                    ($0.displayName?.lowercased().contains(trimmed) ?? false)
            }
        }
        if mode == .following, filterNoPosts {
            result = result.filter { actor in
                guard let stats = profileStats[actor.did] else { return false }
                return stats.posts == 0
            }
        }
        if activeFilter != .all {
            result = result.filter { matchesFilter($0, filter: activeFilter) }
        }
        return result
    }

    /// Whether an actor matches the given filter chip.
    private func matchesFilter(_ actor: BlueskyActor, filter: RelationshipFilter) -> Bool {
        switch filter {
        case .all:
            return true
        case .followsYou:
            return actor.viewerState?.followsYou == true
        case .notFollowing:
            return actor.viewerState?.isFollowing != true
        case .blockedMe:
            return actor.viewerState?.blockedBy == true
        case .newAccounts:
            guard let createdAt = actor.createdAt else { return false }
            return createdAt >= Date().addingTimeInterval(-7 * 86400)
        }
    }

    /// Filter chips offered for the current mode: "Blocked me" only appears where it can
    /// actually match (viewer-blocked actors outside the blocked-by view).
    private var availableFilters: [RelationshipFilter] {
        RelationshipFilter.allCases.filter { filter in
            guard filter == .blockedMe else { return true }
            return mode != .blockedBy && actors.contains { $0.viewerState?.blockedBy == true }
        }
    }

    /// Localized title for the current mode, optionally including a profile handle.
    private var modeLocalized: String {
        if let handle = profileHandle {
            switch mode {
            case .followers: return String.localized("rel.mode.followers_of", replacements: ["handle": handle])
            case .following: return String.localized("rel.mode.following_of", replacements: ["handle": handle])
            case .blocking: return String.localized("rel.mode.blocking")
            case .blockedBy: return String.localized("rel.mode.blocked_by")
            }
        }
        switch mode {
        case .followers: return String.localized("rel.mode.followers")
        case .following: return String.localized("rel.mode.following")
        case .blocking: return String.localized("rel.mode.blocking")
        case .blockedBy: return String.localized("rel.mode.blocked_by")
        }
    }

    /// Short, correctly capitalised search prompt per mode. Never derived from the lowercased
    /// list title — German nouns ("Follower", "Gefolgte") must keep their capitals.
    private var searchPlaceholder: String {
        switch mode {
        case .followers: loc("rel.search_placeholder.followers")
        case .following: loc("rel.search_placeholder.following")
        case .blocking: loc("rel.search_placeholder.blocking")
        case .blockedBy: loc("rel.search_placeholder.blocked_by")
        }
    }

    // MARK: - Body

    var body: some View {
        Group {
            if isLoading {
                ProgressView(String.localized("rel.loading", replacements: ["mode": modeLocalized.lowercased()]))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let errorMessage {
                ErrorRetryBanner(message: errorMessage) {
                    Task { await load() }
                }
            } else {
                List {
                    if filteredActors.isEmpty, !isLoading {
                        ContentUnavailableView {
                            Label(modeLocalized, systemImage: "person.3")
                        } description: {
                            Text(searchQuery.isEmpty ? String.localized("rel.no_accounts") : String.localized("rel.no_matches"))
                        }
                    } else {
                        ForEach(Array(filteredActors.enumerated()), id: \.element.id) { index, actor in
                            HStack(spacing: 10) {
                                if isSelecting {
                                    Image(systemName: selectedDIDs.contains(actor.did) ? "checkmark.circle.fill" : "circle")
                                        .font(.title3)
                                        .foregroundStyle(selectedDIDs.contains(actor.did) ? Color.skyPrimary : Color.secondary.opacity(0.45))
                                        .accessibilityHidden(true)
                                }
                                actorRowLabel(actor: actor, index: index)
                            }
                            .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                            .alignmentGuide(.listRowSeparatorLeading) { _ in 56 }
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) {
                                guard !isSelecting else { return }
                                Task { await toggleFollow(actor: actor) }
                            }
                            .onTapGesture(count: 1) {
                                if isSelecting {
                                    toggleSelection(actor)
                                } else {
                                    selectedActor = actor
                                }
                            }
                            .accessibilityAddTraits(isSelecting && selectedDIDs.contains(actor.did) ? .isSelected : [])
                            // Identifier inside the scroll transition — see ListRowView: the
                            // other order crashed in SwiftUI's modifier copy.
                            .accessibilityIdentifier("relationship-row-\(actor.did)")
                            .appScrollTransition()
                            .appHoverLift()
                            .contextMenu {
                                if !isSelecting {
                                    if mode == .followers || mode == .following {
                                        Button {
                                            Task { await toggleFollow(actor: actor) }
                                        } label: {
                                            if effectiveViewerState(for: actor)?.isFollowing == true {
                                                Label(loc("rel.unfollow"), systemImage: "person.fill.xmark")
                                            } else {
                                                Label(loc("rel.follow"), systemImage: "person.fill.badge.plus")
                                            }
                                        }
                                    }

                                    Button(role: .destructive) {
                                        actorToBlock = actor
                                        if confirmBlocks {
                                            isShowingBlockConfirm = true
                                        } else {
                                            performBlock(actor)
                                        }
                                    } label: {
                                        Label(loc("rel.block"), systemImage: "hand.raised.fill")
                                    }
                                    .accessibilityHint(loc: "rel.block.hint")

                                    Button {
                                        selectedActorForList = actor
                                        isShowingListPicker = true
                                    } label: {
                                        Label(loc("rel.add_to_list"), systemImage: "list.bullet")
                                    }
                                    .accessibilityHint(loc: "rel.add_to_list.hint")
                                }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                if !isSelecting {
                                    if mode == .blocking {
                                        Button {
                                            performUnblock(actor)
                                        } label: {
                                            Label(loc("rel.unblock"), systemImage: "lock.open.fill")
                                        }
                                        .tint(.orange)
                                        .accessibilityHint(loc: "rel.unblock.hint")
                                    } else {
                                        Button(role: .destructive) {
                                            actorToBlock = actor
                                            if confirmBlocks {
                                                isShowingBlockConfirm = true
                                            } else {
                                                performBlock(actor)
                                            }
                                        } label: {
                                            Label(loc("rel.block"), systemImage: "hand.raised.fill")
                                        }
                                        .accessibilityHint(loc: "rel.block_swipe.hint")
                                    }
                                }
                            }
                            .swipeActions(edge: .leading, allowsFullSwipe: false) {
                                if !isSelecting {
                                    if mode == .followers {
                                        Button {
                                            performForceUnfollow(actor)
                                        } label: {
                                            Label(loc("rel.force_unfollow"), systemImage: "person.crop.circle.badge.minus")
                                        }
                                        .tint(.orange)
                                        .accessibilityHint(loc: "rel.force_unfollow.hint")
                                    } else if mode == .following {
                                        Button {
                                            performForceUnfollow(actor)
                                        } label: {
                                            Label(loc("rel.unfollow"), systemImage: "person.fill.xmark")
                                        }
                                        .tint(.orange)
                                        .accessibilityHint(loc: "rel.unfollow.hint")
                                    }
                                }
                            }
                        }
                        .onDelete { indexSet in
                            if let idx = indexSet.first, idx < filteredActors.count {
                                let actor = filteredActors[idx]
                                actorToBlock = actor
                                if confirmBlocks {
                                    isShowingBlockConfirm = true
                                } else {
                                    performBlock(actor)
                                }
                            }
                        }
                    }
                }
                .listStyle(.insetGrouped)
                .searchable(
                    text: $searchQuery,
                    prompt: Text(searchPlaceholder)
                )
                // Keeps the scroll position across the refetches that follow block/unblock, so a
                // long block list does not jump back to the top after an action.
                .scrollPosition(id: $scrollPositionID)
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        relationshipFilterBar
                        if isShowingCachedData {
                            cachedDataCaption
                        }
                        if let statusMessage {
                            statusBanner(statusMessage)
                        }
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if isSelecting {
                        selectionActionBar
                    }
                }
                .environment(\.showActorDescriptions, showActorDescriptions)
                .overlay(alignment: .trailing) {
                    if !isSelecting, filteredActors.count >= 80 {
                        alphabetIndexBar
                    }
                }
                .onChange(of: activeFilter) { _, _ in
                    if isSelecting {
                        selectedDIDs = selectedDIDs.intersection(Set(filteredActors.map(\.did)))
                    }
                }
                .overlay(alignment: .bottom) {
                    if actionsVM?.isBlockingBack ?? false, (actionsVM?.blockBackTotal ?? 0) > 0 {
                        VStack(spacing: 6) {
                            ProgressView(value: Double(actionsVM?.blockBackCompleted ?? 0), total: Double(actionsVM?.blockBackTotal ?? 0))
                                .progressViewStyle(.linear)
                                .tint((actionsVM?.blockBackFailureCount ?? 0) > 0 ? Color.orange : Color.skyPrimary)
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
                                if (actionsVM?.blockBackFailureCount ?? 0) > 0 {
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
                        .padding(12)
                        .background(.regularMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding()
                        .animation(.default.speed(1.5), value: actionsVM?.blockBackCurrentHandle)
                    } else if actionsVM?.isBlockingBack ?? false {
                        HStack(spacing: 8) {
                            ProgressView()
                                .scaleEffect(0.7)
                            Text(loc("profile.block_back.preparing"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(.regularMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding()
                    } else if actionsVM?.showBlockBackResult ?? false {
                        HStack(spacing: 8) {
                            if (actionsVM?.blockBackFailureCount ?? 0) == 0 {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color.successGreen)
                            } else {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(Color.warningOrange)
                            }
                            Text(blockBackResultSummary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .background(.regularMaterial)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .padding()
                        .transition(.opacity)
                    }
                }
            }
        }
        .pageTitle(
            isRefreshing
                ? modeLocalized
                : "\(modeLocalized) (\(sourceTotal ?? actors.count))"
        )
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    Text(modeLocalized)
                        .font(.headline)
                    if isRefreshing {
                        ProgressView()
                            .scaleEffect(0.8)
                    } else {
                        Text(verbatim: "(\(sourceTotal ?? actors.count))")
                            .foregroundStyle(.secondary)
                            .font(.subheadline)
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                relationshipsMenu
            }
        }
        .refreshable {
            await refresh()
        }
        .navigationDestination(item: $selectedActor) { actor in
            BlueskyProfileView(
                member: BlueskyListMember(recordURI: "rel:\(actor.did)", actor: actor),
                list: nil
            )
        }
        .fileImporter(
            isPresented: $isShowingJSONImportPicker,
            allowedContentTypes: [.json]
        ) { result in
            handleJSONImport(result)
        }
        .confirmationDialog(
            loc("rel.add_all_to_list"),
            isPresented: $isChoosingJSONImportList,
            titleVisibility: .visible
        ) {
            ForEach(availableTargetLists) { list in
                Button {
                    importJSONTargets(to: list)
                } label: {
                    Label(list.name, systemImage: list.kind.symbolName)
                }
            }
            Button(loc("actions.cancel"), role: .cancel) {}
        } message: {
            Text("\(importedJSONTargets.count)")
        }
        .alert(loc("rel.import_json.import_error"), isPresented: .constant(jsonImportError != nil)) {
            Button(loc("actions.ok")) { jsonImportError = nil }
        } message: {
            Text(jsonImportError ?? "")
        }
        .task(id: accountStore.activeAccountID) {
            await load()
        }
        .confirmationDialog(
            String.localized("rel.block_confirm"),
            isPresented: $isShowingBlockConfirm,
            titleVisibility: .visible
        ) {
            Button(String.localized("rel.block"), role: .destructive) {
                guard let actor = actorToBlock,
                      let account = accountStore.activeAccount,
                      let appPassword = accountStore.appPassword(for: account) else { return }
                Task {
                    do {
                        try await container.social.blockActor(
                            did: actor.did,
                            account: account,
                            appPassword: appPassword
                        )
                        actors.removeAll { $0.did == actor.did }
                    } catch {
                        errorMessage = AppError.userMessage(from: error)
                    }
                }
            }
            .accessibilityInputLabels([loc("rel.block")])
            Button(String.localized("actions.cancel"), role: .cancel) {}
                .accessibilityInputLabels([loc("actions.cancel")])

            Text(loc: "rel.block_message")
        }
        .confirmationDialog(
            loc("rel.block_no_posts.confirm")
                .replacingOccurrences(of: "{count}", with: "\(blockNoPostsCount)"),
            isPresented: $showBlockNoPostsConfirm,
            titleVisibility: .visible
        ) {
            Button(loc("rel.block"), role: .destructive) {
                showBlockNoPostsConfirm = false
                guard let account = accountStore.activeAccount,
                      let appPassword = accountStore.appPassword(for: account) else { return }
                let targets = actors.compactMap { actor -> PendingLikerTarget? in
                    guard let stats = profileStats[actor.did], stats.posts == 0 else { return nil }
                    return PendingLikerTarget(did: actor.did, handle: actor.handle)
                }
                guard !targets.isEmpty else { return }
                batchOperationConfig = BatchOperationConfig(
                    targets: targets,
                    mode: .block(account: account, appPassword: appPassword)
                )
            }
            Button(loc("actions.cancel"), role: .cancel) {
                showBlockNoPostsConfirm = false
            }
        } message: {
            Text(loc("rel.block_no_posts.confirm.message"))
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
                if let account = accountStore.activeAccount,
                   let appPassword = accountStore.appPassword(for: account)
                {
                    Task {
                        await blockBack(account: account, appPassword: appPassword)
                    }
                }
            }
        } message: {
            if let count = actionsVM?.unblockedBlockersCount {
                Text(loc("profile.block_back.confirm.second.message").replacingOccurrences(of: "{count}", with: "\(count)"))
            }
        }
        .alert(loc("profile.block_back.all_clear"), isPresented: $showBlockBackAllClear) {
            Button(loc("actions.ok"), role: .cancel) {}
        }
        .sheet(isPresented: $isShowingListPicker) {
            if let actor = selectedActorForList,
               let account = accountStore.activeAccount,
               let appPassword = accountStore.appPassword(for: account)
            {
                ListPickerSheet(actor: actor, account: account, appPassword: appPassword, client: container.liveClient)
                    .environmentObject(accountStore)
            }
        }
        .sheet(isPresented: .init(get: { shareFileURL != nil }, set: {
            if !$0 {
                shareFileURL = nil
            }
        })) {
            if let url = shareFileURL {
                ShareSheet(activityItems: [url])
            }
        }
        .sheet(item: $batchOperationConfig) { config in
            BatchOperationProgressView(config: config)
                .environmentObject(localizationManager)
        }
        .task {
            await loadAvailableTargetLists()
        }
        .task {
            wireActionsVM()
        }
        .confirmationDialog(
            String.localized("rel.bulk.block_confirm_title", replacements: ["count": "\(selectedActors.count)"]),
            isPresented: $showBulkBlockConfirm,
            titleVisibility: .visible
        ) {
            Button(String.localized("rel.block"), role: .destructive) {
                Task { await performBulkBlock() }
            }
            Button(loc("actions.cancel"), role: .cancel) {}
        } message: {
            Text(loc("rel.bulk.block_confirm_message"))
        }
        .confirmationDialog(
            String.localized("rel.bulk.unblock_confirm_title", replacements: ["count": "\(selectedActors.count)"]),
            isPresented: $showBulkUnblockConfirm,
            titleVisibility: .visible
        ) {
            Button(loc("rel.unblock")) {
                Task { await performBulkUnblock() }
            }
            Button(loc("actions.cancel"), role: .cancel) {}
        } message: {
            Text(loc("rel.bulk.unblock_confirm_message"))
        }
        .confirmationDialog(
            String.localized("rel.bulk.add_to_list_title", replacements: ["count": "\(selectedActors.count)"]),
            isPresented: $showBulkAddToListDialog,
            titleVisibility: .visible
        ) {
            ForEach(availableTargetLists) { list in
                Button {
                    addSelectedActors(to: list)
                } label: {
                    Label(list.name, systemImage: list.kind.symbolName)
                }
            }
            Button(loc("actions.cancel"), role: .cancel) {}
        } message: {
            Text(availableTargetLists.isEmpty ? loc("rel.no_lists_desc") : loc("rel.bulk.add_to_list_message"))
        }
    }

    // MARK: - Filter Bar, Cached Caption, Alphabet Index

    /// Horizontal filter-chip strip under the navigation bar (same chip style as ManagePosts).
    private var relationshipFilterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(availableFilters, id: \.self) { filter in
                    RulyxFilterChip(title: loc(filter.locKey), isActive: activeFilter == filter) {
                        withAnimation(.snappy(duration: 0.2)) {
                            activeFilter = activeFilter == filter ? .all : filter
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    /// Small unobtrusive note shown while cached relationship data is displayed before the
    /// fresh fetch finishes.
    private var cachedDataCaption: some View {
        HStack(spacing: 6) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.caption2)
            Text(loc("rel.showing_cached"))
                .font(.caption2)
            Spacer(minLength: 0)
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 5)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .transition(.opacity)
        .accessibilityElement(children: .combine)
    }

    /// Dismissible status banner (loaded-count mismatch, bulk action results).
    private func statusBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            Spacer(minLength: 0)
            Button {
                statusMessage = nil
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .accessibilityLabel(loc("actions.close"))
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }

    /// First actor per letter, for the thin A–Z jump index.
    private var alphabetIndexEntries: [(letter: String, actorID: String)] {
        var seen: Set<String> = []
        var entries: [(letter: String, actorID: String)] = []
        for actor in filteredActors {
            let letter = alphabetLetter(for: actor)
            if seen.insert(letter).inserted {
                entries.append((letter: letter, actorID: actor.id))
            }
        }
        return entries.sorted { $0.letter < $1.letter }
    }

    private func alphabetLetter(for actor: BlueskyActor) -> String {
        let first = actor.title.trimmingCharacters(in: .whitespacesAndNewlines)
            .first.map { String($0).uppercased() } ?? "#"
        return first.range(of: "^[A-Z]$", options: .regularExpression) != nil ? first : "#"
    }

    /// Lightweight thin alphabet overlay on the trailing edge; tapping a letter scrolls to that
    /// section's first actor. Only shown for very large lists (>= 80 rows).
    private var alphabetIndexBar: some View {
        let entries = alphabetIndexEntries
        return VStack(spacing: 0) {
            ForEach(entries, id: \.letter) { entry in
                Button {
                    withAnimation(.snappy(duration: 0.25)) {
                        scrollPositionID = entry.actorID
                    }
                } label: {
                    Text(entry.letter)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(Color.skyPrimary)
                        .frame(width: 16, height: 13)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(entry.letter)
            }
        }
        .padding(.vertical, 4)
        .background(.thinMaterial, in: Capsule())
        .padding(.trailing, 2)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(loc("rel.alphabet_index.label"))
    }

    // MARK: - Multi-Select

    /// Actors currently selected (only those passing the active search/filter).
    private var selectedActors: [BlueskyActor] {
        filteredActors.filter { selectedDIDs.contains($0.did) }
    }

    private var allVisibleSelected: Bool {
        let visible = filteredActors
        return !visible.isEmpty && visible.allSatisfy { selectedDIDs.contains($0.did) }
    }

    private func toggleSelection(_ actor: BlueskyActor) {
        if selectedDIDs.contains(actor.did) {
            selectedDIDs.remove(actor.did)
        } else {
            selectedDIDs.insert(actor.did)
        }
    }

    private func toggleSelectAllVisible() {
        let visibleIDs = Set(filteredActors.map(\.did))
        if visibleIDs.isSubset(of: selectedDIDs) {
            selectedDIDs.subtract(visibleIDs)
        } else {
            selectedDIDs.formUnion(visibleIDs)
        }
    }

    private func enterSelectionMode() {
        withAnimation(.snappy(duration: 0.2)) {
            isSelecting = true
            selectedDIDs.removeAll()
        }
    }

    private func exitSelectionMode() {
        withAnimation(.snappy(duration: 0.2)) {
            isSelecting = false
            selectedDIDs.removeAll()
        }
    }

    /// Bottom bar shown in selection mode: count, select/deselect all, contextual actions, close.
    private var selectionActionBar: some View {
        VStack(spacing: 8) {
            HStack(spacing: 10) {
                Text(
                    String.localized("list.members.selected_count", replacements: ["count": "\(selectedDIDs.count)"])
                )
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.skyPrimary.opacity(0.16)))
                .foregroundStyle(Color.skyPrimary)
                .accessibilityHidden(true)

                Spacer(minLength: 0)

                Button {
                    toggleSelectAllVisible()
                } label: {
                    Text(allVisibleSelected ? loc("rel.deselect_all") : loc("rel.select_all"))
                        .font(.subheadline.weight(.semibold))
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.skyPrimary)
                .disabled(filteredActors.isEmpty)

                Button {
                    exitSelectionMode()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                }
                .accessibilityLabel(loc("actions.close"))
            }

            HStack(spacing: 10) {
                if mode == .blocking {
                    Button {
                        showBulkUnblockConfirm = true
                    } label: {
                        Label(loc("list.members.unblock_selected"), systemImage: "lock.open.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.orange)
                    .disabled(selectedDIDs.isEmpty || isBulkProcessing)
                } else {
                    Button(role: .destructive) {
                        showBulkBlockConfirm = true
                    } label: {
                        Label(loc("list.members.block_selected"), systemImage: "hand.raised.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(Color.errorRed)
                    .disabled(selectedDIDs.isEmpty || isBulkProcessing)
                }

                Button {
                    showBulkAddToListDialog = true
                } label: {
                    Label(loc("rel.add_to_list"), systemImage: "list.bullet")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(selectedDIDs.isEmpty || isBulkProcessing)
            }

            if isBulkProcessing {
                HStack(spacing: 6) {
                    ProgressView()
                        .scaleEffect(0.7)
                    Text(
                        loc("rel.bulk.progress")
                            .replacingOccurrences(of: "{completed}", with: "\(bulkProcessedCount)")
                            .replacingOccurrences(of: "{total}", with: "\(bulkTotalCount)")
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    /// Blocks every selected actor sequentially, removing successes from the visible list.
    private func performBulkBlock() async {
        let targets = selectedActors
        guard !targets.isEmpty,
              let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account)
        else { return }
        isBulkProcessing = true
        bulkTotalCount = targets.count
        bulkProcessedCount = 0
        var succeeded = 0
        var failed = 0
        for actor in targets {
            do {
                try await container.social.blockActor(did: actor.did, account: account, appPassword: appPassword)
                actors.removeAll { $0.did == actor.did }
                selectedDIDs.remove(actor.did)
                succeeded += 1
            } catch {
                failed += 1
            }
            bulkProcessedCount += 1
        }
        isBulkProcessing = false
        statusMessage = bulkResultMessage(success: succeeded, failed: failed)
        if failed == 0 {
            exitSelectionMode()
        }
    }

    /// Unblocks every selected actor in Blocking mode using the cached block record URIs.
    private func performBulkUnblock() async {
        let targets = selectedActors
        guard !targets.isEmpty,
              let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account)
        else { return }
        isBulkProcessing = true
        bulkTotalCount = targets.count
        bulkProcessedCount = 0
        var succeeded = 0
        var failed = 0
        for actor in targets {
            guard let recordURI = blockRecordURIs[actor.did] else {
                failed += 1
                bulkProcessedCount += 1
                continue
            }
            do {
                try await container.social.unblockActor(recordURI: recordURI, account: account, appPassword: appPassword)
                actors.removeAll { $0.did == actor.did }
                blockRecordURIs.removeValue(forKey: actor.did)
                selectedDIDs.remove(actor.did)
                succeeded += 1
            } catch {
                failed += 1
            }
            bulkProcessedCount += 1
        }
        isBulkProcessing = false
        statusMessage = bulkResultMessage(success: succeeded, failed: failed)
        if failed == 0 {
            exitSelectionMode()
        }
    }

    private func bulkResultMessage(success: Int, failed: Int) -> String {
        String.localized("rel.bulk.result", replacements: ["success": "\(success)", "failed": "\(failed)"])
    }

    /// Adds every selected actor to the chosen destination list. Internal lists get direct member
    /// additions; Bluesky lists go through the existing batch progress UI.
    private func addSelectedActors(to list: BlueskyList) {
        let targets = selectedActors
        guard !targets.isEmpty else { return }
        if list.kind == .internal {
            for actor in targets {
                internalListStore.addMember(
                    did: actor.did,
                    handle: actor.handle,
                    displayName: actor.displayName,
                    avatarURL: actor.avatarURL?.absoluteString,
                    to: internalListStore.listID(from: list.id)
                )
            }
            statusMessage = String.localized("rel.bulk.added_to_list", replacements: ["count": "\(targets.count)", "name": list.name])
            exitSelectionMode()
        } else {
            guard let account = accountStore.activeAccount,
                  let appPassword = accountStore.appPassword(for: account) else { return }
            batchOperationConfig = BatchOperationConfig(
                targets: targets.map { PendingLikerTarget(did: $0.did, handle: $0.handle) },
                mode: .addToList(list: list, account: account, appPassword: appPassword)
            )
            exitSelectionMode()
        }
    }

    // MARK: - Helpers

    /// Moderation lists available as add-all targets.
    private var moderationTargetLists: [BlueskyList] {
        availableTargetLists.filter { $0.kind == .moderation }
    }

    /// Internal lists available as add-all targets.
    private var internalTargetLists: [BlueskyList] {
        availableTargetLists.filter { $0.kind == .internal }
    }

    /// Regular lists available as add-all targets.
    private var regularTargetLists: [BlueskyList] {
        availableTargetLists.filter { $0.kind == .regular }
    }

    /// Top-right overflow menu: view toggles, blocked-by bulk actions, import/block helpers and
    /// the export submenu — one modern `ellipsis` control instead of two separate menu icons.
    private var relationshipsMenu: some View {
        Menu {
            if !actors.isEmpty {
                if isSelecting {
                    Button {
                        exitSelectionMode()
                    } label: {
                        Label { Text(loc("actions.done")) } icon: { Image(systemName: "checkmark.circle.fill") }
                    }
                } else {
                    Button {
                        enterSelectionMode()
                    } label: {
                        Label { Text(loc("rel.select")) } icon: { Image(systemName: "checkmark.circle") }
                    }
                }
                Divider()
            }

            if mode == .following {
                Toggle(isOn: $filterNoPosts) {
                    Label {
                        Text(loc("rel.filter_no_posts"))
                    } icon: {
                        Image(systemName: "text.badge.minus")
                    }
                }
                .disabled(isLoadingStats || profileStats.isEmpty)

                Divider()
            }

            Toggle(isOn: $showActorDescriptions) {
                Label {
                    Text(loc("rel.show_descriptions"))
                } icon: {
                    Image(systemName: "text.alignleft")
                }
            }

            if mode == .following {
                Toggle(isOn: $showActorStats) {
                    Label {
                        Text(loc("rel.show_stats"))
                    } icon: {
                        Image(systemName: "chart.bar")
                    }
                }
            }

            Divider()

            if !actors.isEmpty, mode == .blockedBy {
                bulkAddToListMenuItems
                Divider()
            }

            if mode == .following {
                Button {
                    isShowingJSONImportPicker = true
                } label: {
                    Label { Text(loc("rel.import_json")) } icon: { Image(systemName: "square.and.arrow.down") }
                }

                Button(role: .destructive) {
                    let count = actors.filter { actor in
                        guard let stats = profileStats[actor.did] else { return false }
                        return stats.posts == 0
                    }.count
                    blockNoPostsCount = count
                    showBlockNoPostsConfirm = true
                } label: {
                    Label { Text(loc("rel.block_no_posts")) } icon: { Image(systemName: "hand.raised.slash") }
                }
                .disabled(isLoadingStats || profileStats.isEmpty)

                Divider()
            }

            Menu {
                Button {
                    isExporting = true
                    Task { await exportAll(format: .csv) }
                } label: {
                    Label { Text(loc("list.search.export_csv_all")) } icon: { Image(systemName: "tablecells") }
                }

                Button {
                    isExporting = true
                    Task { await exportAll(format: .json) }
                } label: {
                    Label { Text(loc("list.search.export_json_all")) } icon: { Image(systemName: "curlybraces") }
                }

                Button {
                    isExporting = true
                    Task { await exportAll(format: .xlsx) }
                } label: {
                    Label { Text(loc("list.export.excel")) } icon: { Image(systemName: "square.grid.3x3") }
                }

                Button {
                    isExporting = true
                    Task { await exportAll(format: .ods) }
                } label: {
                    Label { Text(loc("list.export.ods")) } icon: { Image(systemName: "square.grid.3x3.fill") }
                }
            } label: {
                Label { Text(loc("lists.export.title")) } icon: { Image(systemName: "square.and.arrow.up") }
            }
            .disabled(isExporting)
        } label: {
            if isExporting {
                if let fraction = exportProgressFraction {
                    ProgressView(value: fraction)
                        .frame(width: 22)
                        .scaleEffect(x: 1, y: 0.6)
                } else {
                    ProgressView()
                        .controlSize(.small)
                }
            } else {
                Image(systemName: "ellipsis")
                    .font(.body.weight(.semibold))
            }
        }
        .disabled(isExporting)
        .accessibilityLabel(exportProgressMessage ?? loc("rel.more_actions"))
    }

    /// Bulk "add all blocked-by accounts" submenus plus block-all-back action.
    @ViewBuilder
    private var bulkAddToListMenuItems: some View {
        if !moderationTargetLists.isEmpty {
            Menu {
                ForEach(moderationTargetLists) { list in
                    Button {
                        handleAddAllBlockers(to: list)
                    } label: {
                        Label(list.name, systemImage: list.kind.symbolName)
                    }
                }
            } label: {
                Text(loc: "rel.add_to_moderation_list")
            }
        }
        if !internalTargetLists.isEmpty {
            Menu {
                ForEach(internalTargetLists) { list in
                    Button {
                        handleAddAllBlockers(to: list)
                    } label: {
                        Label(list.name, systemImage: list.kind.symbolName)
                    }
                }
            } label: {
                Text(loc: "rel.add_to_internal_list")
            }
        }
        if !regularTargetLists.isEmpty {
            Menu {
                ForEach(regularTargetLists) { list in
                    Button {
                        handleAddAllBlockers(to: list)
                    } label: {
                        Label(list.name, systemImage: list.kind.symbolName)
                    }
                }
            } label: {
                Text(loc: "rel.add_to_curation_list")
            }
        }
        if !moderationTargetLists.isEmpty || !internalTargetLists.isEmpty || !regularTargetLists.isEmpty {
            Divider()
        }
        Button {
            Task { await handleBlockAllBack() }
        } label: {
            Label(loc("rel.block_all_back"), systemImage: "hand.raised.slash.fill")
        }
        .disabled(actionsVM?.isBlockingBack ?? false)
        if availableTargetLists.isEmpty {
            if listsLoaded {
                Button {} label: {
                    Label(loc("rel.no_lists_available"), systemImage: "tray")
                }
                .disabled(true)
            } else {
                Button {
                    Task { await loadAvailableTargetLists() }
                } label: {
                    Label(loc("rel.loading_lists"), systemImage: "arrow.triangle.2.circlepath")
                }
                .disabled(true)
            }
        }
    }

    /// Handles adding all currently loaded actors to the selected list.
    /// Internal lists get direct member additions; external lists use the batch progress UI.
    private func handleAddAllBlockers(to list: BlueskyList) {
        let targets = actors.map { actor in
            PendingLikerTarget(did: actor.did, handle: actor.handle)
        }
        guard !targets.isEmpty else { return }

        if list.kind == .internal {
            for target in targets {
                internalListStore.addMember(
                    did: target.did,
                    handle: target.handle ?? target.did,
                    to: internalListStore.listID(from: list.id)
                )
            }
        } else {
            guard let account = accountStore.activeAccount,
                  let appPassword = accountStore.appPassword(for: account) else { return }
            batchOperationConfig = BatchOperationConfig(
                targets: targets,
                mode: .addToList(list: list, account: account, appPassword: appPassword)
            )
        }
    }

    /// Reads a relationship JSON export and prepares its actors for add-to-list import.
    private func handleJSONImport(_ result: Result<URL, Error>) {
        switch result {
        case let .success(url):
            do {
                guard url.startAccessingSecurityScopedResource() else {
                    jsonImportError = loc("account.import.access_error")
                    return
                }
                defer { url.stopAccessingSecurityScopedResource() }

                let data = try Data(contentsOf: url)
                let object = try JSONSerialization.jsonObject(with: data)
                guard let rows = object as? [[String: Any]] else {
                    jsonImportError = loc("account.import.invalid_format")
                    return
                }

                var seenDIDs: Set<String> = []
                let targets = rows.compactMap { row -> PendingLikerTarget? in
                    guard let did = (row["did"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !did.isEmpty,
                          seenDIDs.insert(did).inserted
                    else {
                        return nil
                    }
                    let handle = (row["handle"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    return PendingLikerTarget(did: did, handle: handle?.isEmpty == false ? handle : nil)
                }

                guard !targets.isEmpty else {
                    jsonImportError = loc("rel.import_json.empty")
                    return
                }

                importedJSONTargets = targets
                if availableTargetLists.isEmpty {
                    Task {
                        await loadAvailableTargetLists()
                        if availableTargetLists.isEmpty {
                            jsonImportError = loc("rel.no_lists_desc")
                        } else {
                            isChoosingJSONImportList = true
                        }
                    }
                } else {
                    isChoosingJSONImportList = true
                }
            } catch {
                jsonImportError = error.localizedDescription
            }
        case let .failure(error):
            jsonImportError = error.localizedDescription
        }
    }

    /// Adds JSON-imported relationship targets to the selected destination list.
    private func importJSONTargets(to list: BlueskyList) {
        let targets = importedJSONTargets
        guard !targets.isEmpty else { return }

        if list.kind == .internal {
            for target in targets {
                internalListStore.addMember(
                    did: target.did,
                    handle: target.handle ?? target.did,
                    to: internalListStore.listID(from: list.id)
                )
            }
            importedJSONTargets = []
        } else {
            guard let account = accountStore.activeAccount,
                  let appPassword = accountStore.appPassword(for: account) else { return }
            batchOperationConfig = BatchOperationConfig(
                targets: targets,
                mode: .addToList(list: list, account: account, appPassword: appPassword)
            )
            importedJSONTargets = []
        }
    }

    /// Fetches the count of unblocked blockers and presents the first confirmation dialog.
    private func handleBlockAllBack() async {
        guard accountStore.activeAccount != nil else { return }
        await actionsVM?.fetchBlockCounts(isOwnProfile: true)
        guard let count = actionsVM?.unblockedBlockersCount, count > 0 else {
            showBlockBackAllClear = true
            return
        }
        showBlockBackConfirm1 = true
    }

    /// Delegates to the shared VM.
    private func blockBack(account _: AppAccount, appPassword _: String) async {
        await actionsVM?.blockBack(actors: nil)
    }

    /// Blocks the given actor immediately without confirmation dialog.
    private func performBlock(_ actor: BlueskyActor) {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        Task {
            do {
                try await container.social.blockActor(
                    did: actor.did,
                    account: account,
                    appPassword: appPassword
                )
                actors.removeAll { $0.did == actor.did }
            } catch {
                errorMessage = AppError.userMessage(from: error)
            }
        }
    }

    /// Force-unfollows the given follower (block + immediate unblock).
    private func performForceUnfollow(_ actor: BlueskyActor) {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        statusMessage = loc("rel.force_unfollow.progress")
        Task {
            do {
                try await container.social.softBlockActor(
                    did: actor.did,
                    account: account,
                    appPassword: appPassword
                )
                actors.removeAll { $0.did == actor.did }
                statusMessage = loc("rel.force_unfollow.done")
            } catch {
                errorMessage = AppError.userMessage(from: error)
                statusMessage = nil
            }
        }
    }

    /// Unblocks the given actor in Blocking mode using the cached block record URI.
    private func performUnblock(_ actor: BlueskyActor) {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account),
              let recordURI = blockRecordURIs[actor.did]
        else {
            errorMessage = loc("rel.unblock.no_uri")
            return
        }
        Task {
            do {
                try await container.social.unblockActor(
                    recordURI: recordURI,
                    account: account,
                    appPassword: appPassword
                )
                actors.removeAll { $0.did == actor.did }
                blockRecordURIs.removeValue(forKey: actor.did)
            } catch {
                errorMessage = AppError.userMessage(from: error)
            }
        }
    }

    /// A localized summary of the block-back operation result.
    private var blockBackResultSummary: String {
        if (actionsVM?.blockBackFailureCount ?? 0) == 0 {
            loc("profile.block_back.result_success")
                .replacingOccurrences(of: "{count}", with: "\(actionsVM?.blockBackSuccessCount ?? 0)")
        } else {
            loc("profile.block_back.result")
                .replacingOccurrences(of: "{success}", with: "\(actionsVM?.blockBackSuccessCount ?? 0)")
                .replacingOccurrences(of: "{fail}", with: "\(actionsVM?.blockBackFailureCount ?? 0)")
        }
    }

    /// Loads the user's moderation, internal, and regular lists for the bulk add-all menu.
    private func loadAvailableTargetLists() async {
        var lists: [BlueskyList] = []
        if let account = accountStore.activeAccount,
           let appPassword = accountStore.appPassword(for: account)
        {
            do {
                lists = try await container.list.fetchLists(for: account, appPassword: appPassword)
            } catch {
                AppLogger.moderation.error("Failed to load available target lists: \\(error.localizedDescription, privacy: .public)")
            }
        }
        let internalLists = internalListStore.lists.map { internalList in
            BlueskyList(
                id: "internal:\\(internalList.id.uuidString)",
                name: internalList.name,
                description: "Internal",
                memberCount: internalList.memberCount,
                kind: .internal,
                cid: nil
            )
        }
        lists.append(contentsOf: internalLists)
        availableTargetLists = lists.sorted { lhs, rhs in
            if lhs.kind != rhs.kind {
                return lhs.kind.sortOrder < rhs.kind.sortOrder
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        listsLoaded = true
    }

    /// Relative age of a record ("5 days ago", "2 years ago"), always relative and localised to
    /// the app language rather than the device locale.
    private func relativeAge(from date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .full
        formatter.locale = Locale(identifier: localizationManager.currentLanguage)
        let interval = abs(date.timeIntervalSinceNow)
        if interval < 86400 {
            formatter.dateTimeStyle = .named
        }
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    /// Exports all actors in the requested format with profile stats.
    private func exportAll(format: ExportFormat) async {
        let sanitizedName = mode.rawValue

        let dids = actors.map(\.did)
        _ = (dids.count + 24) / 25
        exportProgressFraction = 0
        let stats = await (try? LiveBlueskyClient.fetchProfileStats(dids: dids) { current, total in
            Task { @MainActor in
                exportProgressFraction = Double(current) / Double(total)
                exportProgressMessage = "Processing... \(current)/\(total)"
            }
        }) ?? [:]

        exportProgressMessage = "Processing..."

        let data: Data

        switch format {
        case .csv:
            let csv = generateCSV(from: actors, stats: stats)
            data = Data(csv.utf8)
        case .json:
            data = generateJSON(from: actors, stats: stats)
        case .xlsx, .ods:
            let headers = ["handle", "did", "display_name", "created_at", "followers", "following", "posts", "description"]
            let rows = actors.map { actor in
                let s = stats[actor.did]
                return [
                    actor.handle,
                    actor.did,
                    actor.displayName ?? "",
                    actor.createdAt?.ISO8601Format() ?? "",
                    "\(s?.followers ?? 0)",
                    "\(s?.following ?? 0)",
                    "\(s?.posts ?? 0)",
                    s?.description ?? "",
                ]
            }
            if format == .xlsx {
                guard let xlsx = SpreadsheetExport.generateXLSX(headers: headers, rows: rows) else {
                    isExporting = false
                    exportProgressMessage = nil
                    return
                }
                data = xlsx
            } else {
                guard let ods = SpreadsheetExport.generateODS(headers: headers, rows: rows) else {
                    isExporting = false
                    exportProgressMessage = nil
                    return
                }
                data = ods
            }
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(sanitizedName)-full-export.\(format.rawValue)")
        try? data.write(to: url, options: .atomic)
        isExporting = false
        exportProgressMessage = nil
        shareFileURL = url
    }

    /// Generates CSV string with handle, DID, display name, dates, and stats.
    private func generateCSV(from actors: [BlueskyActor], stats: [String: (followers: Int, following: Int, posts: Int, description: String)] = [:]) -> String {
        let header = "handle,did,display_name,created_at,followers,following,posts,description"
        let rows = actors.map { actor in
            let s = stats[actor.did]
            return [
                actor.handle.csvField,
                actor.did.csvField,
                (actor.displayName ?? "").csvField,
                (actor.createdAt?.ISO8601Format() ?? "").csvField,
                "\(s?.followers ?? 0)",
                "\(s?.following ?? 0)",
                "\(s?.posts ?? 0)",
                (s?.description ?? "").csvField,
            ].joined(separator: ",")
        }
        return ([header] + rows).joined(separator: "\n")
    }

    /// Generates JSON data with handle, DID, display name, dates, and stats.
    private func generateJSON(from actors: [BlueskyActor], stats: [String: (followers: Int, following: Int, posts: Int, description: String)] = [:]) -> Data {
        let objects = actors.map { actor in
            let s = stats[actor.did]
            return [
                "handle": actor.handle,
                "did": actor.did,
                "display_name": actor.displayName ?? "",
                "created_at": actor.createdAt?.ISO8601Format() ?? "",
                "description": s?.description ?? "",
                "followers": s?.followers ?? 0,
                "following": s?.following ?? 0,
                "posts": s?.posts ?? 0,
            ] as [String: Any]
        }
        return (try? JSONSerialization.data(withJSONObject: objects, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    /// Row label for the actor list, extracted for type-check performance. Compact single-block
    /// row: avatar, name + @handle, inline follow-state glyphs and a trailing caption (blocked
    /// date, debug index); follower stats (opt-in) ride as a tiny subtitle line.
    private func actorRowLabel(actor: BlueskyActor, index _: Int) -> some View {
        // Relative age of the record: the block date when present, otherwise the profile's
        // creation date (account age) — shown for every row.
        let ageDate = actor.blockedDate ?? actor.createdAt
        var subtitle: String?
        if mode == .following, showActorStats, let stats = profileStats[actor.did] {
            subtitle = [
                "\(stats.posts) \(loc("profile.stats.posts"))",
                "\(stats.followers) \(loc("profile.stats.followers"))",
                "\(stats.following) \(loc("profile.stats.following"))",
            ].joined(separator: " · ")
        }
        return CompactActorRow(
            actor: actor,
            viewerState: effectiveViewerState(for: actor),
            avatarSize: 30,
            trailingText: ageDate.map { relativeAge(from: $0) },
            subtitle: subtitle,
            showsNewBadge: actor.isNew,
            descriptionText: actor.description ?? profileStats[actor.did]?.description
        )
    }

    // MARK: - Follow / Unfollow via Double-Tap

    /// Returns the effective viewer state for an actor, merging API data
    /// with any pending optimistic follow/unfollow action.
    private func effectiveViewerState(for actor: BlueskyActor) -> BlueskyViewerState? {
        guard var state = actor.viewerState else { return nil }
        if pendingFollowActions.contains(actor.did) {
            state = state.withOptimisticFollow(following: true, recordURI: optimisticFollowRecordURIs[actor.did])
        }
        if pendingUnfollowActions.contains(actor.did) {
            state = state.withOptimisticFollow(following: false)
        }
        return state
    }

    /// Toggles follow state for an actor with optimistic UI feedback.
    /// Double-tap a row to follow (if not following) or unfollow (if following).
    private func toggleFollow(actor: BlueskyActor) async {
        guard let activeAccount = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: activeAccount)
        else { return }

        let did = actor.did
        let isCurrentlyFollowing = pendingFollowActions.contains(did)
            || (actor.viewerState?.isFollowing == true && !pendingUnfollowActions.contains(did))

        if isCurrentlyFollowing {
            // Optimistic: show unfollowed
            pendingUnfollowActions.insert(did)
            pendingFollowActions.remove(did)

            guard let recordURI = optimisticFollowRecordURIs[did] ?? actor.viewerState?.followingRecordURI else {
                pendingUnfollowActions.remove(did)
                return
            }

            do {
                try await container.social.unfollowActor(
                    recordURI: recordURI,
                    account: activeAccount,
                    appPassword: appPassword
                )
                optimisticFollowRecordURIs.removeValue(forKey: did)
                // Optimistic: pendingUnfollowActions keeps the badge hidden
                // On the next full reload, viewerState will reflect the change.
            } catch {
                // Revert optimistic update
                pendingUnfollowActions.remove(did)
            }
        } else {
            // Optimistic: show following
            pendingFollowActions.insert(did)
            pendingUnfollowActions.remove(did)

            do {
                let recordURI = try await container.social.followActor(
                    did: did,
                    account: activeAccount,
                    appPassword: appPassword
                )
                optimisticFollowRecordURIs[did] = recordURI
                // Optimistic: pendingFollowActions keeps the badge visible
            } catch {
                // Revert optimistic update
                pendingFollowActions.remove(did)
            }
        }
    }

    private var cacheKey: String? {
        guard let accountDID = accountStore.activeAccount?.did else { return nil }
        let subject = profileDID ?? accountDID
        return "\(mode.rawValue)_\(subject)"
    }

    /// Fetches profile stats (posts, followers, following) for the given actors
    /// using the batch public API. Stores results in `profileStats`.
    private func fetchStats(for actors: [BlueskyActor]) async {
        let dids = actors.map(\.did)
        guard !dids.isEmpty else { return }
        isLoadingStats = true
        let stats = await (try? LiveBlueskyClient.fetchProfileStats(dids: dids) { _, _ in }) ?? [:]
        await MainActor.run {
            profileStats = stats
            isLoadingStats = false
        }
    }

    /// Loads cached data first, then fetches fresh data from the API.
    private func load() async {
        guard let account = accountStore.activeAccount
        else {
            errorMessage = String.localized("rel.select_account_first")
            isLoading = false
            return
        }
        let appPassword = accountStore.appPassword(for: account)

        actors = []
        profileStats = [:]
        sourceTotal = nil
        statusMessage = nil
        errorMessage = nil
        isShowingCachedData = false
        exitSelectionMode()

        let cached: [BlueskyActor] = if let key = cacheKey {
            await RelationshipCache.loadAsync(forKey: key)
        } else {
            []
        }

        if !cached.isEmpty {
            actors = sortedActors(cached)
            isLoading = false
            isShowingCachedData = true
        } else {
            isLoading = true
            isShowingCachedData = false
        }

        await fetchFromAPI(account: account, appPassword: appPassword)
    }

    /// Pull-to-refresh that bypasses cache.
    private func refresh() async {
        guard let account = accountStore.activeAccount else { return }
        let appPassword = accountStore.appPassword(for: account)
        // Clear count and the old "X of Y loaded" banner so the refresh starts clean
        sourceTotal = nil
        statusMessage = nil
        isRefreshing = true
        await fetchFromAPI(account: account, appPassword: appPassword)
        isRefreshing = false
    }

    /// Orders actors newest-first: block records by their block date, followers/following by
    /// the account creation date (the age shown on each row). Undated entries sink to the bottom.
    private func sortedActors(_ list: [BlueskyActor]) -> [BlueskyActor] {
        if mode == .blocking || mode == .blockedBy {
            list.sorted { ($0.blockedDate ?? .distantPast) > ($1.blockedDate ?? .distantPast) }
        } else {
            list.sorted { ($0.createdAt ?? .distantPast) > ($1.createdAt ?? .distantPast) }
        }
    }

    /// Fetches actors from the Bluesky/CloudSky API based on mode, then caches the result.
    private func fetchFromAPI(account: AppAccount, appPassword: String?) async {
        do {
            let did = profileDID ?? account.did ?? account.handle
            let result: [BlueskyActor]
            switch mode {
            case .followers:
                result = try await container.profile.fetchFollowers(actor: did, account: account, appPassword: appPassword)
                sourceTotal = initialCount ?? result.count
                onCountUpdate?(mode, result.count)
            case .following:
                result = try await container.profile.fetchFollowing(actor: did, account: account, appPassword: appPassword)
                sourceTotal = initialCount ?? result.count
                onCountUpdate?(mode, result.count)
            case .blocking:
                let r = try await container.blocklist.fetchBlockedActors(
                    account: account,
                    appPassword: appPassword,
                    onProgress: updateSourceCount
                )
                result = r.actors
                sourceTotal = r.totalCount
                onCountUpdate?(mode, r.totalCount)
            case .blockedBy:
                let r = try await container.blocklist.fetchBlockedByActors(
                    account: account,
                    appPassword: appPassword,
                    onProgress: updateSourceCount,
                    onActors: appendBlockedByActors
                )
                result = r.actors
                sourceTotal = r.totalCount
                onCountUpdate?(mode, r.totalCount)
            }
            actors = sortedActors(result)
            isShowingCachedData = false

            // Fetch block record URIs for unblocking in Blocking mode
            if mode == .blocking, let uris = try? await container.social.fetchExistingBlockRecordURIs(account: account, appPassword: appPassword) {
                blockRecordURIs = uris
            }

            // A successful (re)load resets the previous "X of Y loaded" notice; the mismatch
            // check below re-adds it only when the list is still short.
            statusMessage = nil

            // Show status if loaded count differs from expected total. "Blocked by" is no
            // longer excluded: a profile batch that stays unresolved after its retry leaves
            // the list shorter than the header count, and that must not be silent.
            if let expected = sourceTotal, expected != actors.count, mode != .blocking {
                statusMessage = String.localized("rel.loaded_status", replacements: ["count": "\(actors.count)", "total": "\(expected)"])
            }

            isLoading = false

            // Fetch profile stats for following mode
            if mode == .following, !actors.isEmpty {
                await fetchStats(for: actors)
            }
            if let key = cacheKey {
                await RelationshipCache.saveAsync(actors, forKey: key)
            }
        } catch {
            if actors.isEmpty {
                errorMessage = AppError.userMessage(from: error)
                isLoading = false
            } else {
                statusMessage = String.localized("rel.loaded_status", replacements: ["count": "\(actors.count)", "total": "\(initialCount ?? actors.count)"])
            }
        }
    }

    @MainActor
    private func updateSourceCount(_ count: Int) async {
        sourceTotal = count
        onCountUpdate?(mode, count)
    }

    /// Appends a batch of blockers as soon as its profiles resolve, so the list fills in
    /// progressively instead of staying behind the full-screen spinner until the last
    /// profile is resolved. Re-sorts by block date to keep newest-first order while growing.
    @MainActor
    private func appendBlockedByActors(_ batch: [BlueskyActor]) async {
        guard !batch.isEmpty else {
            return
        }
        actors.append(contentsOf: batch)
        actors.sort { ($0.blockedDate ?? .distantPast) > ($1.blockedDate ?? .distantPast) }
        if isLoading {
            isLoading = false
        }
    }
}

// MARK: - ExportFormat

private enum ExportFormat: String, CaseIterable {
    case csv, json, xlsx, ods
}

// MARK: - ShareSheet

private struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}

// MARK: - ListPickerSheet

/// Sheet for picking a list to add an actor to.
struct ListPickerSheet: View {
    @Environment(\.dismiss) private var dismiss
    let actor: BlueskyActor
    let account: AppAccount
    let appPassword: String
    let client: LiveBlueskyClient
    @State private var lists: [BlueskyList] = []
    @State private var isLoading = true

    var body: some View {
        NavigationStack {
            Group {
                if isLoading {
                    ProgressView(loc("rel.loading_lists"))
                } else if lists.isEmpty {
                    ContentUnavailableView(loc("rel.no_lists_title"), systemImage: "tray", description: Text(loc: "rel.no_lists_desc"))
                } else {
                    List(lists) { list in
                        Button {
                            Task {
                                do {
                                    _ = try await client.addActor(did: actor.did, to: list, account: account, appPassword: appPassword)
                                    dismiss()
                                } catch {}
                            }
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(list.name)
                                    Text(list.kind.title)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "plus.circle")
                                    .foregroundStyle(Color.skyPrimary)
                            }
                        }
                        .accessibilityHint(loc: "rel.added_to_list.hint")
                    }
                }
            }
            .pageTitle("\(String.localized("rel.add_to_list")) \(actor.handle)")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(loc("actions.cancel")) { dismiss() }
                        .accessibilityHint(loc: "rel.close_picker.hint")
                }
            }
            .task {
                do {
                    lists = try await client.fetchLists(for: account, appPassword: appPassword)
                } catch {}
                isLoading = false
            }
        }
        .presentationDetents([.medium, .large])
    }
}
