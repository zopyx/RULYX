import SwiftUI

struct GIFPickerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var localizationManager: LocalizationManager

    let onSelect: (GIFResult) -> Void

    @State private var searchText = ""
    @State private var results: [GIFResult] = []
    @State private var isLoading = false
    @State private var errorMessage: String?

    private let columns = [
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
        GridItem(.flexible(), spacing: 8),
    ]

    private var query: String {
        searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if KlipyKeychainHelper.exists() {
                    searchBar
                    content
                } else {
                    EmptyStateActionView(
                        title: loc("gif.missing_key_title"),
                        message: loc("gif.missing_key_desc"),
                        systemImage: "key.slash",
                        tint: .warningOrange
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .pageTitle(loc("gif.title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
            .task(id: query) {
                await load(query: query)
            }
        }
    }

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(loc("gif.search_placeholder"), text: $searchText)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
                .accessibilityLabel(loc("gif.search_placeholder"))
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color.rulyxInset, in: RoundedRectangle(cornerRadius: 10))
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    private var content: some View {
        ZStack(alignment: .top) {
            if let errorMessage, results.isEmpty {
                errorState(errorMessage)
            } else if results.isEmpty, !isLoading {
                EmptyStateActionView(
                    title: loc("gif.empty_title"),
                    message: query.isEmpty ? loc("gif.search_hint") : loc("gif.no_results_desc"),
                    systemImage: "magnifyingglass"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(results) { gif in
                            Button {
                                AppHaptics.selection()
                                onSelect(gif)
                                dismiss()
                            } label: {
                                GIFTile(gif: gif)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(gif.title.isEmpty ? loc("compose.add_gif") : gif.title)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.top, isLoading ? 44 : 0)
                }
            }

            if isLoading {
                ProgressView(loc("state.loading"))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 4)
            }
        }
    }

    private func errorState(_ message: String) -> some View {
        EmptyStateActionView(
            title: loc("list.detail.alert_title"),
            message: message,
            systemImage: "exclamationmark.bubble",
            tint: .warningOrange,
            primaryAction: .init(title: loc("actions.retry"), systemImage: "arrow.clockwise") {
                Task { await load(query: query, debounce: false) }
            }
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @MainActor
    private func load(query: String, debounce: Bool = true) async {
        if debounce, !query.isEmpty {
            try? await Task.sleep(for: .milliseconds(350))
        }
        guard !Task.isCancelled else { return }

        isLoading = true
        errorMessage = nil
        do {
            let loadedResults = query.isEmpty
                ? try await GIFService.shared.trending()
                : try await GIFService.shared.search(query: query)
            guard !Task.isCancelled else { return }
            results = loadedResults
        } catch let error as GIFError {
            guard !Task.isCancelled else { return }
            results = []
            errorMessage = error.localizedDescription
        } catch {
            guard !Task.isCancelled else { return }
            results = []
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

private struct GIFTile: View {
    let gif: GIFResult

    @ScaledMetric(relativeTo: .body) private var tileHeight: CGFloat = 120

    var body: some View {
        AsyncImage(url: URL(string: gif.previewURL)) { phase in
            switch phase {
            case let .success(image):
                image
                    .resizable()
                    .scaledToFill()
            case .failure:
                Image(systemName: "photo")
                    .font(.title3)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(.quaternary)
                    .accessibilityHidden(true)
            case .empty:
                Rectangle()
                    .fill(.quaternary)
            @unknown default:
                Rectangle()
                    .fill(.quaternary)
            }
        }
        .aspectRatio(1, contentMode: .fill)
        .frame(height: min(tileHeight, 160))
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}
