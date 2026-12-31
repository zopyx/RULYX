import SwiftUI

/// Timeline of recent posts from all members of a given Bluesky list.
///
/// Behaves like the main Timeline tab — full post interactions, inline threads,
/// swipe actions, context menus, compose — but scoped to list members' content,
/// sorted newest-first.
struct ListTimelineView: View {
    let list: BlueskyList

    @State private var viewModel: ListTimelineViewModel
    @EnvironmentObject var accountStore: AccountStore
    @EnvironmentObject var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager

    @State private var navigationPath = NavigationPath()
    @State private var selectedPostURI: String?
    @State private var shareFileURL: URL?
    @State private var imagePreview: ImagePreviewCollection?
    @State private var videoPreviewURL: URL?
    @State private var showLikesForURI: String?
    @Environment(\.openURL) private var openURL
    @State private var initialLoadTask: Task<Void, Never>?
    @State private var loadMoreTask: Task<Void, Never>?
    @State private var composeContext: ComposeContext?
    @State private var showNewPostComposer = false
    @State private var editPostEntry: RichFeedEntry?
    @State private var immediateEditEntry: RichFeedEntry?
    @State private var postToDelete: RichFeedEntry?
    /// UserDefaults key `"showBetaFeatures"`: gates beta features such as "Immediate edit".
    @AppStorage("showBetaFeatures") private var showBetaFeatures = false
    @State private var postToShare: RichFeedEntry?
    @State private var profileToShow: BlueskyActor?
    @StateObject private var likerActions = PostLikerActionsManager()
    @State private var aiClassifications: [String: [String: Double]] = [:]
    @ObservedObject private var reauthenticationState = ReauthenticationPromptState.shared

    init(list: BlueskyList) {
        self.list = list
        _viewModel = State(wrappedValue: ListTimelineViewModel(list: list))
    }

    // MARK: - Body

