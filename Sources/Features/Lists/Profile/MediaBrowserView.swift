import AVKit
import SwiftUI

/// Browser for all media (images and videos) posted by a given user.
/// Supports scanning, filtering by image/video, multi-select, and batch
/// download to a user-chosen folder.
struct MediaBrowserView: View {
    let did: String
    let handle: String

    @StateObject private var viewModel: MediaBrowserViewModel
    @EnvironmentObject var accountStore: AccountStore
    @EnvironmentObject var container: BlueskyServiceContainerWrapper
    @Environment(\.dismiss) private var dismiss
    @State private var isShowingFolderPicker = false // Folder picker for download destination
    @State private var selectedDownloadFolder: URL?
    @State private var previewItem: MediaItem? // Full-screen preview item
    @State private var initialLoadTask: Task<Void, Never>?
    @State private var searchAccount: AppAccount?
    @State private var loadMoreTask: Task<Void, Never>?
    @State private var downloadTask: Task<Void, Never>?

    init(did: String, handle: String) {
        self.did = did
        self.handle = handle
        _viewModel = StateObject(wrappedValue: MediaBrowserViewModel(did: did))
    }

    @EnvironmentObject private var localizationManager: LocalizationManager

    // MARK: - Body

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if viewModel.isDownloading {
                    MediaDownloadProgressView(state: viewModel.downloadState) {
                        downloadTask?.cancel()
                    }
                }

