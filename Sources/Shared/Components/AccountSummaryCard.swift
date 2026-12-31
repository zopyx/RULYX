import SwiftUI

// MARK: - AccountSummaryCard

/// A compact card showing an account's avatar, display name, and handle with a
/// disclosure chevron. Used in account detail / profile summary areas.
struct AccountSummaryCard: View {
    /// The account to display.
    let account: AppAccount
    /// Optional URL for the account's avatar image.
    let avatarURL: URL?
    @ScaledMetric(relativeTo: .body) private var avatarSize = 44.0

    // MARK: - Body

    var body: some View {
        HStack(spacing: RulyxSpacing.md) {
            avatarView

            VStack(alignment: .leading, spacing: 1) {
                Text(account.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(account.handle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: RulyxSpacing.xxs)

            Image(systemName: "chevron.right")
                .flipsForRightToLeftLayoutDirection(true)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, RulyxSpacing.md + 2)
        .padding(.vertical, 10)
        .frame(minHeight: 48)
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        .accessibilityLabel("\(account.displayName), \(account.handle)")
        .accessibilityHint(loc("lists.account_summary.hint"))
        .accessibilityAddTraits(.isButton)
    }

    // MARK: - Private Helpers

    @ViewBuilder
    private var avatarView: some View {
        if avatarURL != nil {
            FreshAvatarImage(url: avatarURL) {
                avatarPlaceholder
            }
            .frame(width: avatarSize, height: avatarSize)
            .clipShape(Circle())
            .overlay {
                Circle()
                    .stroke(Color.rulyxCardBorder, lineWidth: 1)
            }
        } else {
            avatarPlaceholder
        }
    }

    private var avatarPlaceholder: some View {
        Circle()
            .fill(Color.skyPrimary)
            .frame(width: avatarSize, height: avatarSize)
            .overlay {
                Text(account.displayName.prefix(1).uppercased())
                    .font(.headline.weight(.bold))
                    .foregroundStyle(Color(red: 0.02, green: 0.067, blue: 0.11))
            }
    }
}

#Preview {
    AccountSummaryCard(
        account: AppAccount(handle: "team-alpha.bsky.social", displayName: "Team Alpha"),
        avatarURL: nil
    )
}
