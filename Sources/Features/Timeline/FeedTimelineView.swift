import Observation
import SwiftUI

/// Main timeline feed view — renders the active account's following feed
/// (or a custom Bluesky feed) with inline threads, like/repost/reply/quote
/// actions, post interactions (mute, block, report, translate, share),
/// and a "new posts" banner.
struct FeedTimelineView: View {
    var viewModel: FeedTimelineViewModel
    @Binding var navigationPath: NavigationPath
    @EnvironmentObject var accountStore: AccountStore
    @EnvironmentObject var container: BlueskyServiceContainerWrapper
    @EnvironmentObject var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject var mutedWordsStore: MutedWordsStore
    @EnvironmentObject var analyticsStore: AnalyticsStore
    @State private var imagePreview: ImagePreviewCollection?
    @State private var videoPreviewURL: URL?
    @State private var showLikesForURI: String?
    @State private var initialLoadTask: Task<Void, Never>?
    @State private var loadMoreTask: Task<Void, Never>?
    @Environment(\.openURL) private var openURL
    @State private var composeContext: ComposeContext?
    @State private var showFeedPicker = false
    @State private var showNewPostComposer = false
    @State private var muteWordEntry: RichFeedEntry?
    @State private var showMuteConfirmation = false
    @State private var postToDelete: RichFeedEntry?
    @State private var editPostEntry: RichFeedEntry?
    @State private var immediateEditEntry: RichFeedEntry?
    /// UserDefaults key `"showBetaFeatures"`: gates beta features such as "Immediate edit".
    @AppStorage("showBetaFeatures") private var showBetaFeatures = false
    @State private var profileToShow: BlueskyActor?
    @State private var postToShare: RichFeedEntry?
    @EnvironmentObject private var localizationManager: LocalizationManager
    @EnvironmentObject private var internalListStore: InternalListStore
    @ObservedObject private var reauthenticationState = ReauthenticationPromptState.shared
    @StateObject private var likerActions = PostLikerActionsManager()
    @State private var aiClassifications: [String: [String: Double]] = [:]
    /// Muted posts revealed via the "Show anyway" affordance, keyed by post URI.
    @State private var revealedMutedURIs: Set<String> = []
    /// Whether the scroll position is at (or near) the top of the timeline.
    @State private var isTimelineAtTop = true
    /// Guards against re-entrant auto-refresh triggered by `newPostCount` updates.
    @State private var isAutoRefreshing = false

    // MARK: - Body

