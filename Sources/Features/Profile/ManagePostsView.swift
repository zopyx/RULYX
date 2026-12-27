import SwiftUI

// MARK: - ManagePostsView

/// View for browsing, searching, filtering by date, and deleting posts
/// (single, bulk-selected, or "nuclear" delete-all) for a given account.
struct ManagePostsView: View {
    let did: String
    @State private var viewModel: ManagePostsViewModel
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var internalListStore: InternalListStore
    @Environment(\.dismiss) private var dismiss

    init(did: String) {
        self.did = did
        _viewModel = State(wrappedValue: ManagePostsViewModel(did: did))
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            Group {
                if viewModel.isLoading, viewModel.posts.isEmpty {
                    LoadingPanel(message: loc("profile.posts.loading"))
                } else if let error = viewModel.errorMessage, viewModel.posts.isEmpty {
                    ContentUnavailableView(
                        loc("profile.manage_posts.error_title"),
                        systemImage: "exclamationmark.bubble",
                        description: Text(error)
                    )
                } else if viewModel.posts.isEmpty {
                    ContentUnavailableView(
                        loc("profile.posts.empty"),
                        systemImage: "bubble.left",
                        description: Text(loc: "profile.manage_posts.empty_hint")
                    )
                } else {
                    listContent
                }
            }
            .pageTitle(loc("profile.manage_posts.title"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if viewModel.isSelecting {
                        Button(
                            viewModel.selectedURIs.count == viewModel.sortedFilteredPosts.count
                                ? loc("profile.manage_posts.deselect_all")
                                : loc("profile.manage_posts.select_all")
                        ) {
                            if viewModel.selectedURIs.count == viewModel.sortedFilteredPosts.count {
                                viewModel.deselectAll()
                            } else {
                                viewModel.selectAllFiltered()
                            }
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if viewModel.isSelecting {
                            Button {
                                viewModel.exitSelectMode()
                            } label: {
                                Label { Text(loc("actions.cancel")) } icon: { Image(systemName: "xmark") }
                            }
                        } else {
                            Button {
                                viewModel.isSelecting = true
                            } label: {
                                Label { Text(loc("profile.manage_posts.select")) } icon: { Image(systemName: "checkmark.circle") }
                            }
                        }

                        Divider()

                        Button(role: .destructive) {
                            viewModel.nuclearDeleteLevel = 1
                        } label: {
                            Label { Text(loc("profile.manage_posts.delete_all")) } icon: { Image(systemName: "exclamationmark.triangle.fill") }
                        }
                        .disabled(viewModel.posts.isEmpty)
                    } label: {
                        Image(systemName: "ellipsis")
                            .font(.body.weight(.semibold))
                    }
                    .accessibilityLabel(loc("rel.more_actions"))
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
            .confirmationDialog(
                loc("post.delete.confirm"),
                isPresented: .init(
                    get: { viewModel.pendingDeleteEntry != nil },
                    set: {
                        if !$0 {
                            viewModel.pendingDeleteEntry = nil
                        }
                    }
                ),
                titleVisibility: .visible,
                presenting: viewModel.pendingDeleteEntry
            ) { entry in
                Button(loc("post.delete"), role: .destructive) {
                    Task {
                        guard let account = accountStore.activeAccount,
                              let password = accountStore.appPassword(for: account) else { return }
                        await viewModel.deletePost(entry, account: account, appPassword: password, using: container.liveClient)
                    }
                }
                Button(loc("actions.cancel"), role: .cancel) {}
            } message: { _ in
                Text(loc: "post.delete.message")
            }
            .confirmationDialog(
                loc("profile.manage_posts.bulk_confirm")
                    .replacingOccurrences(of: "{n}", with: "\(viewModel.selectedURIs.count)"),
                isPresented: $viewModel.showBulkConfirm,
                titleVisibility: .visible
            ) {
                Button(
                    loc("profile.manage_posts.delete_selected").replacingOccurrences(of: "{n}", with: "\(viewModel.selectedURIs.count)"),
                    role: .destructive
                ) {
                    Task {
                        guard let account = accountStore.activeAccount,
                              let password = accountStore.appPassword(for: account) else { return }
                        await viewModel.deleteSelectedPosts(account: account, appPassword: password, using: container.liveClient)
                    }
                }
                Button(loc("actions.cancel"), role: .cancel) {}
            } message: {
                Text(loc: "profile.manage_posts.bulk_confirm_msg")
            }
            .confirmationDialog(
                loc("profile.manage_posts.nuclear.title"),
                isPresented: .init(
                    get: { viewModel.nuclearDeleteLevel == 1 },
                    set: {
                        if !$0 {
                            viewModel.nuclearDeleteLevel = 0
                        }
                    }
                ),
                titleVisibility: .visible
            ) {
                Button(loc("profile.manage_posts.nuclear.confirm_1"), role: .destructive) {
                    viewModel.nuclearDeleteLevel = 2
                }
                Button(loc("actions.cancel"), role: .cancel) {
                    viewModel.nuclearDeleteLevel = 0
                }
            } message: {
                Text(loc: "profile.manage_posts.nuclear.desc_1")
            }
            .confirmationDialog(
                loc("profile.manage_posts.nuclear.title"),
                isPresented: .init(
                    get: { viewModel.nuclearDeleteLevel == 2 },
                    set: {
                        if !$0 {
                            viewModel.nuclearDeleteLevel = 0
                        }
                    }
                ),
                titleVisibility: .visible
            ) {
                Button(loc("profile.manage_posts.nuclear.confirm_2"), role: .destructive) {
                    viewModel.nuclearDeleteLevel = 3
                }
                Button(loc("actions.cancel"), role: .cancel) {
                    viewModel.nuclearDeleteLevel = 0
                }
            } message: {
                Text(loc: "profile.manage_posts.nuclear.desc_2")
            }
            .confirmationDialog(
                loc("profile.manage_posts.nuclear.title"),
                isPresented: .init(
                    get: { viewModel.nuclearDeleteLevel == 3 },
                    set: {
                        if !$0 {
                            viewModel.nuclearDeleteLevel = 0
                        }
                    }
                ),
                titleVisibility: .visible
            ) {
                Button(loc("profile.manage_posts.nuclear.confirm_3"), role: .destructive) {
                    viewModel.nuclearDeleteLevel = 0
                    Task {
                        guard let account = accountStore.activeAccount,
                              let password = accountStore.appPassword(for: account) else { return }
                        await viewModel.deleteAllPosts(account: account, appPassword: password, using: container.liveClient)
                    }
                }
                Button(loc("actions.cancel"), role: .cancel) {
                    viewModel.nuclearDeleteLevel = 0
                }
            } message: {
                Text(loc: "profile.manage_posts.nuclear.desc_3")
            }
            .overlay {
                if viewModel.isDeleting, let progress = viewModel.deleteProgress {
                    deleteProgressOverlay(progress: progress)
                }
            }
            .task {
                guard let account = accountStore.activeAccount,
                      let password = accountStore.appPassword(for: account) else { return }
                await viewModel.loadPosts(account: account, appPassword: password, using: container.liveClient)
            }
        }
    }

    /// Main list with search, date filter, bulk/nuclear delete, and posts.
    private var listContent: some View {
        List {
            dateFilterSection

            ForEach(viewModel.sortedFilteredPosts, id: \.post.uri) { entry in
                postRow(for: entry)
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            viewModel.pendingDeleteEntry = entry
                        } label: {
                            Label { Text(loc("post.delete")) } icon: { Image(systemName: "trash") }
                        }
                    }
                    .onTapGesture {
                        if viewModel.isSelecting {
                            if viewModel.selectedURIs.contains(entry.post.uri) {
                                viewModel.selectedURIs.remove(entry.post.uri)
                            } else {
                                viewModel.selectedURIs.insert(entry.post.uri)
                            }
                        }
                    }
                    .listRowBackground(
                        viewModel.isSelecting && viewModel.selectedURIs.contains(entry.post.uri)
                            ? Color.skyPrimary.opacity(0.10)
                            : Color.clear
                    )
                    .opacity(viewModel.isSelecting && !viewModel.selectedURIs.contains(entry.post.uri) ? 0.65 : 1)
            }
            .postInfiniteScroll(
                entry: viewModel.sortedFilteredPosts.last ?? viewModel.posts.first!,
                entries: viewModel.sortedFilteredPosts,
                hasMore: viewModel.hasMore,
                isLoadingMore: viewModel.isLoadingMore,
                loadMore: {
                    guard let account = accountStore.activeAccount,
                          let password = accountStore.appPassword(for: account) else { return }
                    await viewModel.loadMore(account: account, appPassword: password, using: container.liveClient)
                }
            )

            if viewModel.isLoadingMore {
                HStack {
                    Spacer()
                    ProgressView()
                        .scaleEffect(0.8)
                    Spacer()
                }
                .listRowSeparator(.hidden)
            }

            if !viewModel.hasMore, !viewModel.posts.isEmpty {
                Text(loc: "profile.posts.end")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $viewModel.searchText, prompt: Text(loc("profile.manage_posts.search")))
        .safeAreaInset(edge: .bottom) {
            if viewModel.isSelecting {
                selectionBar
            }
        }
        .refreshable {
            guard let account = accountStore.activeAccount,
                  let password = accountStore.appPassword(for: account) else { return }
            await viewModel.refresh(account: account, appPassword: password, using: container.liveClient)
        }
        .environment(\.editMode, .constant(viewModel.isSelecting ? .active : .inactive))
    }

    // MARK: - Date Filter

    /// True while a custom from/to range is active (no preset chip selected).
    private var isCustomRangeActive: Bool {
        viewModel.relativeDateFilter == nil && (viewModel.fromDate != nil || viewModel.toDate != nil)
    }

    /// Shiny preset date chips plus a custom-range chip; date pickers appear below when active.
    private var dateFilterSection: some View {
        Section {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(ManagePostsViewModel.RelativeDateOption.allCases, id: \.self) { option in
                        filterChip(
                            title: loc(option.label),
                            isActive: viewModel.relativeDateFilter == option
                        ) {
                            withAnimation(.snappy(duration: 0.2)) {
                                if viewModel.relativeDateFilter == option {
                                    viewModel.relativeDateFilter = nil
                                    viewModel.fromDate = nil
                                    viewModel.toDate = nil
                                } else {
                                    viewModel.relativeDateFilter = option
                                    viewModel.fromDate = option.dateFrom
                                    viewModel.toDate = option == .allTime ? nil : Date()
                                }
                            }
                        }
                    }

                    filterChip(
                        title: loc("profile.manage_posts.custom_range"),
                        isActive: isCustomRangeActive
                    ) {
                        withAnimation(.snappy(duration: 0.2)) {
                            if isCustomRangeActive {
                                viewModel.fromDate = nil
                                viewModel.toDate = nil
                            } else {
                                viewModel.relativeDateFilter = nil
                                viewModel.fromDate = Calendar.current.date(byAdding: .month, value: -1, to: Date())
                                viewModel.toDate = Date()
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
                .padding(.horizontal, 2)
            }

            if viewModel.fromDate != nil || viewModel.toDate != nil {
                dateFilterPickers
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    /// Capsule chip: brand-blue gradient wash + rim when active, quiet fill otherwise.
    private func filterChip(title: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(isActive ? .semibold : .medium))
                .foregroundStyle(isActive ? Color.white : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background {
                    if isActive {
                        Capsule(style: .continuous).fill(
                            LinearGradient(
                                colors: [Color.skyPrimary, Color.skyAccent],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                    } else {
                        Capsule(style: .continuous).fill(Color(.tertiarySystemFill))
                    }
                }
                .overlay {
                    Capsule(style: .continuous)
                        .strokeBorder(isActive ? Color.white.opacity(0.25) : Color.primary.opacity(0.08), lineWidth: 0.5)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    /// Bottom action bar shown while selecting: selection count plus the destructive bulk-delete
    /// action. The "delete all" option lives in the top-right menu.
    private var selectionBar: some View {
        HStack(spacing: 12) {
            Text("\(viewModel.selectedURIs.count)")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.skyPrimary.opacity(0.16)))
                .foregroundStyle(Color.skyPrimary)
                .accessibilityHidden(true)

            Button(role: .destructive) {
                viewModel.showBulkConfirm = true
            } label: {
                Label {
                    Text(
                        loc("profile.manage_posts.delete_selected")
                            .replacingOccurrences(of: "{n}", with: "\(viewModel.selectedURIs.count)")
                    )
                } icon: {
                    Image(systemName: "trash")
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.errorRed)
            .disabled(viewModel.selectedURIs.isEmpty)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }

    /// From/to date pickers for custom date range filtering.
    private var dateFilterPickers: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(loc("profile.posts.from_date"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                DatePicker(
                    "",
                    selection: Binding(
                        get: { viewModel.fromDate ?? Date() },
                        set: {
                            viewModel.fromDate = $0
                            viewModel.relativeDateFilter = nil
                        }
                    ),
                    in: ...Date(),
                    displayedComponents: .date
                )
                .labelsHidden()
                .datePickerStyle(.compact)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(loc("profile.posts.to_date"))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                DatePicker(
                    "",
                    selection: Binding(
                        get: { viewModel.toDate ?? Date() },
                        set: {
                            viewModel.toDate = $0
                            viewModel.relativeDateFilter = nil
                        }
                    ),
                    in: ...Date(),
                    displayedComponents: .date
                )
                .labelsHidden()
                .datePickerStyle(.compact)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .padding(.bottom, 2)
    }

    /// A single post row with optional selection checkbox.
    private func postRow(for entry: RichFeedEntry) -> some View {
        let isSelected = viewModel.selectedURIs.contains(entry.post.uri)
        let authorCB = makeAuthorCallbacks(author: entry.post.author, accountStore: accountStore, blueskyClient: container.liveClient, internalListStore: internalListStore)
        return HStack(spacing: 12) {
            if viewModel.isSelecting {
                // Pure visual marker — the row-level tap gesture toggles the selection so a tap
                // anywhere in the row (including on the marker) toggles exactly once.
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.skyPrimary : Color(.tertiaryLabel))
                    .frame(width: 26, height: 26)
                    .accessibilityHidden(true)
            }

            PostRowView(
                entry: entry,
                style: .compact,
                callbacks: PostRowCallbacks(
                    onCopy: { UIPasteboard.general.string = entry.post.safeRecord.text },
                    onBlockAuthor: authorCB.onBlock,
                    onAddAuthorToList: authorCB.onAddToList,
                    isLiked: entry.post.isLikedByMe,
                    isReposted: entry.post.isRepostedByMe
                )
            )
        }
    }

    /// Modal overlay showing deletion progress with a progress bar.
    private func deleteProgressOverlay(progress: (current: Int, total: Int)) -> some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
            VStack(spacing: 14) {
                Image(systemName: "trash.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Color.errorRed)
                    .padding(10)
                    .background(Circle().fill(Color.errorRed.opacity(0.14)))

                Text(
                    loc("profile.manage_posts.deleting")
                        .replacingOccurrences(of: "{n}", with: "\(progress.current)")
                        .replacingOccurrences(of: "{total}", with: "\(progress.total)")
                )
                .font(.subheadline.weight(.semibold))
                .multilineTextAlignment(.center)

                if progress.total > 0 {
                    let fraction = Double(progress.current) / Double(max(progress.total, 1))
                    ProgressView(value: fraction)
                        .progressViewStyle(.linear)
                        .tint(Color.errorRed)
                        .frame(width: 200)
                    Text("\(Int((fraction * 100).rounded())) %")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                } else {
                    ProgressView()
                }
            }
            .padding(22)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
        }
    }
}
