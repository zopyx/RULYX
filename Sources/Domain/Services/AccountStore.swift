import Foundation

/// Manages Bluesky accounts: persistence, activation, authentication, and iCloud sync.
///
/// Responsibilities:
/// - Persists accounts to UserDefaults (encoded JSON).
/// - Stores passwords in the Keychain (not UserDefaults).
/// - Tracks the active account and preferred search account.
/// - Syncs accounts via iCloud (`iCloudAccountSync`).
/// - Reacts to account deactivation/reactivation notifications.
@MainActor
final class AccountStore: ObservableObject, AccountStoreProtocol {
    /// All saved accounts. The first account in the array is the most recently added.
    /// Persisted to UserDefaults as encoded JSON under `"bluesky.savedAccounts"`.
    @Published private(set) var accounts: [AppAccount] = []
    /// The ID of the currently active (selected) account. `nil` when no accounts exist.
    @Published private(set) var activeAccountID: AppAccount.ID?
    /// The ID of the account that was active before the current one. `nil` when there is no previous account.
    /// Used for quick double-tap switching between the last two accounts.
    @Published private(set) var previousActiveAccountID: AppAccount.ID?
    /// The ID of the account used for search operations. Defaults to `activeAccount`.
    /// Persisted to UserDefaults under `"bluesky.preferredSearchAccountID"`.
    @Published var preferredSearchAccountID: AppAccount.ID? {
        didSet {
            defaults.set(preferredSearchAccountID?.uuidString, forKey: preferredSearchKey)
        }
    }

    /// A user-facing error message from the last operation. Set on failure, nil on success.
    @Published var errorMessage: String?
    /// `true` while an account authentication request is in progress.
    @Published private(set) var isAddingAccount = false
    /// Set of account IDs that have been reported as deactivated (via push notification).
    @Published var deactivatedAccountIDs: Set<UUID> = []

    /// The currently active account object. `nil` when no account is active.
    var activeAccount: AppAccount? {
        accounts.first { $0.id == activeAccountID }
    }

    // MARK: - Dependencies

    private let defaults: UserDefaults
    private let keychain: KeychainServicing
    /// Timestamp of the last foreground profile refresh, used to throttle
    /// repeated refreshes when the app becomes active again.
    private var lastProfileRefreshAt: Date?

    // MARK: - UserDefaults Keys

    private let accountsKey = "bluesky.savedAccounts"
    private let activeAccountKey = "bluesky.activeAccountID"
    private let preferredSearchKey = "bluesky.preferredSearchAccountID"
    private let passwordService = "com.ajung.RULYX.password"

    /// Tracks handles currently being added to prevent concurrent duplicate adds
    /// (MainActor-isolated, checked before and after the authenticate suspension point).
    private var pendingHandles: Set<String> = []

    // MARK: - Init

    init(
        defaults: UserDefaults = .standard,
        keychain: KeychainServicing = KeychainService(),
        preview: Bool = false
    ) {
        self.defaults = defaults
        self.keychain = keychain

        if preview {
            accounts = [
                AppAccount(handle: "team-alpha.bsky.social", displayName: "Team Alpha"),
                AppAccount(handle: "safety-lab.bsky.social", displayName: "Safety Lab"),
            ]
            activeAccountID = accounts.first?.id
            preferredSearchAccountID = accounts.first?.id
            return
        }

        load()

        // Listen for iCloud account sync.
        NotificationCenter.default.addObserver(
            forName: .iCloudAccountsReceived,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let entries = notification.object as? [[String: String]] else { return }
            Task { @MainActor [weak self] in
                self?.mergeCloudAccounts(entries)
            }
        }

        // Listen for account deactivation.
        NotificationCenter.default.addObserver(
            forName: .accountDeactivated,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let idString = notification.userInfo?["accountID"] as? String,
                  let accountID = UUID(uuidString: idString)
            else { return }
            Task { @MainActor [weak self] in
                self?.deactivatedAccountIDs.insert(accountID)
            }
        }

        // Listen for account reactivation.
        NotificationCenter.default.addObserver(
            forName: .accountReactivated,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let idString = notification.userInfo?["accountID"] as? String,
                  let accountID = UUID(uuidString: idString)
            else { return }
            Task { @MainActor [weak self] in
                self?.deactivatedAccountIDs.remove(accountID)
            }
        }
    }

