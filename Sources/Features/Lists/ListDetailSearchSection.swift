import SwiftUI

extension ListDetailView {
    // MARK: - ListSearchSection

    /// Section for searching Bluesky actors and adding them to the list,
    /// with bulk-select and import/export tooling.
    struct ListSearchSection: View {
        @ObservedObject var viewModel: ListDetailViewModel
        @ObservedObject var batchState: ListBatchProgressState
        @Binding var searchQuery: String
        let isSearching: Bool
        let currentList: BlueskyList
        let account: AppAccount
        let appPassword: String
        @Binding var isShowingImportSheet: Bool
        @Binding var isShowingImportFilePicker: Bool
        let exportFileURL: URL?
        let syncSnapshot: () -> Void

        @EnvironmentObject var accountStore: AccountStore
        @EnvironmentObject var container: BlueskyServiceContainerWrapper
        @EnvironmentObject var workspaceStore: ModerationWorkspaceStore
        @EnvironmentObject private var localizationManager: LocalizationManager

        // MARK: - Body

        var body: some View {
            searchSection
        }

        @FocusState private var searchFieldFocused: Bool

        /// The main search UI with results, bulk-add toolbar, and workflow tools.
        private var searchSection: some View {
            Section {
                VStack(alignment: .leading, spacing: RulyxSpacing.sm) {
                    HStack(spacing: RulyxSpacing.xs + 1) {
                        Image(systemName: "magnifyingglass")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        TextField(loc("list.search.placeholder"), text: $searchQuery)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityLabel(loc("list.search.field.label"))
                            .focused($searchFieldFocused)
                            .font(.subheadline)
                        if isSearching {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                    .padding(.horizontal, RulyxSpacing.sm + 2)
                    .padding(.vertical, RulyxSpacing.xs + 1)
                    .frame(minHeight: 40)
                    .background(Color.rulyxInset, in: RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                            .strokeBorder(Color.rulyxCardBorder, lineWidth: 1)
                    )

                    if !viewModel.searchResults.isEmpty || viewModel.hasMoreSearchResults {
                        Text(viewModel.searchResultSummary)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(RulyxSpacing.md)
                .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                if !viewModel.searchResults.isEmpty {
                    bulkAddToolbar
                }

                if viewModel.isSearching {
                    LoadingPanel(message: loc("list.search.searching"))
                } else if !searchQuery.isEmpty, searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 {
                    EmptyStatePanel(
                        title: loc("list.search.keep_typing"),
                        message: loc("list.search.keep_typing_desc")
                    )
                } else if !viewModel.searchResults.isEmpty {
                    ForEach(viewModel.searchResults) { actor in
                        ActorSearchResultRow(
                            actor: actor,
                            isSelected: viewModel.isSelectedForBulkAdd(actor),
                            isAdding: viewModel.isAdding(actor)
                        ) {
                            viewModel.toggleSearchSelection(for: actor)
                        } addAction: {
                            Task {
                                await viewModel.add(
                                    actor: actor,
                                    to: currentList,
                                    account: account,
                                    appPassword: appPassword,
                                    using: container.liveClient
                                )
                                syncSnapshot()
                            }
                        }
                        .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                    }

                    if viewModel.isLoadingMoreSearchResults {
                        HStack(spacing: RulyxSpacing.xs) {
                            ProgressView()
                                .controlSize(.small)
                            Text(loc("list.search.loading_more"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .listRowSeparator(.hidden)
                    } else if viewModel.hasMoreSearchResults {
                        Button {
                            Task {
                                await viewModel.loadMoreSearchResults(
                                    account: account,
                                    appPassword: appPassword,
                                    using: container.liveClient
                                )
                            }
                        } label: {
                            Text(loc("list.search.load_more"))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Color.skyPrimary)
                                .frame(maxWidth: .infinity, minHeight: 40)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(loc("list.search.load_more.label"))
                        .accessibilityHint(loc("list.search.load_more.hint"))
                    }
                } else if !searchQuery.isEmpty, !viewModel.isSearching {
                    if let errorMsg = viewModel.searchErrorMessage {
                        RulyxBanner(message: errorMsg, style: .error, actionTitle: loc("actions.retry")) {
                            Task {
                                await viewModel.search(
                                    query: searchQuery,
                                    account: account,
                                    appPassword: appPassword,
                                    using: container.liveClient
                                )
                            }
                        }
                        .listRowSeparator(.hidden)
                    } else {
                        EmptyStatePanel(
                            title: loc("list.search.no_results"),
                            message: loc("list.search.no_results_desc")
                        )
                    }
                }
            } header: {
                RulyxSectionHeader(loc("list.search.section"))
            }
            .listRowBackground(Color.rulyxCard)
        }

        /// Select all / clear selection and bulk-add controls.
        private var bulkAddToolbar: some View {
            VStack(alignment: .leading, spacing: RulyxSpacing.sm) {
                HStack(spacing: RulyxSpacing.xs) {
                    Button(viewModel.selectedSearchActorIDs.count == viewModel.searchResults.count && !viewModel.searchResults.isEmpty ? loc("list.search.clear_selection") : loc("list.search.select_all")) {
                        if viewModel.selectedSearchActorIDs.count == viewModel.searchResults.count, !viewModel.searchResults.isEmpty {
                            viewModel.clearSearchSelection()
                        } else {
                            viewModel.selectAllSearchResults()
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .buttonStyle(.plain)
                    .disabled(batchState.isPerformingBulkAction)
                    .accessibilityHint(viewModel.selectedSearchActorIDs.count == viewModel.searchResults.count && !viewModel.searchResults.isEmpty ? loc("list.search.deselect_all.hint") : loc("list.search.select_all.hint"))

                    Spacer(minLength: RulyxSpacing.xxs)

                    if !viewModel.selectedSearchActorIDs.isEmpty {
                        Text(verbatim: loc("list.search.selected").replacingOccurrences(of: "{count}", with: "\(viewModel.selectedSearchActorIDs.count)"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                }

                Button {
                    Task {
                        await viewModel.bulkAddSelectedActors(
                            to: currentList,
                            account: account,
                            appPassword: appPassword,
                            using: container.liveClient
                        )
                        syncSnapshot()
                    }
                } label: {
                    Label { Text(loc("list.search.add_selected")) } icon: { Image(systemName: "person.crop.circle.badge.plus") }
                }
                .buttonStyle(.rulyxPrimary)
                .disabled(viewModel.selectedSearchActorIDs.isEmpty || batchState.isPerformingBulkAction)
                .accessibilityHint(loc("list.search.add_selected.hint"))
            }
            .listRowBackground(Color.rulyxCard)
        }

        /// Import from paste, file, or export as CSV.
        private var workflowToolsSection: some View {
            DisclosureGroup(loc("list.search.tools")) {
                Button {
                    isShowingImportSheet = true
                } label: {
                    Label { Text(loc: "list.search.paste") } icon: { Image(systemName: "square.and.pencil") }
                }
                .accessibilityLabel(loc("list.search.paste.label"))
                .accessibilityHint(loc("list.search.paste.hint"))

                Button {
                    isShowingImportFilePicker = true
                } label: {
                    Label { Text(loc: "list.search.import_file") } icon: { Image(systemName: "arrow.down.doc") }
                }
                .accessibilityLabel(loc("list.search.import_file.label"))
                .accessibilityHint(loc("list.search.import_file.hint"))

                if let exportFileURL {
                    ShareLink(item: exportFileURL) {
                        Label { Text(loc: "list.search.export_csv") } icon: { Image(systemName: "arrow.down.doc") }
                    }
                    .accessibilityLabel(loc("list.search.export_csv.label"))
                    .accessibilityHint(loc("list.search.export_csv.hint"))
                }
            }
        }
    }
}