    var body: some View {
        Group {
            if viewModel.state == .initialLoading {
                skeletonContent
            } else if case let .failed(msg) = viewModel.state, viewModel.entries.isEmpty {
                VStack(spacing: RulyxSpacing.sm) {
                    EmptyStatePanel(
                        title: loc("list.detail.alert_title"),
                        message: msg,
                        systemImage: "exclamationmark.bubble",
                        tint: .warningOrange,
                        primaryAction: .init(title: loc("actions.retry"), systemImage: "arrow.clockwise") {
                            Task { await loadInitial() }
                        },
                        secondaryAction: reauthAction(msg)
                    )
                    .padding(.horizontal, RulyxSpacing.md)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.rulyxCanvas.ignoresSafeArea())
            } else if viewModel.entries.isEmpty {
                EmptyStatePanel(
                    title: loc("list.timeline.empty"),
                    message: loc("list.timeline.empty_desc"),
                    systemImage: "bubble.left.and.bubble.right"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.rulyxCanvas.ignoresSafeArea())
            } else {
                listContent
            }
        }
        .pageTitle("\(loc("list.timeline.title")) — \(list.name)")
        .overlay(alignment: .bottomTrailing) {
            TimelineComposeFAB(isVisible: !viewModel.entries.isEmpty) {
                showNewPostComposer = true
            }
        }
        .sheet(item: $selectedPostURI) { uri in
            NavigationStack {
                ThreadView(postURI: uri)
                    .environmentObject(accountStore)
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            ToolbarCloseButton()
                        }
                    }
            }
        }
        .sheet(item: $shareFileURL) { url in
            ShareSheet(activityItems: [url])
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
                    onComplete: { Task { await refresh() } }
                )
            } else {
                ComposePostView(viewModel: ComposePostViewModel(
                    blueskyClient: container.liveClient,
                    account: context.account,
                    appPassword: context.appPassword,
                    onComplete: { Task { await refresh() } },
                    quote: (context.uri, context.cid)
                ))
                .environmentObject(accountStore)
            }
        }
        .sheet(isPresented: $showNewPostComposer) {
            if let account = accountStore.activeAccount, let appPassword = accountStore.appPassword(for: account) {
                ComposePostView(viewModel: ComposePostViewModel(
                    blueskyClient: container.liveClient,
                    account: account,
                    appPassword: appPassword,
                    onComplete: { Task { await refresh() } }
                ))
                .environmentObject(accountStore)
            }
        }
        .sheet(item: $editPostEntry) { entry in
            if let account = accountStore.activeAccount, let appPassword = accountStore.appPassword(for: account) {
                ComposePostView(viewModel: ComposePostViewModel(
                    blueskyClient: container.liveClient,
                    account: account,
                    appPassword: appPassword,
                    onComplete: { Task { await refresh() } },
                    editPost: entry
                ))
                .environmentObject(accountStore)
            }
        }
        .sheet(item: $immediateEditEntry) { entry in
            if let account = accountStore.activeAccount, let appPassword = accountStore.appPassword(for: account) {
                ComposePostView(viewModel: ComposePostViewModel(
                    blueskyClient: container.liveClient,
                    account: account,
                    appPassword: appPassword,
                    onComplete: { Task { await refresh() } },
                    immediateEditPost: entry
                ))
                .environmentObject(accountStore)
            }
        }
        .sheet(item: $profileToShow) { actor in
            NavigationStack {
                BlueskyProfileView(
                    member: BlueskyListMember(recordURI: "listtimeline:\(actor.did)", actor: actor),
                    list: nil
                )
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(loc("actions.done")) { profileToShow = nil }
                    }
                }
                .environmentObject(accountStore)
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
        .navigationDestination(for: TimelineRoute.self) { route in
            switch route {
            case let .thread(postURI):
                ThreadView(postURI: postURI)
            }
        }
        .task {
            await loadInitial()
            guard let account = accountStore.activeAccount,
                  let appPassword = accountStore.appPassword(for: account) else { return }
            viewModel.startPolling(account: account, appPassword: appPassword, using: container.liveClient)
        }
        .onDisappear {
            initialLoadTask?.cancel()
            loadMoreTask?.cancel()
            viewModel.stopPolling()
        }
        .task {
            guard let account = accountStore.activeAccount,
                  let appPassword = accountStore.appPassword(for: account) else { return }
            await likerActions.loadAvailableTargetLists(using: container.liveClient, account: account, appPassword: appPassword)
        }
        .postLikerActions(manager: likerActions)
        .task(id: viewModel.entries.count) {
            await classifyVisiblePosts()
        }
    }

    // MARK: - List content

    private var listContent: some View {
        List {
            if viewModel.scanProgressLabel != nil, let label = viewModel.scanProgressLabel {
                HStack(spacing: RulyxSpacing.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text(label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                .padding(.horizontal, RulyxSpacing.md)
                .padding(.vertical, RulyxSpacing.xs)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.rulyxInset, in: RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
            }

            ForEach(viewModel.entries, id: \.post.uri) { entry in
                postRowView(for: entry)
                    .padding(.vertical, 10)
                    .padding(.horizontal, RulyxSpacing.md)
                    .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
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
            if !viewModel.state.hasMore, !viewModel.entries.isEmpty {
                Text(loc("timeline.end"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
            }
            if !viewModel.entries.isEmpty, viewModel.state.hasMore {
                Color.clear
                    .frame(height: 1)
                    .listRowSeparator(.hidden)
                    .onAppear {
                        Task { await loadMore() }
                    }
            }
            if case let .loadMoreFailed(msg) = viewModel.state {
                VStack(spacing: RulyxSpacing.xs) {
                    RulyxBanner(message: msg, style: .warning, actionTitle: loc("actions.retry")) {
                        Task { await loadMore() }
                    }
                    if reauthenticationState.isAuthFailure || isAuthenticationMessage(msg) {
                        Button {
                            reauthenticationState.presentReauthentication()
                        } label: {
                            Label(loc("account.reauth.relogin"), systemImage: "person.crop.circle.badge.exclamationmark")
                        }
                        .buttonStyle(.rulyxSecondary)
                        .controlSize(.small)
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, RulyxSpacing.xs)
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
        .refreshable {
            await refresh()
        }
        .simultaneousGesture(
            DragGesture(minimumDistance: 5)
                .onChanged { _ in viewModel.userDidInteract() }
        )
        .overlay(alignment: .top) {
            if viewModel.newPostCount > 0 {
                newPostsBanner
            }
        }
    }

    // MARK: - Post row

    private func postRowView(for entry: RichFeedEntry) -> some View {
        let authorCB = makeAuthorCallbacks(author: entry.post.author, accountStore: accountStore, blueskyClient: container.liveClient)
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
                    postURI: entry.post.uri, list: list, using: container.liveClient,
                    fetchAccount: fetchAccount, fetchPassword: fetchPassword,
                    activeAccount: activeAccount, activePassword: activePassword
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

        let context = TimelinePostRowContext(
            onCopyText: entry.post.safeRecord.text != nil ? { UIPasteboard.general.string = entry.post.safeRecord.text } : nil,
            onShare: { postToShare = entry },
            onMuteUser: entry.post.author?.handle != nil ? { Task { await muteUser(handle: entry.post.author!.handle!, did: entry.post.author?.did) } } : nil,
            onBlockUser: entry.post.author?.handle != nil ? { Task { await blockUser(handle: entry.post.author!.handle!, did: entry.post.author?.did) } } : nil,
            onReportPost: isOwnPost(entry) ? nil : { likerActions.postToReport = entry },
            onTranslate: entry.post.safeRecord.text != nil ? { translateText(entry.post.safeRecord.text ?? "") } : nil,
            onMuteWord: nil,
            muteWordLabel: nil,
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
            ForEach(0 ..< 10) { _ in
                SkeletonRow()
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
    }

    private func isAuthenticationMessage(_ message: String) -> Bool {
        let normalizedMessage = message.lowercased()
        return [
            "token",
            "credential",
            "unauthorized",
            "authentication",
            "app password",
            "login",
        ].contains { normalizedMessage.contains($0) }
    }

    private var newPostsBanner: some View {
        Text(loc("timeline.new_posts").replacingOccurrences(of: "{n}", with: "\(viewModel.newPostCount)"))
            .font(.caption.weight(.semibold))
            .monospacedDigit()
            .foregroundStyle(Color(red: 0.02, green: 0.067, blue: 0.11))
            .padding(.horizontal, RulyxSpacing.md + 2)
            .padding(.vertical, RulyxSpacing.xs + 1)
            .background(
                Capsule(style: .continuous).fill(LinearGradient.skyPrimaryGradient)
            )
            .padding(.top, RulyxSpacing.xs)
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.3)) {
                    viewModel.newPostCount = 0
                }
                Task { await refresh() }
            }
            .transition(.move(edge: .top).combined(with: .opacity))
            .task {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                withAnimation { viewModel.newPostCount = 0 }
            }
    }

    /// Secondary empty-state action offering re-authentication for auth failures.
    private func reauthAction(_ message: String) -> EmptyStateActionView.Action? {
        guard reauthenticationState.isAuthFailure || isAuthenticationMessage(message) else { return nil }
        return EmptyStateActionView.Action(
            title: loc("account.reauth.relogin"),
            systemImage: "person.crop.circle.badge.exclamationmark"
        ) {
            reauthenticationState.presentReauthentication()
        }
    }

    // MARK: - Actions

    private func handleReply(_ entry: RichFeedEntry) {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account),
              let cid = entry.post.cid else { return }
        composeContext = ComposeContext(
            account: account,
            appPassword: appPassword,
            isReply: true,
            parentURI: entry.post.uri,
            parentCID: cid,
            rootURI: entry.post.uri,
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
        await task.value
        loadMoreTask = nil
    }

    private func refresh() async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        await viewModel.refresh(account: account, appPassword: appPassword, using: container.liveClient)
    }

    private func isOwnPost(_ entry: RichFeedEntry) -> Bool {
        guard let activeDID = accountStore.activeAccount?.did else { return false }
        return entry.post.author?.did == activeDID
    }

    private func deletePost(_ entry: RichFeedEntry) async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        let entryURI = entry.post.uri
        postToDelete = nil
        do {
            _ = try await container.post.deleteRecord(recordURI: entryURI, account: account, appPassword: appPassword)
        } catch {
            AppLogger.moderation.error("Failed to delete post: \(error.localizedDescription, privacy: .public)")
        }
        await refresh()
    }

    /// Opens the profile of a tapped `@mention`.
    ///
    /// The tapped target is a DID when the post was rendered from facets and a handle otherwise;
    /// `resolveHandle` passes a DID straight through, so one call covers both. It deliberately does
    /// NOT look the target up among the loaded posts' authors — a mention usually points at an
    /// account that has no post in this list, and the old author lookup made the tap a silent no-op.
    private func openProfile(_ target: String) {
        Task {
            let did = await (try? container.liveClient.resolveHandle(target)) ?? target
            profileToShow = BlueskyActor(did: did, handle: target, displayName: nil)
        }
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

    private func translateText(_ text: String) {
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "https://translate.google.com/?text=\(encoded)") else { return }
        UIApplication.shared.open(url)
    }

    private func classifyVisiblePosts() async {
        let posts = viewModel.entries
        let uncached = posts.filter { aiClassifications[$0.post.uri] == nil }
        guard !uncached.isEmpty else { return }
        let engine = InferenceEngine()
        var newScores = aiClassifications
        for entry in uncached {
            guard let text = entry.post.safeRecord.text, !text.isEmpty else { continue }
            let scores = engine.classify(text: text)
            newScores[entry.post.uri] = scores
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

// MARK: - ShareSheet

private struct ShareSheet: UIViewControllerRepresentable {
    let activityItems: [Any]

    func makeUIViewController(context _: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
    }

    func updateUIViewController(_: UIActivityViewController, context _: Context) {}
}
