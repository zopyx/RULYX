import SwiftUI
import UniformTypeIdentifiers

/// Detail view for a single Bluesky list — shows members, allows searching,
/// importing, exporting, bulk operations (add/remove/block/mute/transfer),
/// comparison with other lists, and snapshots.
struct ListDetailView: View {
    let onListUpdated: ((BlueskyList) -> Void)?
    let onListDeleted: ((BlueskyList) -> Void)?

    @EnvironmentObject var accountStore: AccountStore
    @EnvironmentObject var container: BlueskyServiceContainerWrapper
    @EnvironmentObject var workspaceStore: ModerationWorkspaceStore
    @StateObject var viewModel = ListDetailViewModel()
    @StateObject var batchState = ListBatchProgressState()
    @State var currentList: BlueskyList
    @State var searchQuery = ""
    @State var memberSearchQuery = ""
    @State var importState = ImportState()
    @State var comparisonState = ComparisonState()
    @State var exportState = ExportState()
    @State private var isShowingDeleteConfirmation = false
    @State private var shareFileURL: URL?
    @State private var imagePreview: ImagePreviewCollection?
    @State private var isExporting = false
    @State private var exportProgressMessage: String?
    @State private var exportProgressFraction: Double?
    @State private var showExportCompleteToast = false
    @State private var ownerActor: BlueskyActor?
    @State var isSubscribing = false
    @State var isSubscribedToModerationList = false
    @State var subscribeError: String?
    @State private var reportEvidenceText = ""
    @State private var selectedReportReason = ModerationReportReasonType.simplifiedDefault
    @State private var isShowingReportSheet = false
    @State private var isReportingList = false
    @State private var isSearching = false
    @State private var showAIScreen = false
    @Environment(\.dismiss) private var dismiss

    // MARK: - Computed properties

    /// Extracts the list owner's DID from the list AT URI
    /// (`at://<did>/app.bsky.graph.list/<rkey>`).
    private var ownerDID: String? {
        guard currentList.id.hasPrefix("at://") else { return nil }
        let rest = currentList.id.dropFirst("at://".count)
        guard let did = rest.split(separator: "/").first, !did.isEmpty else { return nil }
        return String(did)
    }

    /// Whether the current account owns this list and can edit/delete it.
    var isOwnedList: Bool {
        guard let activeDID = accountStore.activeAccount?.did else { return false }
        return currentList.id.hasPrefix("at://\(activeDID)")
    }

    private var listTitleWithMemberCount: String {
        "\(currentList.name) (\(viewModel.memberCount ?? viewModel.members.count))"
    }

    init(list: BlueskyList, onListUpdated: ((BlueskyList) -> Void)? = nil, onListDeleted: ((BlueskyList) -> Void)? = nil) {
        self.onListUpdated = onListUpdated
        self.onListDeleted = onListDeleted
        _currentList = State(initialValue: list)
    }

    @EnvironmentObject private var localizationManager: LocalizationManager

    // MARK: - Body