    // MARK: - Account Management

    /// The result of an `addAccount` attempt.
    enum AccountAddResult {
        /// Account was authenticated and added successfully.
        case success
        /// Email 2FA verification code is required. Call `completeAuthWithFactor` with the code.
        case needsAuthFactorToken
        /// Authentication failed. Check `errorMessage` for details.
        case failure
    }

    /// Authenticates a new account and adds it to the store.
    ///
    /// - Parameters:
    ///   - handle: The Bluesky handle (e.g., `user.bsky.social`).
    ///   - appPassword: The app password for authentication.
    ///   - entrywayURL: Optional PDS entryway URL for custom PDS accounts.
    ///   - client: The authentication client.
    /// - Returns: `.success` on success, `.needsAuthFactorToken` when an email 2FA code is required,
    ///            `.failure` on other errors (`errorMessage` is set).
    ///
    /// Validates inputs, checks for duplicates, authenticates against the PDS,
    /// saves the password to Keychain, persists the session, and inserts the account.
    func addAccount(
        handle: String,
        appPassword: String,
        entrywayURL: URL? = nil,
        client: BlueskyAuthenticating
    ) async -> AccountAddResult {
        let trimmedHandle = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPassword = appPassword.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedHandle.isEmpty, !trimmedPassword.isEmpty else {
            errorMessage = String.localized("account.error.handle_and_password_required")
            return .failure
        }

        if accounts.contains(where: { $0.handle.caseInsensitiveCompare(trimmedHandle) == .orderedSame }) {
            errorMessage = String.localized("account.error.already_exists")
            return .failure
        }

        let normalizedHandle = trimmedHandle.lowercased()
        if pendingHandles.contains(normalizedHandle) {
            errorMessage = String.localized("account.error.already_exists")
            return .failure
        }
        pendingHandles.insert(normalizedHandle)
        defer { pendingHandles.remove(normalizedHandle) }

        isAddingAccount = true
        defer { isAddingAccount = false }

        do {
            let session = try await client.authenticate(
                handle: trimmedHandle,
                appPassword: trimmedPassword,
                entrywayURL: entrywayURL,
                authFactorToken: nil
            )
            // Re-check after suspension — another task may have inserted the same handle/DID
            if accounts.contains(where: { $0.handle.caseInsensitiveCompare(session.handle) == .orderedSame }) ||
                (session.did != nil && accounts.contains(where: { $0.did == session.did }))
            {
                errorMessage = String.localized("account.error.already_exists")
                return .failure
            }
            let account = AppAccount(
                handle: session.handle,
                displayName: session.handle,
                did: session.did,
                pdsURL: session.pdsURL,
                entrywayURL: entrywayURL
            )
            try keychain.save(trimmedPassword, service: passwordService, account: account.id.uuidString)
            try await client.persistSession(session, for: account)
            accounts.insert(account, at: 0)
            activeAccountID = account.id
            persist()
            errorMessage = nil
            return .success
        } catch let BlueskyAPIError.authFactorTokenRequired(message) {
            errorMessage = AppError.userMessage(from: BlueskyAPIError.authFactorTokenRequired(message))
            return .needsAuthFactorToken
        } catch let caughtError {
            errorMessage = AppError.userMessage(from: caughtError)
            return .failure
        }
    }

