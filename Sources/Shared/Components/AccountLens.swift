import SwiftUI

// MARK: - AccountAvatarView

/// Circular account avatar with an initials fallback, shared by the lens chip,
/// the lens sheet and the account-switch overlay.
struct AccountAvatarView: View {
    let account: AppAccount
    let tint: Color
    let size: CGFloat

    var body: some View {
        FreshAvatarImage(url: account.avatarURL) {
            Circle()
                .fill(tint)
                .overlay {
                    Text(account.displayName.prefix(1).uppercased())
                        .font(.system(size: max(9, size * 0.42), weight: .bold))
                        .foregroundStyle(.white)
                }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay {
            Circle()
                .stroke(Color.white.opacity(0.2), lineWidth: 1)
        }
    }
}

// MARK: - AccountLensChip

/// The account lens: a compact toolbar chip that makes account context visible.
/// It shows the acting account (writes) and, when it differs, the reading account
/// (searches, list lookups, media). Tapping opens the lens sheet.
struct AccountLensChip: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var localizationManager: LocalizationManager

    @State private var showLens = false

    /// The account used for reads — the preferred search account or the active one.
    private var readingAccount: AppAccount? {
        if let id = accountStore.preferredSearchAccountID,
           let account = accountStore.accounts.first(where: { $0.id == id })
        {
            return account
        }
        return accountStore.activeAccount
    }

    /// The acting account label shown in the chip.
    private var actingLabel: String {
        guard let account = accountStore.activeAccount else {
            return loc("lens.no_account")
        }
        return account.label ?? account.handle
    }

    private var shortHandle: String {
        guard let account = accountStore.activeAccount else { return "—" }
        let handle = account.handle
        return handle.split(separator: ".").first.map(String.init) ?? handle
    }

    var body: some View {
        Button {
            Haptics.selection()
            showLens = true
        } label: {
            HStack(spacing: 5) {
                if let account = accountStore.activeAccount {
                    AccountAvatarView(account: account, tint: .accountTint(account.tintColor), size: 22)
                        .overlay {
                            Circle().stroke(Color.skyPrimary, lineWidth: 1.5)
                        }
                } else {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.system(size: 20))
                        .foregroundStyle(Color.skyPrimary)
                }
                Text(verbatim: shortHandle)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let reading = readingAccount,
                   let acting = accountStore.activeAccount,
                   reading.id != acting.id
                {
                    Rectangle()
                        .fill(Color.secondary.opacity(0.3))
                        .frame(width: 1, height: 13)
                    AccountAvatarView(account: reading, tint: .accountTint(reading.tintColor), size: 18)
                        .opacity(0.85)
                }
            }
            .padding(.leading, 3)
            .padding(.trailing, 8)
            .padding(.vertical, 3)
            .glassBackground(in: Capsule(), opaqueFallback: Color(uiColor: .secondarySystemGroupedBackground))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(loc("lens.chip.accessibility").replacingOccurrences(of: "{account}", with: actingLabel))
        .accessibilityHint(loc("lens.chip.hint"))
        .accessibilityIdentifier("account-lens-chip")
        .sheet(isPresented: $showLens) {
            AccountLensSheet()
                .environmentObject(accountStore)
                .environmentObject(localizationManager)
        }
    }
}

// MARK: - AccountLensSheet

/// Sheet listing "Acting as" (writes & moderation) and "Reading as"
/// (searches, list lookups, media). Changing the acting account goes through
/// `AccountStore.switchAccount(to:using:)` — the single orchestration point that
/// clears caches and counters before the active ID changes.
struct AccountLensSheet: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @Environment(\.dismiss) private var dismiss

    @State private var switchingAccountID: AppAccount.ID?

    private var readingAccountID: AppAccount.ID? {
        if let id = accountStore.preferredSearchAccountID,
           accountStore.accounts.contains(where: { $0.id == id })
        {
            return id
        }
        return accountStore.activeAccountID
    }

    var body: some View {
        NavigationStack {
            List {
                if accountStore.accounts.isEmpty {
                    ContentUnavailableView(
                        loc("account.no_accounts.title"),
                        systemImage: "person.crop.circle.badge.plus",
                        description: Text(loc("account.no_accounts.desc"))
                    )
                } else {
                    Section {
                        ForEach(accountStore.accounts) { account in
                            actingRow(for: account)
                        }
                    } header: {
                        Text(loc("lens.section.acting"))
                    } footer: {
                        Text(loc("lens.section.acting.footer"))
                    }

                    Section {
                        ForEach(accountStore.accounts) { account in
                            readingRow(for: account)
                        }
                    } header: {
                        Text(loc("lens.section.reading"))
                    } footer: {
                        Text(loc("lens.section.reading.footer"))
                    }

                    Section {
                        Label {
                            Text(loc("lens.info"))
                        } icon: {
                            Image(systemName: "info.circle")
                        }
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    }
                }
            }
            .pageTitle(loc("lens.title"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Rows

    @ViewBuilder
    private func actingRow(for account: AppAccount) -> some View {
        let isActing = account.id == accountStore.activeAccountID
        Button {
            guard !isActing, switchingAccountID == nil else { return }
            Haptics.selection()
            switchingAccountID = account.id
            Task {
                await accountStore.switchAccount(to: account, using: container.liveClient)
                switchingAccountID = nil
            }
        } label: {
            HStack(spacing: 11) {
                AccountAvatarView(account: account, tint: .accountTint(account.tintColor), size: 36)
                    .overlay {
                        if isActing {
                            Circle().stroke(Color.skyPrimary, lineWidth: 2)
                        }
                    }
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(account.handle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if switchingAccountID == account.id {
                    ProgressView()
                        .scaleEffect(0.8)
                } else if isActing {
                    Text(loc("lens.pill.acting"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.skyPrimary, in: Capsule())
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(switchingAccountID != nil)
        .accessibilityLabel(
            String.localized("lens.acting.accessibility", replacements: ["account": account.label ?? account.handle])
        )
        .accessibilityAddTraits(isActing ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("lens-acting-\(account.handle)")
    }

    @ViewBuilder
    private func readingRow(for account: AppAccount) -> some View {
        let isReading = account.id == readingAccountID
        Button {
            Haptics.selection()
            accountStore.preferredSearchAccountID = account.id
        } label: {
            HStack(spacing: 11) {
                AccountAvatarView(account: account, tint: .accountTint(account.tintColor), size: 32)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.displayName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(account.handle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isReading {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.skyPrimary)
                    Text(loc("lens.pill.reading"))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .glassBackground(in: Capsule(), opaqueFallback: Color.secondary.opacity(0.12))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            String.localized("lens.reading.accessibility", replacements: ["account": account.label ?? account.handle])
        )
        .accessibilityAddTraits(isReading ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("lens-reading-\(account.handle)")
    }
}