                if !viewModel.items.isEmpty || viewModel.isScanning {
                    if viewModel.availableFilters.count > 1 {
                        HStack(spacing: RulyxSpacing.sm) {
                            Picker(loc("media.filter_label"), selection: $viewModel.filter) {
                                ForEach(viewModel.availableFilters, id: \.self) { f in
                                    Text(filterLabel(f, count: f == .images ? viewModel.imageCount : viewModel.videoCount))
                                        .tag(f)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(maxWidth: 260)

                            Spacer(minLength: RulyxSpacing.xxs)

                            Text(viewModel.summaryText)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            if viewModel.isScanning {
                                ProgressView()
                                    .scaleEffect(0.6)
                                Text(loc: "profile.media.scanning")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, RulyxSpacing.xs)
                        .background(Color.rulyxCard)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Color.rulyxSeparator).frame(height: 1)
                        }
                    } else {
                        HStack(spacing: 8) {
                            Text(viewModel.summaryText)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            if viewModel.isScanning {
                                ProgressView()
                                    .scaleEffect(0.6)
                                Text(loc("profile.media.scanning"))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, RulyxSpacing.xs)
                        .background(Color.rulyxCard)
                        .overlay(alignment: .bottom) {
                            Rectangle().fill(Color.rulyxSeparator).frame(height: 1)
                        }
                    }
                }

                if !viewModel.items.isEmpty {
                    Text(loc: "media.instruction")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .padding(.vertical, RulyxSpacing.xs)
                        .background(Color.rulyxCanvas)
                }

                toolbar

                Group {
                    if viewModel.isLoading, viewModel.items.isEmpty {
                        Spacer()
                        LoadingPanel(message: loc("profile.posts.loading"))
                        Spacer()
                    } else if let error = viewModel.errorMessage, viewModel.items.isEmpty {
                        if error.localizedCaseInsensitiveContains("blocked") {
                            ContentUnavailableView(
                                loc("profile.blocked.title"),
                                systemImage: "hand.raised.slash.fill",
                                description: Text(loc: "profile.blocked.media_desc")
                            )
                        } else {
                            ContentUnavailableView(
                                loc("list.detail.alert_title"),
                                systemImage: "exclamationmark.bubble",
                                description: Text(error)
                            )
                        }
                    } else if viewModel.items.isEmpty {
                        ContentUnavailableView(
                            loc("profile.media.empty"),
                            systemImage: "photo.on.rectangle",
                            description: Text(loc: "profile.media.empty_desc")
                        )
                    } else {
                        ScrollView {
                            let displayItems = viewModel.filteredItems
                            let loadMoreTriggerIDs = Set(displayItems.suffix(12).map(\.id))
                            LazyVGrid(columns: [GridItem(.flexible(), spacing: 2), GridItem(.flexible(), spacing: 2), GridItem(.flexible(), spacing: 2)], spacing: 2) {
                                ForEach(displayItems) { item in
                                    mediaThumbnail(item)
                                        .accessibilityIdentifier("media-cell-\(item.id)")
                                        .appHoverLift()
                                        .onAppear {
                                            if loadMoreTriggerIDs.contains(item.id) {
                                                Task { await loadMore() }
                                            }
                                        }
                                }
                            }
                        }
                        .background(Color.rulyxCanvas)
                        .refreshable {
                            await refresh()
                        }
                    }
                }
            }
            .pageTitle(loc("profile.media.title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
            .sheet(isPresented: $isShowingFolderPicker) {
                FolderPicker { url in
                    selectedDownloadFolder = url
                }
            }
            .fullScreenCover(item: $previewItem) { item in
                MediaPreviewView(item: item) { previewItem = nil }
            }
            .sheet(item: $viewModel.downloadSummary) { summary in
                NavigationStack {
                    List {
                        Section {
                            LabeledContent(loc("profile.media.download_total"), value: "\(summary.total)")
                            LabeledContent(loc("profile.media.download_succeeded"), value: "\(summary.succeeded)")
                            if summary.failed > 0 {
                                LabeledContent(loc("profile.media.download_failed"), value: "\(summary.failed)")
                                    .foregroundStyle(Color.errorRed)
                            }
                            LabeledContent(loc("profile.media.download_folder"), value: summary.directory.lastPathComponent)
                        }
                        if !summary.errors.isEmpty {
                            Section {
                                ForEach(summary.errors, id: \.self) { error in
                                    Text(error)
                                        .font(.caption2)
                                        .foregroundStyle(Color.errorRed)
                                }
                            } header: {
                                Text(loc: "profile.media.download_errors")
                            }
                        }
                    }
                    .pageTitle(loc("profile.media.download_complete"))
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(loc("actions.done")) {
                                viewModel.clearDownloadSummary()
                            }
                        }
                    }
                }
            }
            .onChange(of: viewModel.filter) { _, _ in viewModel.pruneSelection() }
            .onChange(of: selectedDownloadFolder) { _, url in
                guard let url else { return }
                selectedDownloadFolder = nil
                guard url.startAccessingSecurityScopedResource() else { return }
                Task {
                    defer { url.stopAccessingSecurityScopedResource() }
                    await performDownload(to: url)
                }
            }
            .task(id: accountStore.activeAccountID) {
                resolveSearchAccount()
                await loadInitial()
            }
            .onDisappear {
                initialLoadTask?.cancel()
                loadMoreTask?.cancel()
                downloadTask?.cancel()
            }
        }
    }

    // MARK: - Toolbar

    private var toolbar: some View {
        MediaSelectionToolbar(
            selection: viewModel.selection,
            filteredIDs: viewModel.filteredItems.map(\.id),
            hasItems: !viewModel.items.isEmpty,
            isDownloading: viewModel.isDownloading
        ) {
            isShowingFolderPicker = true
        }
    }

    // MARK: - Thumbnails

    @ViewBuilder
    private func mediaThumbnail(_ item: MediaItem) -> some View {
        let imageURL = URL(string: item.thumbnailURL ?? item.url)

        ZStack(alignment: .topTrailing) {
            if let url = imageURL {
                ThumbnailImageView(url: url, maxPixelSize: 360) {
                    Rectangle()
                        .fill(Color.skyPrimary.opacity(0.08))
                        .overlay { ProgressView().scaleEffect(0.5) }
                }
                .scaledToFill()
                .frame(minWidth: 0, minHeight: 0)
                .aspectRatio(1, contentMode: .fill)
                .clipped()
            }

            VStack {
                Spacer()
                HStack {
                    if let age = ageText(for: item) {
                        Text(age)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 4)
                            .padding(.vertical, 2)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 4))
                            .padding(4)
                    }
                    Spacer()
                }
            }

            if item.type == .video {
                VStack {
                    Image(systemName: "play.circle.fill")
                        .font(.title)
                        .foregroundStyle(.white)
                        .shadow(radius: 2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black.opacity(0.15))
            }

            MediaSelectionIndicator(selection: viewModel.selection, itemID: item.id)
        }
        .onTapGesture(count: 2) {
            previewItem = item
        }
        .onTapGesture {
            viewModel.selection.toggle(item.id)
        }
    }

    // MARK: - Helpers

    private func filterLabel(_ f: MediaFilter, count: Int) -> String {
        "\(f.label) (\(count))"
    }

    private func ageText(for item: MediaItem) -> String? {
        item.ageText
    }

    // MARK: - Data loading

    private func resolveSearchAccount() {
        if let prefID = accountStore.preferredSearchAccountID,
           let prefAccount = accountStore.accounts.first(where: { $0.id == prefID })
        {
            searchAccount = prefAccount
        } else {
            searchAccount = accountStore.activeAccount
        }
    }

    private func loadInitial() async {
        initialLoadTask?.cancel()
        loadMoreTask?.cancel()
        guard let account = searchAccount ?? accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        let task = Task {
            await viewModel.load(account: account, appPassword: appPassword, using: container.liveClient)
        }
        initialLoadTask = task
        await task.value
    }

    private func loadMore() async {
        guard let account = searchAccount ?? accountStore.activeAccount,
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
        guard searchAccount != nil || accountStore.activeAccount != nil else { return }
        await loadInitial()
    }

    private func performDownload(to directory: URL) async {
        downloadTask?.cancel()
        let task = Task {
            await viewModel.downloadSelected(to: directory, handle: handle)
        }
        downloadTask = task
        await task.value
    }
}

private struct MediaSelectionToolbar: View {
    @ObservedObject var selection: MediaSelectionState
    let filteredIDs: [String]
    let hasItems: Bool
    let isDownloading: Bool
    let onDownload: () -> Void

