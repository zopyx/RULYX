import SwiftUI

// MARK: - MeView

/// The Me root — configuration grouped by intent: Accounts, Moderation
/// behavior, App & content, About & diagnostics. Absorbs the former Settings,
/// Accounts and Info tabs into one place.
struct MeView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager

    @State private var showAddAccount = false
    @State private var switchingAccountID: AppAccount.ID?

    /// The account used for reads (searches, list lookups, media).
    private var readingAccountID: AppAccount.ID? {
        if let id = accountStore.preferredSearchAccountID,
           accountStore.accounts.contains(where: { $0.id == id })
        {
            return id
        }
        return accountStore.activeAccountID
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                accountsSection
                moderationSection
                appSection
            }
            .listStyle(.insetGrouped)
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    AccountLensChip()
                }
                ToolbarItem(placement: .principal) {
                    Text(loc("me.title"))
                        .font(.system(size: 17, weight: .semibold))
                }
            }
            .sheet(isPresented: $showAddAccount) {
                AddAccountView()
            }
        }
    }

    // MARK: - Accounts

    private var accountsSection: some View {
        Section {
            if accountStore.accounts.isEmpty {
                VStack(spacing: 14) {
                    Image(systemName: "person.crop.circle.badge.plus")
                        .font(.system(size: 40))
                        .foregroundStyle(Color.skyPrimary)
                    Text(loc("account.no_accounts.title"))
                        .font(.headline)
                    Text(loc("account.no_accounts.desc"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        showAddAccount = true
                    } label: {
                        Label(loc("account.manage.add"), systemImage: "plus")
                            .frame(maxWidth: 220)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("me-add-account")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
            } else {
                ForEach(accountStore.accounts) { account in
                    accountRow(for: account)
                }
                Button {
                    showAddAccount = true
                } label: {
                    Label(loc("account.manage.add"), systemImage: "plus")
                }
                .accessibilityIdentifier("me-add-account-row")

                NavigationLink {
                    AccountTabView()
                } label: {
                    meRow(
                        title: loc("me.row.manage_accounts"),
                        subtitle: loc("me.row.manage_accounts.subtitle"),
                        systemImage: "person.2",
                        tint: Color.skyPrimary
                    )
                }
                .accessibilityIdentifier("me-manage-accounts")
            }
        } header: {
            Text(loc("me.section.accounts"))
        } footer: {
            if !accountStore.accounts.isEmpty {
                Text(loc("me.section.accounts.footer"))
            }
        }
    }

    private func accountRow(for account: AppAccount) -> some View {
        let isActing = account.id == accountStore.activeAccountID
        let isReading = account.id == readingAccountID
        return Button {
            guard !isActing, switchingAccountID == nil else { return }
            Haptics.selection()
            switchingAccountID = account.id
            Task {
                await accountStore.switchAccount(to: account, using: container.liveClient)
                switchingAccountID = nil
            }
        } label: {
            HStack(spacing: 11) {
                AccountAvatarView(account: account, tint: .accountTint(account.tintColor), size: 38)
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
                } else {
                    if isActing {
                        rolePill(loc("lens.pill.acting"), filled: true)
                    }
                    if isReading {
                        rolePill(loc("lens.pill.reading"), filled: false)
                    }
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(switchingAccountID != nil)
        .accessibilityLabel(
            String.localized("me.account.accessibility", replacements: [
                "account": account.label ?? account.handle,
                "role": isActing ? loc("lens.pill.acting") : (isReading ? loc("lens.pill.reading") : ""),
            ])
        )
        .accessibilityIdentifier("me-account-\(account.handle)")
    }

    private func rolePill(_ text: String, filled: Bool) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .foregroundStyle(filled ? Color.white : Color.secondary)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background {
                if filled {
                    Capsule().fill(Color.skyPrimary)
                } else {
                    Capsule().fill(Color.secondary.opacity(0.14))
                }
            }
    }

    // MARK: - Moderation

    private var moderationSection: some View {
        Section {
            NavigationLink {
                ActionPresetsView()
            } label: {
                meRow(
                    title: loc("presets.title"),
                    subtitle: loc("me.row.action_presets.subtitle"),
                    systemImage: "slider.horizontal.3",
                    tint: Color.errorRed
                )
            }
            .accessibilityIdentifier("me-action-presets")

            NavigationLink {
                ModerationRulesView()
            } label: {
                meRow(
                    title: loc("me.row.rules"),
                    subtitle: loc("me.row.rules.subtitle"),
                    systemImage: "checklist",
                    tint: Color.warningOrange
                )
            }
            .accessibilityIdentifier("me-moderation-rules")
        } header: {
            Text(loc("me.section.moderation"))
        }
    }

    // MARK: - App

    private var appSection: some View {
        Section {
            NavigationLink {
                SettingsView()
            } label: {
                meRow(
                    title: loc("settings.title"),
                    subtitle: loc("me.row.settings.subtitle"),
                    systemImage: "gearshape",
                    tint: Color.secondary
                )
            }
            .accessibilityIdentifier("me-settings")

            NavigationLink {
                InfoView()
            } label: {
                meRow(
                    title: loc("me.about.title"),
                    subtitle: loc("me.row.about.subtitle"),
                    systemImage: "info.circle",
                    tint: Color.skyPrimary
                )
            }
            .accessibilityIdentifier("me-about")
        } header: {
            Text(loc("me.section.app"))
        }
    }

    // MARK: - Row Helper

    private func meRow(title: String, subtitle: String?, systemImage: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 30, height: 30)
                .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.body)
                    .foregroundStyle(.primary)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
    }
}

#Preview {
    MeView()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
        .environmentObject(ModerationWorkspaceStore(preview: true))
        .environmentObject(LocalizationManager.shared)
        .environmentObject(InternalListStore())
        .environmentObject(HTTPRequestDebugStore.shared)
        .environmentObject(LiveAIService())
        .environmentObject(AppLockManager.shared)
}