    var body: some View {
        rootContent
            .navigationTitle("")
            .toolbar(content: toolbarContent)
            .sheet(isPresented: $showAIScreen) {
                let actors = viewModel.members.map { member in
                    ScreenableActor(
                        id: member.actor.did,
                        displayName: member.actor.displayName ?? member.actor.handle,
                        handle: member.actor.handle,
                        description: member.actor.description
                    )
                }
                AIBatchScreenView(actors: actors)
                    .environmentObject(localizationManager)
            }
            .sheet(isPresented: $importState.isShowingEditSheet) {
                if let account = accountStore.activeAccount,
                   let appPassword = accountStore.appPassword(for: account)
                {
                    ListMetadataSheet(
                        mode: .edit(list: currentList, isSaving: viewModel.isUpdatingMetadata)
                    ) { title, description, _ in
                        Task {
                            if let updatedList = await viewModel.updateMetadata(
                                for: currentList,
                                title: title,
                                description: description,
                                account: account,
                                appPassword: appPassword,
                                using: container.liveClient
                            ) {
                                currentList = updatedList
                                onListUpdated?(updatedList)
                                importState.isShowingEditSheet = false
                            }
                        }
                    }
                }
            }
            .sheet(isPresented: $importState.isShowingImportSheet, content: importSheetContent)
            .sheet(isPresented: importPreviewPresentedBinding, content: importPreviewSheetContent)
            .sheet(isPresented: $isShowingReportSheet) {
                if let account = accountStore.activeAccount,
                   let appPassword = accountStore.appPassword(for: account)
                {
                    SimplifiedReportSheet(
                        title: loc("actions.report"),
                        selectedReason: $selectedReportReason,
                        evidenceText: $reportEvidenceText,
                        isSubmitting: isReportingList,
                        makeSupportDraft: makeListSupportDraft,
                        onCancel: {
                            isShowingReportSheet = false
                        },
                        onSubmit: {
                            isShowingReportSheet = false
                            Task {
                                await reportCurrentList(account: account, appPassword: appPassword)
                            }
                        }
                    )
                }
            }
            .fileImporter(
                isPresented: $importState.isShowingImportFilePicker,
                allowedContentTypes: [.plainText, .commaSeparatedText]
            ) { result in
                handleImportedFile(result)
            }
            .fullScreenCover(item: $imagePreview) { preview in
                ImageCarouselView(urls: preview.urls, initialIndex: preview.initialIndex) {
                    imagePreview = nil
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
            .alert(Text(loc: "list.detail.alert_title"), isPresented: .constant(viewModel.errorMessage != nil), actions: {
                Button(loc("actions.ok")) {
                    viewModel.errorMessage = nil
                }
                .accessibilityHint(loc("list.detail.dismiss_error.hint"))
                .accessibilityInputLabels([loc("actions.ok")])
            }, message: {
                Text(viewModel.errorMessage ?? "")
            })
            .alert(
                viewModel.bulkActionResult?.operation.title ?? loc("list.detail.bulk_update"),
                isPresented: bulkResultPresentedBinding
            ) {
                Button(loc("actions.ok")) {
                    viewModel.bulkActionResult = nil
                }
                .accessibilityHint(loc("list.detail.dismiss_bulk.hint"))

                if let account = accountStore.activeAccount,
                   let appPassword = accountStore.appPassword(for: account),
                   let result = viewModel.bulkActionResult,
                   !result.failures.isEmpty
                {
                    Button(loc("list.detail.retry_failed")) {
                        Task {
                            await viewModel.retryFailures(
                                from: result,
                                currentList: currentList,
                                comparisonList: comparisonList,
                                account: account,
                                appPassword: appPassword,
                                using: container.liveClient
                            )
                            syncSnapshot()
                        }
                    }
                    .accessibilityHint(loc("list.detail.retry_failed.hint"))
                }
            } message: {
                if let result = viewModel.bulkActionResult {
                    Text(bulkActionMessage(for: result))
                }
            }
            .confirmationDialog(
                Text(loc: "list.detail.delete_confirm"),
                isPresented: $isShowingDeleteConfirmation,
                titleVisibility: .visible
            ) {
                Button(loc("actions.delete"), role: .destructive) {
                    if let account = accountStore.activeAccount,
                       let appPassword = accountStore.appPassword(for: account)
                    {
                        Task {
                            do {
                                try await container.list.deleteList(
                                    list: currentList,
                                    account: account,
                                    appPassword: appPassword
                                )
                                onListDeleted?(currentList)
                                dismiss()
                            } catch {
                                viewModel.errorMessage = AppError.userMessage(from: error)
                            }
                        }
                    }
                }
                .accessibilityHint(loc("list.detail.delete_list.hint"))
                .accessibilityInputLabels([loc("actions.delete")])
                Button(loc("actions.cancel"), role: .cancel) {}
                    .accessibilityHint(loc("list.detail.cancel_delete.hint"))
                    .accessibilityInputLabels([loc("actions.cancel")])
            } message: {
                Text(loc: "list.detail.delete_message")
            }
            .onChange(of: viewModel.bulkActionResult) { _, newResult in
                guard let newResult else { return }
                let entry = ModerationOperationLogEntry(
                    title: newResult.operation.title,
                    summary: newResult.summaryText,
                    succeededHandles: newResult.succeededActors.map(\.handle),
                    failedHandles: newResult.failures.map(\.actor.handle)
                )
                workspaceStore.recordOperation(entry)
            }
    }

    // MARK: - Root content

    private var rootContent: some View {
        Group {
            if let account = accountStore.activeAccount,
               let appPassword = accountStore.appPassword(for: account)
            {
                content(account: account, appPassword: appPassword)
            } else {
                EmptyStatePanel(
                    title: loc("list.detail.missing_creds"),
                    message: loc("list.detail.missing_creds.desc"),
                    systemImage: "key.slash"
                )
            }
        }
        .onChange(of: memberSearchQuery) { _, newQuery in
            viewModel.updateMemberFilter(newQuery)
        }
        .onChange(of: viewModel.members) { _, _ in
            exportState.cachedExportFileURL = nil
        }
        .onChange(of: viewModel.comparisonReport) { _, _ in
            exportState.cachedDiffExportFileURL = nil
        }
        .overlay(alignment: .bottom) {
            if showExportCompleteToast {
                Text(loc("list.export.complete"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, RulyxSpacing.md + 2)
                    .padding(.vertical, RulyxSpacing.xs + 1)
                    .background(Color.successGreen, in: Capsule(style: .continuous))
                    .padding(.bottom, RulyxSpacing.lg)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                    .onAppear {
                        Task {
                            try? await Task.sleep(for: .seconds(2))
                            withAnimation(.easeOut(duration: 0.3)) {
                                showExportCompleteToast = false
                            }
                        }
                    }
            }
        }
    }

    // MARK: - Toolbar

    /// Single overflow menu in the top-right corner: the modern iOS pattern of one `ellipsis`
    /// control that groups edit, AI screening, exports, refresh and delete, instead of a row of
    /// five separate toolbar icons.
    @ToolbarContentBuilder
    private func toolbarContent() -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            listActionsMenu
        }
    }

    private var listActionsMenu: some View {
        Menu {
            if isOwnedList {
                Button {
                    importState.isShowingEditSheet = true
                } label: {
                    Label { Text(loc: "list.detail.edit") } icon: { Image(systemName: "pencil") }
                }
                .accessibilityHint(loc("list.detail.edit_list.hint"))
            }

            if !viewModel.members.isEmpty {
                Button { showAIScreen = true } label: {
                    Label { Text(loc: "ai.screen.title") } icon: { Image(systemName: "brain") }
                }
            }

            Menu {
                Button {
                    isExporting = true
                    Task { await exportList(format: .csv) }
                } label: {
                    Label { Text(loc("list.search.export_csv_all")) } icon: { Image(systemName: "tablecells") }
                }

                Button {
                    isExporting = true
                    Task { await exportList(format: .json) }
                } label: {
                    Label { Text(loc("list.search.export_json_all")) } icon: { Image(systemName: "curlybraces") }
                }

                Button {
                    isExporting = true
                    Task { await exportList(format: .xlsx) }
                } label: {
                    Label { Text(loc("list.export.excel")) } icon: { Image(systemName: "square.grid.3x3") }
                }

                Button {
                    isExporting = true
                    Task { await exportList(format: .ods) }
                } label: {
                    Label { Text(loc("list.export.ods")) } icon: { Image(systemName: "square.grid.3x3.fill") }
                }
            } label: {
                Label { Text(loc("lists.export.title")) } icon: { Image(systemName: "square.and.arrow.up") }
            }
            .disabled(isExporting)

            Button {
                Task {
                    guard let account = accountStore.activeAccount,
                          let appPassword = accountStore.appPassword(for: account) else { return }
                    await reloadListContext(account: account, appPassword: appPassword)
                }
            } label: {
                Label { Text(loc("list.detail.refresh")) } icon: { Image(systemName: "arrow.clockwise") }
            }
            .disabled(isExporting || accountStore.activeAccount == nil)

            if isOwnedList {
                Divider()
                Button(role: .destructive) {
                    isShowingDeleteConfirmation = true
                } label: {
                    Label { Text(loc("list.detail.delete")) } icon: { Image(systemName: "trash") }
                }
                .accessibilityHint(loc("list.detail.delete_list.hint"))
            }
        } label: {
            menuLabel
        }
        .accessibilityLabel(exportProgressMessage ?? loc("list.detail.more_actions"))
        .disabled(isExporting)
    }

    /// The overflow button shows a small progress indicator while an export is running.
    @ViewBuilder private var menuLabel: some View {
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

    // MARK: - Sheets

    private func importSheetContent() -> some View {
        ImportHandlesSheet { rawInput in
            if let account = accountStore.activeAccount,
               let appPassword = accountStore.appPassword(for: account)
            {
                Task {
                    await viewModel.prepareImportPreview(
                        from: rawInput,
                        sourceDescription: loc("list.import.pasted_input"),
                        account: account,
                        appPassword: appPassword,
                        using: container.liveClient
                    )
                }
            }
        }
    }

    @ViewBuilder
    private func importPreviewSheetContent() -> some View {
        if let importPreview = viewModel.importPreview,
           let account = accountStore.activeAccount,
           let appPassword = accountStore.appPassword(for: account)
        {
            ImportPreviewSheet(
                preview: importPreview,
                isImporting: viewModel.isImportingHandles || viewModel.isPreparingImportPreview
            ) {
                viewModel.discardImportPreview()
            } importAction: {
                Task {
                    await viewModel.commitImportPreview(
                        to: currentList,
                        account: account,
                        appPassword: appPassword,
                        using: container.liveClient
                    )
                    syncSnapshot()
                }
            }
        }
    }

    // MARK: - Content

    private func content(account: AppAccount, appPassword: String) -> some View {
        List {
            ListDetailHeaderSection(
                currentList: currentList,
                title: listTitleWithMemberCount,
                isOwnedList: isOwnedList,
                ownerActor: ownerActor,
                ownerDID: ownerDID,
                imagePreview: $imagePreview
            )

            Section {
                NavigationLink {
                    ListTimelineView(list: currentList)
                        .environmentObject(accountStore)
                } label: {
                    RulyxListRow(
                        title: loc("list.timeline.link"),
                        systemImage: "clock.arrow.circlepath",
                        tint: .skyPrimary,
                        showsChevron: false
                    )
                }
                .buttonStyle(.plain)
            }
            .listRowBackground(Color.rulyxCard)
            .listRowSeparator(.hidden)

            if !isOwnedList {
                ListDetailSubscribeSection(
                    currentList: currentList,
                    isSubscribed: $isSubscribedToModerationList,
                    subscribeError: $subscribeError,
                    isSubscribing: $isSubscribing,
                    account: account,
                    appPassword: appPassword
                )

                Section {
                    Button(role: .destructive) {
                        selectedReportReason = .simplifiedDefault
                        reportEvidenceText = ""
                        isShowingReportSheet = true
                    } label: {
                        RulyxListRow(
                            title: loc("actions.report"),
                            systemImage: "exclamationmark.shield",
                            showsChevron: false,
                            isDestructive: true
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isReportingList)
                }
                .listRowBackground(Color.rulyxCard)
                .listRowSeparator(.hidden)
            }

            BatchProgressSection(batchState: batchState, viewModel: viewModel)

            if isOwnedList {
                ListSearchSection(
                    viewModel: viewModel,
                    batchState: batchState,
                    searchQuery: $searchQuery,
                    isSearching: isSearching,
                    currentList: currentList,
                    account: account,
                    appPassword: appPassword,
                    isShowingImportSheet: $importState.isShowingImportSheet,
                    isShowingImportFilePicker: $importState.isShowingImportFilePicker,
                    exportFileURL: exportFileURL,
                    syncSnapshot: { syncSnapshot() }
                )
            }

            ListMembersSection(
                viewModel: viewModel,
                batchState: batchState,
                memberSearchQuery: $memberSearchQuery,
                currentList: currentList,
                account: account,
                appPassword: appPassword,
                syncSnapshot: { syncSnapshot() }
            )
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
        .task {
            await reloadListContext(account: account, appPassword: appPassword)
        }
        .task {
            await loadOwner()
        }
        .task(id: searchQuery) {
            isSearching = true
            defer { isSearching = false }
            do {
                try await Task.sleep(for: .milliseconds(300))
            } catch {
                return
            }

            await viewModel.search(
                query: searchQuery,
                account: account,
                appPassword: appPassword,
                using: container.liveClient
            )
        }
        .refreshable {
            await reloadListContext(account: account, appPassword: appPassword)
        }
    }

    // MARK: - Bindings

    private var bulkResultPresentedBinding: Binding<Bool> {
        Binding(
            get: { viewModel.bulkActionResult != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.bulkActionResult = nil
                }
            }
        )
    }

    private var importPreviewPresentedBinding: Binding<Bool> {
        Binding(
            get: { viewModel.importPreview != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.discardImportPreview()
                }
            }
        )
    }

    // MARK: - Export

    private func exportList(format: ExportFormat) async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account)
        else {
            isExporting = false
            return
        }

        exportProgressMessage = "Processing..."
        let members: [BlueskyListMember]
        do {
            members = try await container.list.fetchListMembers(list: currentList, account: account, appPassword: appPassword)
        } catch {
            viewModel.errorMessage = AppError.userMessage(from: error)
            isExporting = false
            exportProgressMessage = nil
            return
        }

        guard !members.isEmpty else {
            isExporting = false
            exportProgressMessage = nil
            return
        }

        let dids = members.map(\.actor.did)
        _ = (dids.count + 24) / 25
        exportProgressFraction = 0
        let stats = await (try? LiveBlueskyClient.fetchProfileStats(dids: dids) { current, total in
            Task { @MainActor in
                exportProgressFraction = Double(current) / Double(total)
                exportProgressMessage = "Processing... \(current)/\(total)"
            }
        }) ?? [:]

        exportProgressMessage = "Processing..."

        let sanitizedName = currentList.name.lowercased().replacingOccurrences(of: " ", with: "-")
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(sanitizedName)-full-export.\(format.rawValue)")

        // Export strategy: CSV writes row-by-row via FileHandle (streaming).
        // JSON and spreadsheet formats build the entire payload in memory; for
        // typical list sizes (<10K members) this is negligible, so no streaming
        // complexity is warranted.
        switch format {
        case .csv:
            let header = "handle,did,display_name,followers,following,posts,description"
            FileManager.default.createFile(atPath: url.path, contents: Data((header + "\n").utf8))
            guard let handle = try? FileHandle(forWritingTo: url) else {
                isExporting = false
                exportProgressMessage = nil
                return
            }
            defer { try? handle.close() }
            for member in members {
                let s = stats[member.actor.did]
                let row = [
                    member.actor.handle.csvField,
                    member.actor.did.csvField,
                    (member.actor.displayName ?? "").csvField,
                    "\(s?.followers ?? 0)",
                    "\(s?.following ?? 0)",
                    "\(s?.posts ?? 0)",
                    (s?.description ?? "").csvField,
                ].joined(separator: ",") + "\n"
                try? handle.write(contentsOf: Data(row.utf8))
            }
        case .json:
            if let data = try? JSONSerialization.data(
                withJSONObject: members.map { member in
                    let s = stats[member.actor.did]
                    return [
                        "handle": member.actor.handle,
                        "did": member.actor.did,
                        "display_name": member.actor.displayName ?? "",
                        "description": s?.description ?? "",
                        "followers": s?.followers ?? 0,
                        "following": s?.following ?? 0,
                        "posts": s?.posts ?? 0,
                    ] as [String: Any]
                },
                options: [.prettyPrinted, .sortedKeys]
            ) {
                try? data.write(to: url, options: .atomic)
            }
        case .xlsx, .ods:
            let headers = ["handle", "did", "display_name", "followers", "following", "posts", "description"]
            let rows = members.map { member in
                let s = stats[member.actor.did]
                return [
                    member.actor.handle,
                    member.actor.did,
                    member.actor.displayName ?? "",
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
                try? xlsx.write(to: url, options: .atomic)
            } else {
                guard let ods = SpreadsheetExport.generateODS(headers: headers, rows: rows) else {
                    isExporting = false
                    exportProgressMessage = nil
                    return
                }
                try? ods.write(to: url, options: .atomic)
            }
        }

        isExporting = false
        exportProgressMessage = nil
        shareFileURL = url
        showExportCompleteToast = true
        Haptics.success()
    }

    // MARK: - Helpers

    private func generateCSV(from members: [BlueskyListMember], stats: [String: (followers: Int, following: Int, posts: Int, description: String)] = [:]) -> String {
        let header = "handle,did,display_name,followers,following,posts,description"
        let rows = members.map { member in
            let s = stats[member.actor.did]
            return [
                member.actor.handle.csvField,
                member.actor.did.csvField,
                (member.actor.displayName ?? "").csvField,
                "\(s?.followers ?? 0)",
                "\(s?.following ?? 0)",
                "\(s?.posts ?? 0)",
                (s?.description ?? "").csvField,
            ].joined(separator: ",")
        }
        return ([header] + rows).joined(separator: "\n")
    }

    private func generateJSON(from members: [BlueskyListMember], stats: [String: (followers: Int, following: Int, posts: Int, description: String)] = [:]) -> Data {
        let objects = members.map { member in
            let s = stats[member.actor.did]
            return [
                "handle": member.actor.handle,
                "did": member.actor.did,
                "display_name": member.actor.displayName ?? "",
                "description": s?.description ?? "",
                "followers": s?.followers ?? 0,
                "following": s?.following ?? 0,
                "posts": s?.posts ?? 0,
            ] as [String: Any]
        }
        return (try? JSONSerialization.data(withJSONObject: objects, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }

    private func loadOwner() async {
        if isOwnedList {
            if let account = accountStore.activeAccount {
                ownerActor = BlueskyActor(
                    did: account.did ?? account.handle,
                    handle: account.handle,
                    displayName: account.displayName,
                    avatarURL: account.avatarURL
                )
            }
            return
        }
        guard let did = ownerDID else { return }
        do {
            let actors = try await LiveBlueskyClient.fetchProfileBatch(identifiers: [did], httpClient: HTTPClient())
            ownerActor = actors.first
        } catch {
            AppLogger.performance.error("Failed to fetch list owner: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func reportCurrentList(account: AppAccount, appPassword: String) async {
        isReportingList = true
        defer { isReportingList = false }

        do {
            try await container.moderation.reportList(
                currentList,
                selectedReason: selectedReportReason,
                reason: reportEvidenceText.nilIfBlank,
                account: account,
                appPassword: appPassword
            )
        } catch {
            viewModel.errorMessage = AppError.userMessage(from: error)
        }
    }

    private func makeListSupportDraft() -> SupportEmailDraft {
        SupportEmailDraft(
            subject: "Bluesky List Report — \(currentList.name)",
            body: SupportEmailDraft.htmlBody(
                intro: "I am reporting the following Bluesky list for review.",
                fields: [
                    ("List Name", currentList.name),
                    ("List ID", currentList.id),
                    ("CID", currentList.cid ?? "—"),
                    ("Type", currentList.kind.title),
                    ("Description", currentList.description.isEmpty ? "—" : currentList.description),
                    ("Reason", selectedReportReason.localizedTitle),
                    ("Additional Details", reportEvidenceText.nilIfBlank ?? "—"),
                ],
                footer: "Evidence screenshot attached below if provided."
            )
        )
    }
}

// MARK: - Export format

extension ListDetailView {
    enum ExportFormat: String, CaseIterable {
        case csv, json, xlsx, ods
    }
}

// MARK: - State structs (consolidated from ListDetailView+State.swift)

// MARK: - State structs

extension ListDetailView {
    /// Groups export-related state into a single struct.
    struct ExportState {
        var cachedExportFileURL: URL? // Cached URL for full member CSV export
        var cachedDiffExportFileURL: URL? // Cached URL for diff/compare CSV export
    }

    /// Groups list-comparison and snapshot-related state into a single struct.
    struct ComparisonState {
        var selectedComparisonListID = "" // The list being compared against
        var snapshotSummary: ListMembershipSnapshotSummary? // Latest snapshot summary
        var selectedNewerSnapshotID: UUID? // Newer snapshot in comparison
        var selectedOlderSnapshotID: UUID? // Older snapshot in comparison
    }

    /// Groups sheet-presentation state for import/edit operations into a single struct.
    struct ImportState {
        var isShowingEditSheet = false // Edit list metadata sheet
        var isShowingImportSheet = false // Import handles sheet
        var isShowingImportFilePicker = false // File picker for import
    }
}

extension ListDetailView {
    struct BatchProgressSection: View {
        @ObservedObject var batchState: ListBatchProgressState
        let viewModel: ListDetailViewModel

        var body: some View {
            if let batchProgress = batchState.batchProgress {
                Section {
                    BatchProgressCard(
                        title: batchProgress.title,
                        completedCount: batchProgress.completedCount,
                        totalCount: batchProgress.totalCount,
                        currentHandle: batchProgress.currentHandle,
                        onCancel: { batchState.cancelBatch() }
                    )
                } header: {
                    Text(loc: "list.detail.bulk_operation")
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
