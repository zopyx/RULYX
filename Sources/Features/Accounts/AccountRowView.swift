import SwiftUI

/// A single account row showing avatar, display name, handle, optional
/// label/entryway badge, active indicator, and deactivated warning.
struct AccountRowView: View {
    let account: AppAccount
    let isActive: Bool
    let isDeactivated: Bool

    init(account: AppAccount, isActive: Bool, isDeactivated: Bool = false) {
        self.account = account
        self.isActive = isActive
        self.isDeactivated = isDeactivated
    }

    @ScaledMetric(relativeTo: .body) private var avatarSize = 36.0

    /// Returns a label for non-bsky.social PDS entryways (e.g. "eurosky.social").
    private var entrywayLabel: String? {
        guard let entryway = account.entrywayURL else { return nil }
        let host = entryway.host ?? ""
        guard host != "bsky.social" else { return nil }
        return host
    }

    @EnvironmentObject private var localizationManager: LocalizationManager
    var body: some View {
        HStack(spacing: RulyxSpacing.sm + 2) {
            avatarView

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(account.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let label = account.label {
                        RulyxPill(text: label, tone: .accent)
                    }
                }
                Text(account.handle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)

                if let label = entrywayLabel {
                    Text(label)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: RulyxSpacing.xxs)

            if isActive {
                RulyxPill(text: loc("account.active"), tone: .accent)
            }

            if isDeactivated {
                RulyxPill(text: loc("account.deactivated"), tone: .red, systemImage: "exclamationmark.octagon.fill")
            }
        }
        .opacity(isDeactivated ? 0.6 : 1)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var avatarView: some View {
        if account.avatarURL != nil {
            FreshAvatarImage(url: account.avatarURL) {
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
            .fill(isActive ? Color.skyPrimary : Color.rulyxInset)
            .frame(width: avatarSize, height: avatarSize)
            .overlay {
                Text(account.displayName.prefix(1).uppercased())
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(isActive ? Color(red: 0.02, green: 0.067, blue: 0.11) : Color.secondary)
            }
    }
}

#Preview {
    List {
        AccountRowView(
            account: AppAccount(handle: "team-alpha.bsky.social", displayName: "Team Alpha"),
            isActive: true,
            isDeactivated: false
        )
    }
}