    /// Completes authentication with an email 2FA verification code.
    /// Must be called after `addAccount` returns `.needsAuthFactorToken`.
    ///
    /// - Parameters:
    ///   - handle: The same handle used in the initial `addAccount` call.
    ///   - appPassword: The same app password used in the initial call.
    ///   - authFactorToken: The verification code sent via email.
    ///   - entrywayURL: The same entryway URL used in the initial call.
    ///   - client: The authentication client.
    /// - Returns: `true` on success, `false` on failure (`errorMessage` is set).
    func completeAuthWithFactor(
        handle: String,
        appPassword: String,
        authFactorToken: String,
        entrywayURL: URL? = nil,
        client: BlueskyAuthenticating
    ) async -> Bool {
        let trimmedHandle = handle.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPassword = appPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedToken = authFactorToken.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !trimmedHandle.isEmpty, !trimmedPassword.isEmpty, !trimmedToken.isEmpty else {
            errorMessage = String.localized("account.error.handle_and_password_required")
            return false
        }

        if accounts.contains(where: { $0.handle.caseInsensitiveCompare(trimmedHandle) == .orderedSame }) {
            errorMessage = String.localized("account.error.already_exists")
            return false
        }
        let normalizedHandle = trimmedHandle.lowercased()
        if pendingHandles.contains(normalizedHandle) {
            errorMessage = String.localized("account.error.already_exists")
            return false
        }
        pendingHandles.insert(normalizedHandle)
        defer { pendingHandles.remove(normalizedHandle) }

        isAddingAccount = true
        defer { isAddingAccount = false }

        do {
            let session = try await client.authenticate(
                handle: trimmedHandle,
                appPassword: trimmedPassword,
                entrywayURL: entrywayURL,
                authFactorToken: trimmedToken
            )
            if accounts.contains(where: { $0.handle.caseInsensitiveCompare(session.handle) == .orderedSame }) ||
                (session.did != nil && accounts.contains(where: { $0.did == session.did }))
            {
                errorMessage = String.localized("account.error.already_exists")
                return false
            }
            let account = AppAccount(
                handle: session.handle,
                displayName: session.handle,
                did: session.did,
                pdsURL: session.pdsURL,
                entrywayURL: entrywayURL
            )
            try keychain.save(trimmedPassword, service: passwordService, account: account.id.uuidString)
            try await client.persistSession(session, for: account)
            accounts.insert(account, at: 0)
            activeAccountID = account.id
            persist()
            errorMessage = nil
            return true
        } catch let caughtError as BlueskyAPIError {
            if case let BlueskyAPIError.authFactorTokenRequired(message) = caughtError {
                errorMessage = AppError.userMessage(from: BlueskyAPIError.authFactorTokenRequired(message))
            } else {
                errorMessage = AppError.userMessage(from: caughtError)
            }
            return false
        } catch let genericError {
            errorMessage = AppError.userMessage(from: genericError)
            return false
        }
    }

    /// The result of re-authenticating an existing account.
    enum ReauthenticationResult {
        /// Credentials and session were updated successfully.
        case success
        /// Bluesky sent an email verification code that must be entered next.
        case needsAuthFactorToken
        /// Authentication failed; `errorMessage` contains the reason.
        case failure
    }

