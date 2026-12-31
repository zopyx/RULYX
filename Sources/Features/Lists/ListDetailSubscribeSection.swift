import SwiftUI

/// Section for subscribing/unsubscribing to a moderation or curation list,
/// with error display and a prominent toggle button.
/// Works for all non-owned list kinds (moderation, internal, regular).
struct ListDetailSubscribeSection: View {
    let currentList: BlueskyList
    @Binding var isSubscribed: Bool
    @Binding var subscribeError: String?
    @Binding var isSubscribing: Bool
    let account: AppAccount
    let appPassword: String

    @EnvironmentObject var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager

    // MARK: - Body

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: RulyxSpacing.sm) {
                HStack(spacing: RulyxSpacing.sm + 2) {
                    RulyxIconTile(
                        systemImage: isSubscribed ? "bell.slash.fill" : "bell.badge.fill",
                        tint: isSubscribed ? .errorRed : .skyPrimary,
                        size: 30
                    )
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: isSubscribed ? loc("list.detail.subscribed") : loc("list.detail.subscribe"))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text(loc("list.detail.subscribe.desc"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: RulyxSpacing.xxs)
                }

                if let error = subscribeError {
                    RulyxBanner(message: error, style: .error)
                }

                if isSubscribed {
                    Button {
                        toggleSubscription()
                    } label: {
                        buttonLabel
                    }
                    .disabled(isSubscribing)
                    .buttonStyle(.rulyxDanger)
                    .accessibilityHint(loc("list.detail.subscribe.hint"))
                } else {
                    Button {
                        toggleSubscription()
                    } label: {
                        buttonLabel
                    }
                    .disabled(isSubscribing)
                    .buttonStyle(.rulyxPrimary)
                    .accessibilityHint(loc("list.detail.subscribe.hint"))
                }
            }
            .padding(RulyxSpacing.md)
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private var buttonLabel: some View {
        HStack(spacing: RulyxSpacing.xs) {
            Spacer(minLength: 0)
            if isSubscribing {
                ProgressView()
                    .controlSize(.small)
                    .tint(isSubscribed ? Color.errorRed : Color.primary)
            } else if isSubscribed {
                Label(loc("list.detail.unsubscribe"), systemImage: "bell.slash.fill")
            } else {
                Text(loc("list.detail.subscribe"))
            }
            Spacer(minLength: 0)
        }
    }

    private func toggleSubscription() {
        isSubscribing = true
        subscribeError = nil
        Task {
            do {
                if isSubscribed {
                    try await container.list.unsubscribeFromModerationList(
                        currentList.id,
                        account: account,
                        appPassword: appPassword
                    )
                    isSubscribed = false
                } else {
                    try await container.list.subscribeToModerationList(
                        currentList.id,
                        account: account,
                        appPassword: appPassword
                    )
                    isSubscribed = true
                }
            } catch {
                subscribeError = AppError.userMessage(from: error)
            }
            isSubscribing = false
        }
    }
}
