import SwiftUI

// MARK: - LikesListView

/// A sheet showing the list of users who liked a post, with infinite-scroll pagination.
/// Displays each liker's avatar, display name, and handle.
struct LikesListView: View {
    /// The AT Protocol URI of the post whose likes to display.
    let uri: String

    @EnvironmentObject var accountStore: AccountStore
    @EnvironmentObject var container: BlueskyServiceContainerWrapper
    @Environment(\.dismiss) private var dismiss
    @State private var likes: [LikeItem] = []
    @State private var isLoading = true
    @State private var errorMessage: String?
    @State private var cursor: String?
    @State private var showAIScreen = false
    @EnvironmentObject private var localizationManager: LocalizationManager

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                Color.rulyxCanvas
                    .ignoresSafeArea()

                Group {
                    if isLoading {
                        LoadingPanel(message: loc("timeline.loading"))
                    } else if let error = errorMessage {
                        EmptyStatePanel(
                            title: loc("list.detail.alert_title"),
                            message: error,
                            systemImage: "exclamationmark.bubble",
                            tint: .errorRed
                        )
                    } else if likes.isEmpty {
                        EmptyStatePanel(
                            title: loc("likes.empty"),
                            message: loc("likes.empty_desc"),
                            systemImage: "heart"
                        )
                    } else {
                        List {
                            VStack(spacing: 0) {
                                ForEach(Array(likes.enumerated()), id: \.element.createdAt) { item in
                                    likerRow(item.element)
                                    if item.offset < likes.count - 1 || cursor != nil {
                                        Rectangle()
                                            .fill(Color.rulyxSeparator)
                                            .frame(height: 1)
                                            .padding(.leading, 48)
                                    }
                                }
                                // Infinite scroll trigger
                                if cursor != nil {
                                    HStack {
                                        Spacer()
                                        ProgressView()
                                            .controlSize(.small)
                                        Spacer()
                                    }
                                    .padding(.vertical, 10)
                                    .task(id: cursor) {
                                        await loadMore()
                                    }
                                }
                            }
                            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 16, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        }
                        .listStyle(.plain)
                        .scrollContentBackground(.hidden)
                        .background(Color.clear)
                    }
                }
            }
            .pageTitle(loc("likes.title"))
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if !likes.isEmpty {
                        Button { showAIScreen = true } label: {
                            Image(systemName: "brain")
                                .accessibilityLabel(loc("ai.screen.title"))
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
            .sheet(isPresented: $showAIScreen) {
                AIBatchScreenView(actors: likes.map { like in
                    ScreenableActor(
                        id: like.actor.did ?? like.actor.handle ?? UUID().uuidString,
                        displayName: like.actor.displayName ?? like.actor.handle ?? "?",
                        handle: like.actor.handle ?? "?",
                        description: nil
                    )
                })
                .environmentObject(localizationManager)
            }
            .task {
                await loadLikes()
            }
        }
    }

    // MARK: - Row

    /// A dense liker row: avatar, display name and handle.
    private func likerRow(_ like: LikeItem) -> some View {
        HStack(spacing: RulyxSpacing.sm) {
            if let avatar = like.actor.avatar.flatMap(URL.init) {
                FreshAvatarImage(url: avatar) {
                    Circle().fill(Color.skyPrimary.opacity(0.16))
                }
                .frame(width: 32, height: 32)
                .clipShape(Circle())
            } else {
                Circle()
                    .fill(Color.skyPrimary.opacity(0.16))
                    .frame(width: 32, height: 32)
                    .overlay {
                        Text((like.actor.displayName ?? like.actor.handle ?? "?").prefix(1).uppercased())
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.skyPrimary)
                    }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(like.actor.displayName ?? like.actor.handle ?? "")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let handle = like.actor.handle {
                    Text("@\(handle)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, 8)
        .frame(minHeight: 44)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Private Helpers

    /// Fetch the first page of likes.
    private func loadLikes() async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        isLoading = true
        errorMessage = nil
        do {
            let response = try await container.social.fetchLikes(uri: uri, cursor: nil, account: account, appPassword: appPassword)
            likes = response.likes
            cursor = response.cursor
        } catch {
            errorMessage = AppError.userMessage(from: error)
            AppLogger.moderation.error("Failed to load likes: \(error.localizedDescription, privacy: .public)")
        }
        isLoading = false
    }

    /// Fetch the next page of likes using the cursor.
    private func loadMore() async {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account),
              let cursor else { return }
        do {
            let response = try await container.social.fetchLikes(uri: uri, cursor: cursor, account: account, appPassword: appPassword)
            likes += response.likes
            self.cursor = response.cursor
        } catch {
            AppLogger.moderation.error("Failed to load more likes: \(error.localizedDescription, privacy: .public)")
        }
    }
}