    /// Re-authenticates an existing account with a replacement app password
    /// and, when required, an email verification code.
    /// The new password and session replace the stale Keychain values before the
    /// account-scoped caches are cleared, so subsequent requests use fresh credentials.
    func reauthenticate(
        account: AppAccount,
        appPassword: String,
        authFactorToken: String? = nil,
        client: BlueskyAuthenticating
    ) async -> ReauthenticationResult {
        let trimmedPassword = appPassword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedPassword.isEmpty else {
            errorMessage = String.localized("account.error.handle_and_password_required")
            return .failure
        }

        do {
            let session = try await client.authenticate(
                handle: account.handle,
                appPassword: trimmedPassword,
                entrywayURL: account.entrywayURL ?? account.pdsURL,
                authFactorToken: authFactorToken?.trimmingCharacters(in: .whitespacesAndNewlines)
            )
            try keychain.save(trimmedPassword, service: passwordService, account: account.id.uuidString)
            try await client.persistSession(session, for: account)
            if let liveClient = client as? LiveBlueskyClient {
                await liveClient.clearAllCaches()
            }

            var updatedAccount = account
            updatedAccount.handle = session.handle
            updatedAccount.did = session.did
            updatedAccount.pdsURL = session.pdsURL
            if let index = accounts.firstIndex(where: { $0.id == account.id }) {
                accounts[index] = updatedAccount
            }
            persist()
            errorMessage = nil
            NotificationCenter.default.post(
                name: .accountReauthenticated,
                object: updatedAccount,
                userInfo: ["accountID": account.id.uuidString]
            )
            return .success
        } catch let BlueskyAPIError.authFactorTokenRequired(message) {
            errorMessage = AppError.userMessage(from: BlueskyAPIError.authFactorTokenRequired(message))
            return .needsAuthFactorToken
        } catch {
            errorMessage = AppError.userMessage(from: error)
            return .failure
        }
    }

    /// Removes an account from the store, deletes its Keychain entry, and optionally
    /// deletes its persisted session. If it was the active or preferred search account,
    /// falls back to the first remaining account.
    func removeAccount(_ account: AppAccount, client: BlueskyAuthenticating? = nil) {
        do {
            try keychain.delete(service: passwordService, account: account.id.uuidString)
        } catch {
            errorMessage = String.localized("account.error.failed_to_delete_credentials")
        }

        if let client {
            try? client.deletePersistedSession(for: account)
        }

        accounts.removeAll { $0.id == account.id }

        if activeAccountID == account.id {
            activeAccountID = accounts.first?.id
        }

        if preferredSearchAccountID == account.id {
            preferredSearchAccountID = accounts.first?.id
        }

        if previousActiveAccountID == account.id {
            previousActiveAccountID = nil
        }

        // Remove orphaned per-DID disk caches for this account
        if let did = account.did {
            Task { await BlueskyAPICache.shared.clear(for: did) }
            DashboardCache.clear(forKey: did)
            DashboardCache.clear(forKey: account.handle)
            RelationshipCache.clear(forKey: "blocking_\(did)")
            RelationshipCache.clear(forKey: "blockedBy_\(did)")
            RelationshipCache.clear(forKey: "followers_\(did)")
            RelationshipCache.clear(forKey: "following_\(did)")
        } else {
            DashboardCache.clear(forKey: account.handle)
        }

        persist()
    }

    /// Sets the active account and updates its `lastUsedAt` timestamp.
    func setActiveAccount(_ account: AppAccount) {
        guard accounts.contains(account) else { return }

        activeAccountID = account.id
        if let index = accounts.firstIndex(of: account) {
            accounts[index].lastUsedAt = .now
        }
        persist()
    }

    /// Switches the active account and clears all account-scoped caches and state.
    ///
    /// Ordering invariant: ALL resets complete BEFORE `activeAccountID` is assigned.
    /// Views and stores react to the `activeAccountID` change by refetching — they must
    /// never observe a half-cleared state.
    ///
    /// Cleared here (single orchestration point):
    /// - HTTP/URL caches, session cache, `BlueskyAPICache` (disk) via `client.clearAllCaches()`
    /// - `DashboardCache` and `RelationshipCache` (disk)
    /// - `ThreadCacheService` (in-memory thread viewer state)
    /// - All view models observing `.accountWillSwitch` (counters zeroed synchronously)
    /// Downstream (reacting to the `activeAccountID` change): ChatStore rebuild,
    /// timeline/notification/list view models (refetch).
    func switchAccount(to account: AppAccount, using client: LiveBlueskyClient) async {
        guard accounts.contains(account), account.id != activeAccountID else { return } // no-op if already active
        AppLogger.persistence.info("Account switch requested for \(account.handle, privacy: .private)")
        // Track the previous account before switching
        previousActiveAccountID = activeAccountID
        // Clear ALL caches — await URL/API cache, Dashboard/Relationship cache, thread cache
        await client.clearAllCaches()
        DashboardCache.clearAll()
        RelationshipCache.clearAll()
        ThreadCacheService.shared.invalidateAll()
        // Notify view models synchronously so every account-scoped counter is zeroed
        // in the same runloop turn — before any view re-renders or refetches.
        NotificationCenter.default.post(name: .accountWillSwitch, object: account)
        // Assign last: publishes the change only after every reset above has completed.
        activeAccountID = account.id
        if let index = accounts.firstIndex(of: account) {
            accounts[index].lastUsedAt = .now
        }
        persist()
        AppLogger.persistence.info("Account switch completed for \(account.handle, privacy: .private)")
    }