    var body: some View {
        HStack(spacing: RulyxSpacing.md) {
            if hasItems {
                Button {
                    if selection.containsAll(filteredIDs) {
                        selection.clear()
                    } else {
                        selection.selectAll(filteredIDs)
                    }
                } label: {
                    HStack(spacing: RulyxSpacing.xs) {
                        Image(systemName: selection.containsAll(filteredIDs) ? "checkmark.circle.fill" : "circle")
                        Text(loc("profile.media.select_all"))
                    }
                    .font(.subheadline.weight(.semibold))
                    .padding(.vertical, 4)
                }
                .buttonStyle(.plain)

                Spacer()

                if !selection.isEmpty {
                    Text("\(selection.count)")
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }

                Button {
                    guard !selection.isEmpty else { return }
                    onDownload()
                } label: {
                    Label(loc("profile.media.download_selected"), systemImage: "arrow.down.circle")
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(1)
                        .padding(.vertical, 4)
                }
                .disabled(selection.isEmpty || isDownloading)
            }
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, RulyxSpacing.xs)
        .background(Color.rulyxCard)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Color.rulyxSeparator).frame(height: 1)
        }
    }
}

private struct MediaSelectionIndicator: View {
    @ObservedObject var selection: MediaSelectionState
    let itemID: String

    var body: some View {
        let isSelected = selection.contains(itemID)
        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
            .font(.title2)
            .foregroundStyle(isSelected ? .white : .white.opacity(0.7))
            .shadow(color: .black.opacity(0.4), radius: 2)
            .padding(6)
            .accessibilityLabel(isSelected ? loc("a11y.selected") : loc("a11y.not_selected"))
    }
}

private struct MediaPreviewView: View {
    let item: MediaItem
    let onDismiss: () -> Void

    var body: some View {
        if item.type == .video, let playlist = item.playlistURL.flatMap(URL.init) {
            VideoPlayerView(url: playlist, onDismiss: onDismiss)
        } else if let url = URL(string: item.url) {
            ImagePreviewView(url: url.absoluteString, onDismiss: onDismiss)
        }
    }
}

struct VideoPlayerView: View {
    let url: URL
    let onDismiss: () -> Void

    @State private var player: AVPlayer?

    init(url: URL, onDismiss: @escaping () -> Void) {
        self.url = url
        self.onDismiss = onDismiss
    }

    var body: some View {
        Color.black
            .ignoresSafeArea()
            .overlay {
                if let player {
                    AVPlayerControllerRepresentable(player: player)
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
            .overlay(alignment: .topTrailing) {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(4)
                .accessibilityLabel(loc("actions.close"))
            }
            .onAppear {
                player = AVPlayer(url: url)
                player?.play()
            }
            .onDisappear {
                player?.pause()
            }
    }
}

private struct AVPlayerControllerRepresentable: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context _: Context) -> AVPlayerViewController {
        let c = AVPlayerViewController()
        c.player = player
        c.showsPlaybackControls = true
        c.entersFullScreenWhenPlaybackBegins = true
        return c
    }

    func updateUIViewController(_: AVPlayerViewController, context _: Context) {}
}

private struct ImagePreviewView: View {
    let url: String
    let onDismiss: () -> Void

    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var lastScale: CGFloat = 1
    @State private var lastOffset: CGSize = .zero

    var body: some View {
        Color.black
            .ignoresSafeArea()
            .overlay {
                if let url = URL(string: url) {
                    AsyncImage(url: url) { image in
                        image
                            .resizable()
                            .scaledToFit()
                            .scaleEffect(scale)
                            .offset(offset)
                            .gesture(
                                MagnificationGesture()
                                    .onChanged { value in
                                        scale = max(1, lastScale * value)
                                    }
                                    .onEnded { _ in
                                        lastScale = scale
                                    }
                            )
                            .simultaneousGesture(
                                DragGesture()
                                    .onChanged { value in
                                        if scale > 1 {
                                            offset = CGSize(
                                                width: lastOffset.width + value.translation.width,
                                                height: lastOffset.height + value.translation.height
                                            )
                                        }
                                    }
                                    .onEnded { _ in
                                        lastOffset = offset
                                    }
                            )
                            .onTapGesture(count: 2) {
                                withAnimation {
                                    if scale > 1 {
                                        scale = 1
                                        offset = .zero
                                        lastScale = 1
                                        lastOffset = .zero
                                    } else {
                                        scale = 2.5
                                        lastScale = 2.5
                                    }
                                }
                            }
                    } placeholder: {
                        ProgressView()
                            .tint(.white)
                    }
                }
            }
            .overlay(alignment: .topTrailing) {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(4)
                .accessibilityLabel(loc("actions.close"))
            }
            .onTapGesture {
                if scale <= 1 {
                    onDismiss()
                }
            }
    }
}

private struct FolderPicker: UIViewControllerRepresentable {
    let onPick: (URL) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder])
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_: UIDocumentPickerViewController, context _: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) {
            self.onPick = onPick
        }

        func documentPicker(_: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            onPick(url)
        }
    }
}