    var body: some View {
        Group {
            switch viewModel.state {
            case .initialLoading:
                skeletonContent
            case let .failed(msg):
                VStack(spacing: 12) {
                    ContentUnavailableView(
                        loc("list.detail.alert_title"),
                        systemImage: "exclamationmark.bubble",
                        description: Text(msg)
                    )
                    HStack(spacing: 8) {
                        Button(loc("actions.retry")) {
                            Task { await loadInitial() }
                        }
                        .buttonStyle(.bordered)
                        if reauthenticationState.isAuthFailure {
                            Button {
                                reauthenticationState.presentReauthentication()
                            } label: {
                                Label(loc("account.reauth.relogin"), systemImage: "person.crop.circle.badge.exclamationmark")
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
            case .empty:
                emptyStateContent
            default:
                listContent
            }
        }
        .pageTitle(loc("timeline.title"))
        .safeAreaInset(edge: .top) {
            feedChip
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button {
                        showFeedPicker = true
                    } label: {
                        Label { Text(loc("timeline.picker_title")) } icon: { Image(systemName: "rectangle.stack") }
                    }

                    Divider()

                    Toggle(isOn: $hideReplies) {
                        Label {
                            Text(loc("timeline.hide_replies"))
                        } icon: {
                            Image(systemName: "arrowshape.turn.up.left")
                        }
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.body.weight(.semibold))
                }
                .accessibilityLabel(loc("rel.more_actions"))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            TimelineComposeFAB(isVisible: true) {
                showNewPostComposer = true
            }
        }
        .fullScreenCover(item: $imagePreview) { preview in
            ImageCarouselView(urls: preview.urls, initialIndex: preview.initialIndex) {
                imagePreview = nil
            }
        }
        .fullScreenCover(item: $videoPreviewURL) { url in
            VideoPlayerView(url: url) {
                videoPreviewURL = nil
            }
        }
        .sheet(item: $showLikesForURI) { uri in
            LikesListView(uri: uri)
                .environmentObject(accountStore)
        }
        .sheet(isPresented: $showFeedPicker) {
            FeedPickerView(feedStore: viewModel.feedStore)
        }
        .sheet(isPresented: $showNewPostComposer) {
            if let account = accountStore.activeAccount,
               let appPassword = accountStore.appPassword(for: account)
            {
                ComposePostView(viewModel: ComposePostViewModel(
                    blueskyClient: container.liveClient,
                    account: account,
                    appPassword: appPassword,
                    onComplete: { refreshAfterAction() }
                ))
                .environmentObject(accountStore)
            }
        }
        .sheet(item: $composeContext) { context in
            if context.isReply {
                ReplyComposerView(
                    account: context.account,
                    appPassword: context.appPassword,
                    blueskyClient: container.liveClient,
                    parentURI: context.parentURI,
                    parentCID: context.parentCID,
                    rootURI: context.rootURI,
                    rootCID: context.rootCID,
                    onComplete: { refreshAfterAction() }
                )
            } else {
                ComposePostView(viewModel: ComposePostViewModel(
                    blueskyClient: container.liveClient,
                    account: context.account,
                    appPassword: context.appPassword,
                    onComplete: { refreshAfterAction() },
                    quote: (context.uri, context.cid)
                ))
                .environmentObject(accountStore)
            }
        }
        .sheet(item: $editPostEntry) { entry in
            if let account = accountStore.activeAccount,
               let appPassword = accountStore.appPassword(for: account)
            {
                ComposePostView(viewModel: ComposePostViewModel(
                    blueskyClient: container.liveClient,
                    account: account,
                    appPassword: appPassword,
                    onComplete: { refreshAfterAction() },
                    editPost: entry
                ))
                .environmentObject(accountStore)
            }
        }
        .sheet(item: $immediateEditEntry) { entry in
            if let account = accountStore.activeAccount,
               let appPassword = accountStore.appPassword(for: account)
            {
                ComposePostView(viewModel: ComposePostViewModel(
                    blueskyClient: container.liveClient,
                    account: account,
                    appPassword: appPassword,
                    onComplete: { refreshAfterAction() },
                    immediateEditPost: entry
                ))
                .environmentObject(accountStore)
            }
        }
        .sheet(item: $profileToShow) { actor in
            NavigationStack {
                BlueskyProfileView(
                    member: BlueskyListMember(
                        recordURI: "profile:\(actor.did)",
                        actor: actor
                    ),
                    list: nil
                )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(loc("actions.done")) { profileToShow = nil }
                    }
                }
                .environmentObject(accountStore)
                .environmentObject(workspaceStore)
                .environmentObject(mutedWordsStore)
                .environmentObject(analyticsStore)
            }
        }
        .sheet(item: $postToShare) { entry in
            if let url = shareURL(for: entry) {
                ShareSheet(activityItems: [url])
            }
        }
        .confirmationDialog(
            loc("post.delete.confirm"),
            isPresented: .init(get: { postToDelete != nil }, set: {
                if !$0 {
                    postToDelete = nil
                }
            }),
            titleVisibility: .visible,
            presenting: postToDelete
        ) { post in
            Button(loc("post.delete"), role: .destructive) {
                Task { await deletePost(post) }
            }
            Button(loc("actions.cancel"), role: .cancel) {}
        } message: { _ in
            Text(loc: "post.delete.message")
        }
        .task {
            await loadInitial()
            guard let account = accountStore.activeAccount,
                  let appPassword = accountStore.appPassword(for: account) else { return }
            viewModel.startPolling(account: account, appPassword: appPassword, using: container.liveClient)
        }
        .task {
            guard let account = accountStore.activeAccount,
                  let appPassword = accountStore.appPassword(for: account) else { return }
            await likerActions.loadAvailableTargetLists(using: container.liveClient, internalListStore: internalListStore, account: account, appPassword: appPassword)
        }
        .task(id: viewModel.entries.count, priority: .utility) {
            await classifyVisiblePosts()
        }
        .onChange(of: viewModel.newPostCount) { _, newCount in
            guard newCount > 0, isTimelineAtTop, !isAutoRefreshing else { return }
            isAutoRefreshing = true
            Task {
                await refresh()
                viewModel.newPostCount = 0
                isAutoRefreshing = false
            }
        }
        .onDisappear {
            initialLoadTask?.cancel()
            loadMoreTask?.cancel()
            loadMoreTask = nil
            viewModel.stopPolling()
        }
        .onChange(of: viewModel.feedStore.customFeedURI) { _, _ in
            viewModel.prepareForFeedChange()
            Task { await refresh() }
        }
        .onChange(of: accountStore.activeAccount?.did) { _, _ in
            viewModel.stopPolling()
            Task {
                await loadInitial()
                guard let account = accountStore.activeAccount,
                      let appPassword = accountStore.appPassword(for: account) else { return }
                viewModel.startPolling(account: account, appPassword: appPassword, using: container.liveClient)
            }
        }
        .postLikerActions(manager: likerActions)
    }

    // MARK: - Feed Filtering

    /// Replies toggle persisted across launches; hides reply posts from the timeline.
    @AppStorage("timeline.hideReplies") private var hideReplies = false

    private var displayedEntries: [RichFeedEntry] {
        // Muted-word posts are kept and rendered dimmed (with a chip + reveal
        // affordance) instead of disappearing silently.
        let base = viewModel.entries
        guard hideReplies else { return base }
        return base.filter { $0.reply == nil }
    }

    // MARK: - List content

    private var listContent: some View {
        ScrollViewReader { proxy in
            List {
                if !displayedEntries.isEmpty {
                    Color.clear
                        .frame(height: 0)
                        .listRowInsets(EdgeInsets())
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .background(
                            GeometryReader { geometry in
                                Color.clear.preference(
                                    key: TimelineTopOffsetKey.self,
                                    value: geometry.frame(in: .named("timelineList")).minY
                                )
                            }
                        )
                }
                ForEach(displayedEntries, id: \.post.uri) { entry in
                    timelineRow(for: entry)
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .id(entry.post.uri)
                }
                if displayedEntries.isEmpty, !viewModel.entries.isEmpty {
                    VStack(spacing: 8) {
                        Image(systemName: "arrowshape.turn.up.left")
                            .font(.title3)
                            .symbolRenderingMode(.hierarchical)
                            .foregroundStyle(.secondary)
                        Text(loc("timeline.filter_empty"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        Button {
                            withAnimation { hideReplies = false }
                        } label: {
                            Text(loc("timeline.hide_replies.show"))
                                .font(.footnote.weight(.semibold))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowSeparator(.hidden)
                }
                if viewModel.state.hasMore, !displayedEntries.isEmpty {
                    Color.clear
                        .frame(height: 1)
                        .listRowSeparator(.hidden)
                        .onAppear {
                            Task { await loadMore() }
                        }
                }
                if viewModel.state == .loadingMore {
                    HStack {
                        Spacer()
                        ProgressView()
                            .scaleEffect(0.8)
                        Spacer()
                    }
                    .listRowSeparator(.hidden)
                }
                if viewModel.state == .exhausted {
                    Text(loc: "timeline.end")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .listRowSeparator(.hidden)
                }
                if case let .loadMoreFailed(msg) = viewModel.state {
                    VStack(spacing: 8) {
                        HStack(spacing: 6) {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(Color.warningOrange)
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Button(loc("actions.retry")) {
                            Task { await loadMore() }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        if reauthenticationState.isAuthFailure {
                            Button {
                                reauthenticationState.presentReauthentication()
                            } label: {
                                Label(loc("account.reauth.relogin"), systemImage: "person.crop.circle.badge.exclamationmark")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowSeparator(.hidden)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .coordinateSpace(name: "timelineList")
            .onPreferenceChange(TimelineTopOffsetKey.self) { offset in
                // Sentinel row is offscreen (or the list is scrolled down) when
                // the reported offset drops well below the top edge.
                let atTop = offset > -60
                if atTop != isTimelineAtTop {
                    isTimelineAtTop = atTop
                }
            }
            .refreshable {
                await refresh()
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 5)
                    .onChanged { _ in viewModel.userDidInteract() }
            )
            .overlay(alignment: .top) {
                if viewModel.newPostCount > 0, !isAutoRefreshing {
                    newPostsBanner {
                        withAnimation(.snappy(duration: 0.35)) {
                            proxy.scrollTo(displayedEntries.first?.post.uri, anchor: .top)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Timeline row

    /// Renders a timeline row as a denser card. Posts matching a muted word are
    /// dimmed with a "Muted: <word>" chip and a "Show anyway" toggle instead of
    /// being dropped from the timeline.
    @ViewBuilder
    private func timelineRow(for entry: RichFeedEntry) -> some View {
        let word = mutedWord(for: entry)
        let isRevealed = revealedMutedURIs.contains(entry.post.uri)
        let isDimmed = word != nil && !isRevealed
        VStack(alignment: .leading, spacing: 4) {
            if let word {
                mutedChip(word: word, uri: entry.post.uri, isRevealed: isRevealed)
            }
            postRowView(for: entry)
                .padding(.vertical, 8)
                .padding(.horizontal, 10)
                .rulyxCard()
                .opacity(isDimmed ? 0.4 : 1)
                .saturation(isDimmed ? 0.45 : 1)
                .animation(.easeInOut(duration: 0.2), value: isDimmed)
        }
    }

    /// Small capsule chip above a muted post with a reveal/hide affordance.
    private func mutedChip(word: String, uri: String, isRevealed: Bool) -> some View {
        HStack(spacing: 8) {
            RulyxPill(
                text: loc("timeline.muted_chip").replacingOccurrences(of: "{word}", with: word),
                tone: .orange,
                systemImage: "speaker.slash.fill"
            )
            Spacer(minLength: 8)
            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    if isRevealed {
                        revealedMutedURIs.remove(uri)
                    } else {
                        revealedMutedURIs.insert(uri)
                    }
                }
            } label: {
                Text(isRevealed ? loc("timeline.muted_hide") : loc("timeline.muted_show_anyway"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.skyPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .glassBackground(in: Capsule(), opaqueFallback: Color(.secondarySystemBackground))
                    .overlay(Capsule().strokeBorder(Color.skyPrimary.opacity(0.22), lineWidth: 0.5))
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 4)
    }

    /// Floating feed chip pinned above the list: shows the active feed and opens the picker.
    private var feedChip: some View {
        Button {
            showFeedPicker = true
        } label: {
            HStack(spacing: 6) {
                Image(systemName: viewModel.feedStore.isUsingCustomFeed ? "rectangle.stack.fill" : "house.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.skyPrimary)
                Text(
                    viewModel.feedStore.isUsingCustomFeed
                        ? viewModel.feedStore.customFeedName
                        : loc("timeline.following")
                )
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassBackground(in: Capsule(), opaqueFallback: Color(.secondarySystemBackground))
            .overlay(Capsule().strokeBorder(Color.rulyxCardBorder, lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(loc("timeline.picker_title"))
        .accessibilityValue(
            viewModel.feedStore.isUsingCustomFeed ? viewModel.feedStore.customFeedName : loc("timeline.following")
        )
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    // MARK: - Post row

    private func postRowView(for entry: RichFeedEntry) -> some View {
        let authorCB = makeAuthorCallbacks(author: entry.post.author, accountStore: accountStore, blueskyClient: container.liveClient, internalListStore: internalListStore)
        let immediateEdit = makeImmediateEditMenuState(
            post: entry.post,
            isOwnPost: isOwnPost(entry),
            betaEnabled: showBetaFeatures,
            onOpen: { immediateEditEntry = entry }
        )
        let postCallbacks = PostRowCallbacks(
            onTapThread: { navigationPath.append(TimelineRoute.thread(postURI: entry.post.uri)) },
            onTapImage: { index in
                let allImages = entry.post.embed?.images ?? []
                let urls = allImages.compactMap { $0.fullsize.flatMap(URL.init) }
                guard index < urls.count else { return }
                imagePreview = ImagePreviewCollection(urls: urls, initialIndex: index)
            },
            onPlayVideo: {
                if let playlist = entry.post.embed?.video?.playlist, let url = URL(string: playlist) {
                    videoPreviewURL = url
                }
            },
            onOpenProfile: { handle in openProfile(handle) },
            onOpenURL: { url in openURL(url) },
            onReply: { handleReply(entry) },
            onLike: { handleLike(entry) },
            onShowLikes: { showLikesForURI = entry.post.uri },
            onRepost: { handleRepost(entry) },
            onQuote: { handleQuote(entry) },
            onCopy: { UIPasteboard.general.string = entry.post.safeRecord.text },
            onTranslate: { translateText(entry.post.safeRecord.text ?? "") },
            onDeletePost: isOwnPost(entry) ? { postToDelete = entry } : nil,
            onEditPost: isOwnPost(entry) ? { editPostEntry = entry } : nil,
            onImmediateEditPost: immediateEdit.onOpen,
            immediateEditTimeRemaining: immediateEdit.remaining,
            isImmediateEditExpired: immediateEdit.isExpired,
            immediateEditDeadline: immediateEdit.deadline,
            onReportPost: isOwnPost(entry) ? nil : { likerActions.postToReport = entry },
            onBlockAllLikers: {
                guard let account = accountStore.activeAccount,
                      let appPassword = accountStore.appPassword(for: account) else { return }
                likerActions.handleBlockAllLikers(postURI: entry.post.uri, using: container.liveClient, fetchAccount: account, fetchPassword: appPassword, confirmBlockAccount: account, confirmBlockPassword: appPassword)
            },
            onAddAllLikersToList: { list in
                guard let fetchAccount = accountStore.activeAccount,
                      let fetchPassword = accountStore.appPassword(for: fetchAccount),
                      let activeAccount = accountStore.activeAccount,
                      let activePassword = accountStore.appPassword(for: activeAccount) else { return }
                likerActions.handleAddAllLikersToList(
                    postURI: entry.post.uri,
                    list: list,
                    using: container.liveClient,
                    fetchAccount: fetchAccount,
                    fetchPassword: fetchPassword,
                    activeAccount: activeAccount,
                    activePassword: activePassword,
                    internalListStore: internalListStore
                )
            },
            onClassify: { likerActions.postToClassify = entry },
            onBlockAuthor: authorCB.onBlock,
            onAddAuthorToList: authorCB.onAddToList,
            isLiked: viewModel.effectiveIsLiked(uri: entry.post.uri),
            isReposted: viewModel.effectiveIsReposted(uri: entry.post.uri),
            overrideLikeCount: viewModel.effectiveLikeCount(uri: entry.post.uri),
            overrideRepostCount: viewModel.effectiveRepostCount(uri: entry.post.uri),
            availableLikerTargetLists: likerActions.availableTargetLists
        )

        let wordToMute = muteWord(from: entry)
        let context = TimelinePostRowContext(
            onCopyText: entry.post.safeRecord.text != nil ? { UIPasteboard.general.string = entry.post.safeRecord.text } : nil,
            onShare: { postToShare = entry },
            onMuteUser: entry.post.author?.handle != nil ? { Task { await muteUser(handle: entry.post.author!.handle!, did: entry.post.author?.did) } } : nil,
            onBlockUser: entry.post.author?.handle != nil ? { Task { await blockUser(handle: entry.post.author!.handle!, did: entry.post.author?.did) } } : nil,
            onReportPost: isOwnPost(entry) ? nil : { likerActions.postToReport = entry },
            onTranslate: entry.post.safeRecord.text != nil ? { translateText(entry.post.safeRecord.text ?? "") } : nil,
            onMuteWord: wordToMute.map { word in { addMutedWord(word) } },
            muteWordLabel: wordToMute,
            onToggleInlineThread: {
                guard let account = accountStore.activeAccount,
                      let appPassword = accountStore.appPassword(for: account) else { return }
                Task { await viewModel.toggleInlineThread(uri: entry.post.uri, account: account, appPassword: appPassword, using: container.liveClient) }
            }
        )

        return TimelinePostRow(
            entry: entry,
            callbacks: postCallbacks,
            context: context,
            viewModel: viewModel,
            navigationPath: $navigationPath,
            aiClassifications: aiClassifications,
            isOwnPost: isOwnPost(entry)
        )
    }

    // MARK: - State views

    private var skeletonContent: some View {
        List {
            ForEach(0 ..< 10, id: \.self) { _ in
                SkeletonRow()
                    .modifier(ShimmerSweepModifier())
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
    }

    private var emptyStateContent: some View {
        let isCustomFeed = viewModel.feedStore.isUsingCustomFeed
        return VStack(spacing: 16) {
            Spacer()
            Image(systemName: isCustomFeed ? "rectangle.stack" : "bubble.left.and.bubble.right")
                .font(.system(size: 44, weight: .medium))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(Color.skyPrimary)
            Text(verbatim: isCustomFeed ? loc("timeline.empty_custom") : loc("timeline.empty"))
                .font(.title3.weight(.semibold))
                .multilineTextAlignment(.center)
            Text(verbatim: isCustomFeed ? loc("timeline.empty_custom_desc") : loc("timeline.empty_desc"))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            VStack(spacing: 10) {
                Button {
                    showNewPostComposer = true
                } label: {
                    Label {
                        Text(loc("timeline.new_post"))
                    } icon: {
                        Image(systemName: "square.and.pencil")
                    }
                    .frame(minWidth: 190)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    showFeedPicker = true
                } label: {
                    Label {
                        Text(loc("timeline.picker_title"))
                    } icon: {
                        Image(systemName: "rectangle.stack")
                    }
                    .frame(minWidth: 190)
                }
                .buttonStyle(.bordered)
            }
            .padding(.top, 4)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Actions

    private func handleReply(_ entry: RichFeedEntry) {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account),
              let cid = entry.post.cid else { return }
        let uri = entry.post.uri
        composeContext = ComposeContext(
            account: account,
            appPassword: appPassword,
            isReply: true,
            parentURI: uri,
            parentCID: cid,
            rootURI: uri,
            rootCID: cid
        )
    }

    private func handleLike(_ entry: RichFeedEntry) {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        Haptics.impact(.light)
        Task {
            await viewModel.toggleLike(uri: entry.post.uri, account: account, appPassword: appPassword, using: container.liveClient)
        }
    }

    private func handleRepost(_ entry: RichFeedEntry) {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        Task {
            await viewModel.toggleRepost(uri: entry.post.uri, account: account, appPassword: appPassword, using: container.liveClient)
        }
    }

    private func handleQuote(_ entry: RichFeedEntry) {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account),
              let cid = entry.post.cid else { return }
        composeContext = ComposeContext(
            account: account,
            appPassword: appPassword,
            isReply: false,
            uri: entry.post.uri,
            cid: cid
        )
    }

    private func refreshAfterAction() {
        Task { await refresh() }
    }

    private func loadInitial() async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        initialLoadTask?.cancel()
        let task = Task {
            await viewModel.loadTimeline(account: account, appPassword: appPassword, using: container.liveClient)
        }
        initialLoadTask = task
        await task.value
    }

    private func loadMore() async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account),
              loadMoreTask == nil else { return }
        let task = Task {
            await viewModel.loadMore(account: account, appPassword: appPassword, using: container.liveClient)
        }
        loadMoreTask = task
        defer { loadMoreTask = nil }
        await task.value
    }

    private func isOwnPost(_ entry: RichFeedEntry) -> Bool {
        guard let activeDID = accountStore.activeAccount?.did else { return false }
        return entry.post.author?.did == activeDID
    }

    private func deletePost(_ entry: RichFeedEntry) async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        let entryURI = entry.post.uri
        let removedIndex = viewModel.entries.firstIndex(where: { $0.post.uri == entryURI })
        viewModel.removeEntry(uri: entryURI)
        postToDelete = nil
        do {
            _ = try await container.post.deleteRecord(recordURI: entryURI, account: account, appPassword: appPassword)
        } catch {
            if let removedIndex {
                viewModel.insertEntry(entry, at: removedIndex)
            }
            AppLogger.moderation.error("Failed to delete post: \(error.localizedDescription, privacy: .public)")
        }
        await refresh()
    }

    /// Opens a profile from a mention/author target: a DID (facet rendering) or a handle
    /// (regex fallback, author header). Resolving a DID hands it straight back, so one path
    /// covers both.
    private func openProfile(_ target: String) {
        Task {
            let did = await (try? container.liveClient.resolveHandle(target)) ?? target
            profileToShow = BlueskyActor(did: did, handle: target, displayName: nil)
        }
    }

    /// Floating "new posts" pill: blue dot + count, tap jumps to the top of the list.
    private func newPostsBanner(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle()
                    .fill(Color.skyPrimary)
                    .frame(width: 7, height: 7)
                Text(loc("timeline.new_posts").replacingOccurrences(of: "{n}", with: "\(viewModel.newPostCount)"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(Color.skyPrimary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .glassBackground(in: Capsule(), opaqueFallback: Color(.secondarySystemBackground))
            .overlay(Capsule().strokeBorder(Color.skyPrimary.opacity(0.25), lineWidth: 0.5))
            .shadow(color: Color.skyPrimary.opacity(0.18), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .padding(.top, 8)
        .transition(.move(edge: .top).combined(with: .opacity))
        .animation(.snappy(duration: 0.25), value: viewModel.newPostCount)
        .task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            withAnimation { viewModel.newPostCount = 0 }
        }
    }

    private func muteWord(from entry: RichFeedEntry) -> String? {
        guard let text = entry.post.safeRecord.text, !text.isEmpty else { return nil }
        let words = text
            .components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { $0.count > 3 && !$0.hasPrefix("@") && !$0.hasPrefix("http") && !$0.hasPrefix("at://") }
        for word in words {
            if !viewModel.mutedWords.contains(word) {
                return word
            }
        }
        return words.first
    }

    /// Returns the muted word matched by the entry's text, preferring the shared
    /// environment store so changes in Muted Words update the timeline live.
    private func mutedWord(for entry: RichFeedEntry) -> String? {
        let text = (entry.post.safeRecord.text ?? "").lowercased()
        if !text.isEmpty,
           let match = mutedWordsStore.words.first(where: { !$0.isEmpty && text.contains($0.lowercased()) })
        {
            return match
        }
        return viewModel.mutedWord(for: entry)
    }

    /// Adds a muted word to both the view model's store (drives `visibleEntries`)
    /// and the shared environment store (drives the dimmed-row display).
    private func addMutedWord(_ word: String) {
        viewModel.mutedWords.add(word)
        mutedWordsStore.add(word)
    }

    private func translateText(_ text: String) {
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://translate.google.com/?text=\(encoded)") else { return }
        UIApplication.shared.open(url)
    }

    private func refresh() async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        await viewModel.refresh(account: account, appPassword: appPassword, using: container.liveClient)
    }

    private func muteUser(handle: String, did: String?) async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account),
              let did else { return }
        do {
            try await container.social.muteActor(did: did, account: account, appPassword: appPassword)
            AppLogger.moderation.info("Muted @\(handle, privacy: .public)")
        } catch {
            AppLogger.moderation.error("Failed to mute @\(handle, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func blockUser(handle: String, did: String?) async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account),
              let did else { return }
        do {
            try await container.social.blockActor(did: did, account: account, appPassword: appPassword)
            AppLogger.moderation.info("Blocked @\(handle, privacy: .public)")
        } catch {
            AppLogger.moderation.error("Failed to block @\(handle, privacy: .public): \(error.localizedDescription, privacy: .public)")
        }
    }

    private func classifyVisiblePosts() async {
        let entries = viewModel.visibleEntries
        let uncached = entries.filter { aiClassifications[$0.post.uri] == nil }
        guard !uncached.isEmpty else { return }
        // Batch in groups of 8 and check cancellation between batches (T08)
        let batches = stride(from: 0, to: uncached.count, by: 8).map { Array(uncached[$0 ..< min($0 + 8, uncached.count)]) }
        let engine = InferenceEngine()
        var newScores = aiClassifications
        for batch in batches {
            if Task.isCancelled {
                return
            }
            for entry in batch {
                guard let text = entry.post.safeRecord.text, !text.isEmpty else { continue }
                if Task.isCancelled {
                    return
                }
                let scores = engine.classify(text: text)
                newScores[entry.post.uri] = scores
            }
            // Yield between batches to keep scroll responsive
            await Task.yield()
        }
        if Task.isCancelled {
            return
        }
        aiClassifications = newScores
    }

    private func shareURL(for entry: RichFeedEntry) -> URL? {
        let uri = entry.post.uri
        guard let did = entry.post.author?.did else { return nil }
        let rkey = uri.split(separator: "/").last.map(String.init) ?? ""
        return URL(string: "https://bsky.app/profile/\(did)/post/\(rkey)")
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}

#Preview {
    FeedTimelineView(viewModel: FeedTimelineViewModel(), navigationPath: .constant(NavigationPath()))
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
}

// MARK: - TimelineTopOffsetKey

/// Tracks the vertical offset of a zero-height sentinel at the top of the
/// timeline list so the view knows whether the user is at the top.
private struct TimelineTopOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = -10000

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

// MARK: - ShimmerSweepModifier

/// Sweeps a soft brand-tinted highlight across a skeleton placeholder.
private struct ShimmerSweepModifier: ViewModifier {
    @State private var phase: CGFloat = -0.6

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { proxy in
                    LinearGradient(
                        colors: [.clear, Color.skyPrimary.opacity(0.18), .clear],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                    .frame(width: proxy.size.width * 0.45)
                    .offset(x: phase * proxy.size.width * 1.8)
                }
                .clipped()
                .allowsHitTesting(false)
            }
            .onAppear {
                withAnimation(.linear(duration: 1.4).repeatForever(autoreverses: false)) {
                    phase = 1.2
                }
            }
    }
}