    /// Returns `true` if the given account has been flagged as deactivated.
    func isDeactivated(_ account: AppAccount) -> Bool {
        deactivatedAccountIDs.contains(account.id)
    }

    /// Returns the account the tab-bar quick switch cycles to next: the following account in
    /// saved order, wrapping around and skipping deactivated accounts (they cannot
    /// authenticate without fresh credentials). Defaults to the active account as the origin.
    /// Returns `nil` when there is no other switchable account.
    func nextSwitchableAccount(after accountID: UUID? = nil) -> AppAccount? {
        let accounts = accounts
        guard accounts.count > 1,
              let currentID = accountID ?? activeAccountID,
              let currentIndex = accounts.firstIndex(where: { $0.id == currentID })
        else { return nil }
        return (1 ..< accounts.count)
            .map { accounts[(currentIndex + $0) % accounts.count] }
            .first { !isDeactivated($0) }
    }

    /// Sets or clears a user-defined label for an account.
    func setLabel(for account: AppAccount, label: String?) {
        guard let index = accounts.firstIndex(of: account) else { return }
        accounts[index].label = label?.isEmpty == true ? nil : label
        persist()
    }

    /// Reorders accounts by moving from the given source offsets to the given destination.
    func moveAccount(from source: IndexSet, to destination: Int) {
        accounts.move(fromOffsets: source, toOffset: destination)
        persist()
    }

    /// Retrieves the app password for an account from the Keychain.
    func appPassword(for account: AppAccount) -> String? {
        try? keychain.read(service: passwordService, account: account.id.uuidString)
    }

    /// Fetches profile data for all accounts and updates their display names, avatars, and DIDs.
    func refreshAccountProfiles(using client: BlueskyProfileInspecting) async {
        guard !accounts.isEmpty else { return }

        var updatedAccounts = accounts
        var didChange = false

        for index in updatedAccounts.indices {
            let account = updatedAccounts[index]
            let appPassword = appPassword(for: account)

            do {
                let profile = try await client.fetchProfile(
                    did: account.did ?? account.handle,
                    account: account,
                    appPassword: appPassword
                )

                let title = profile.title
                if updatedAccounts[index].displayName != title {
                    updatedAccounts[index].displayName = title
                    didChange = true
                }
                if updatedAccounts[index].avatarURL != profile.avatarURL {
                    updatedAccounts[index].avatarURL = profile.avatarURL
                    didChange = true
                }
                // Update the handle if it changed on the server (e.g. user renamed via web).
                if updatedAccounts[index].handle != profile.handle {
                    updatedAccounts[index].handle = profile.handle
                    didChange = true
                }
                // Always invalidate cached avatar so AsyncImage re-fetches
                // (Bluesky may reuse the same CDN URL after avatar changes)
                if let url = updatedAccounts[index].avatarURL {
                    URLCache.shared.removeCachedResponse(for: URLRequest(url: url))
                }
                if updatedAccounts[index].did != profile.did {
                    updatedAccounts[index].did = profile.did
                    didChange = true
                }
            } catch {
                AppLogger.moderation.error("Failed to refresh profile for \(account.handle, privacy: .private): \(error.localizedDescription, privacy: .public)")
                continue
            }
        }

        if didChange {
            accounts = updatedAccounts
            persist()
        }
    }

    /// Foreground-only refresh used by app lifecycle notifications: skips the
    /// network round-trips when profiles were refreshed within `minInterval`,
    /// so returning to the app does not fire a burst of requests every time.
    func refreshAccountProfilesIfStale(
        using client: BlueskyProfileInspecting,
        minInterval: TimeInterval = 300
    ) async {
        if let lastProfileRefreshAt, Date().timeIntervalSince(lastProfileRefreshAt) < minInterval {
            return
        }
        lastProfileRefreshAt = Date()
        await refreshAccountProfiles(using: client)
    }

    // MARK: - Persistence

    /// Loads accounts and preferences from UserDefaults.
    private func load() {
        guard let data = defaults.data(forKey: accountsKey) else {
            return
        }

        do {
            accounts = try JSONDecoder().decode([AppAccount].self, from: data)
            if let activeIDString = defaults.string(forKey: activeAccountKey),
               let activeID = UUID(uuidString: activeIDString),
               accounts.contains(where: { $0.id == activeID })
            {
                activeAccountID = activeID
            } else {
                activeAccountID = accounts.first?.id
            }
            if let prefIDString = defaults.string(forKey: preferredSearchKey),
               let prefID = UUID(uuidString: prefIDString),
               accounts.contains(where: { $0.id == prefID })
            {
                preferredSearchAccountID = prefID
            }
        } catch {
            errorMessage = String.localized("account.error.failed_to_restore")
        }
    }

    /// Persists accounts and active account ID to UserDefaults.
    /// Also pushes the account list to iCloud sync.
    private func persist() {
        do {
            let data = try JSONEncoder().encode(accounts)
            defaults.set(data, forKey: accountsKey)
            defaults.set(activeAccountID?.uuidString, forKey: activeAccountKey)
        } catch {
            errorMessage = String.localized("account.error.failed_to_save")
        }
        iCloudAccountSync.shared.pushAccounts(accounts)
    }

    /// Merges accounts received from iCloud sync into the local store.
    /// New accounts are appended; existing accounts have their labels updated.
    private func mergeCloudAccounts(_ entries: [[String: String]]) {
        for entry in entries {
            guard let idString = entry["id"], let id = UUID(uuidString: idString),
                  let handle = entry["handle"] else { continue }
            let displayName = entry["displayName"] ?? handle
            let did = entry["did"]
            let label = entry["label"].flatMap { $0.isEmpty ? nil : $0 }
            let pdsURL = entry["pdsURL"].flatMap { $0.isEmpty ? nil : URL(string: $0) }
            let entrywayURL = entry["entrywayURL"].flatMap { $0.isEmpty ? nil : URL(string: $0) }

            if !accounts.contains(where: { $0.id == id }) {
                let account = AppAccount(
                    id: id, handle: handle, displayName: displayName,
                    did: did, pdsURL: pdsURL, entrywayURL: entrywayURL,
                    label: label
                )
                accounts.append(account)
                persist()
            } else if let index = accounts.firstIndex(where: { $0.id == id }) {
                var updated = accounts[index]
                if label != updated.label {
                    updated.label = label
                    accounts[index] = updated
                    persist()
                }
            }
        }
    }
}

extension Notification.Name {
    /// Posted synchronously inside `AccountStore.switchAccount(to:using:)` — after all caches
    /// are cleared, but BEFORE `activeAccountID` changes. `object` is the new `AppAccount`.
    /// Account-scoped view models observe this to zero counters/visible state immediately,
    /// independent of view lifecycle (works for tabs that are alive but not visible).
    static let accountWillSwitch = Notification.Name("accountWillSwitch")

    /// Posted by `BlueskyListService` after a moderation/curation list is created, updated, or deleted.
    /// Dashboard/list views observe this to refresh the list of lists from the server.
    /// `object` is the affected `AppAccount`.
    static let listsDidChange = Notification.Name("listsDidChange")
}
