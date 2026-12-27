import SwiftUI
import UIKit

// MARK: - Settings View

/// The Settings tab providing user-configurable preferences.
///
/// Sections:
/// - **Preferences**: appearance mode (light/dark/system) and language picker
/// - **Moderation**: auto block back, block/unfollow confirmations, auto-add lists
/// - **Security**: biometric lock toggle and auto-lock timeout (only shown when
///   biometrics are available on the device)
/// - **AI**: navigation to AI model management
/// - **Internal**: beta features toggle, debug mode toggle, clear cache, copy
///   diagnostics, and a hidden HTTP request debug view (revealed by double-tapping
///   the section header)
///
/// The list is filterable through a native `.searchable` field that matches
/// localized row and section titles.
struct SettingsView: View {
    // MARK: - Properties

    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @EnvironmentObject private var appLockManager: AppLockManager
    @EnvironmentObject private var httpRequestDebugStore: HTTPRequestDebugStore
    @EnvironmentObject private var aiService: LiveAIService
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var internalListStore: InternalListStore
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore

    /// Shared auth-failure state; its `reason` feeds the diagnostics report.
    @ObservedObject private var reauthenticationState = ReauthenticationPromptState.shared

    /// UserDefaults key `"debugMode"`: enables debug tools (HTTP request debug view, etc.).
    @AppStorage("debugMode") private var debugMode = false

    /// UserDefaults key `"showBetaFeatures"`: reveals beta features such as "Immediate edit".
    @AppStorage("showBetaFeatures") private var showBetaFeatures = false

    /// UserDefaults key `"autoBlockBackEnabled"`: automatically blocks back accounts that block the user.
    @AppStorage("autoBlockBackEnabled") private var autoBlockBackEnabled = true

    /// UserDefaults key `"autoBlockBackIntervalMinutes"`: how often to check for new blockers.
    /// 0 = never, 5/20/60/360/1440 minutes.
    @AppStorage("autoBlockBackIntervalMinutes") private var autoBlockBackInterval = AutoBlockBackService.Interval.twentyMinutes.rawValue

    /// UserDefaults key `"appearanceMode"`: the user's preferred color scheme.
    /// Values: `"light"`, `"dark"`, or `"system"`.
    @AppStorage("appearanceMode") private var appearanceMode: String = "system"

    /// Controls the clear cache confirmation dialog.
    @State private var isShowingClearCacheConfirmation = false

    /// Controls the HTTP request debug view sheet.
    @State private var isShowingHTTPRequestDebugView = false

    /// Controls the global search sheet.
    @State private var isShowingGlobalSearch = false

    /// The settings list filter query.
    @State private var searchQuery = ""

    /// UserDefaults key `"showDangerousOperations"`: destructive operations visibility.
    @AppStorage("showDangerousOperations") private var showDangerousOperations = false

    /// UserDefaults key `"confirmBlocks"`: show confirmation dialog before blocking.
    @AppStorage("confirmBlocks") private var confirmBlocks = true

    /// UserDefaults key `"confirmUnfollow"`: show confirmation dialog before unfollowing.
    @AppStorage("confirmUnfollow") private var confirmUnfollow = true

    /// When enabled, the performance monitor overlay is shown at the top of the screen.
    @AppStorage("performanceOverlayEnabled") private var performanceOverlayEnabled = false

    /// Transient status message shown after clearing the cache (e.g. "Cache cleared").
    @State private var cacheStatusMessage: String?

    // MARK: - Search Helpers

    /// Localized section header keys used by the settings list.
    private enum SectionKey {
        static let preferences = "settings.preferences"
        static let moderation = "settings.moderation"
        static let security = "settings.security"
        static let ai = "settings.ai"
        static let `internal` = "settings.internal"
    }

    private var trimmedQuery: String {
        searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether the user is actively filtering the list.
    private var isSearching: Bool {
        !trimmedQuery.isEmpty
    }

    /// Row keys currently present in the Preferences section.
    private var preferencesRows: [String] {
        ["settings.appearance", "settings.language"]
    }

    /// Row keys currently present in the Moderation section.
    private var moderationRows: [String] {
        var rows = ["settings.autoblock"]
        if autoBlockBackEnabled {
            rows.append("settings.autoblock.interval")
        }
        rows.append(contentsOf: [
            "settings.confirm_blocks",
            "settings.confirm_unfollow",
            "settings.autoblock.lists",
        ])
        return rows
    }

    /// Row keys currently present in the Security section (empty when biometrics are unavailable).
    private var securityRows: [String] {
        guard appLockManager.isBiometricsAvailable else { return [] }
        return appLockManager.isEnabled
            ? ["settings.biometric_lock", "settings.auto_lock"]
            : ["settings.biometric_lock"]
    }

    /// Row keys currently present in the Internal section.
    private var internalRows: [String] {
        var rows = ["settings.beta_features", "settings.debug"]
        if debugMode {
            rows.append(contentsOf: [
                "settings.performance_overlay",
                "settings.dangerous_operations",
                "debug.http.title",
            ])
        }
        rows.append(contentsOf: ["settings.clear_cache", "settings.copy_diagnostics"])
        return rows
    }

    /// Whether a localized key contains the current search query.
    private func matches(_ key: String) -> Bool {
        guard isSearching else { return true }
        let title = localizationManager.localized(key)
        return title.range(of: trimmedQuery, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    /// Whether a section should be rendered: its header or one of its visible rows matches.
    private func sectionVisible(_ headerKey: String, rows: [String]) -> Bool {
        guard isSearching else { return !rows.isEmpty }
        return matches(headerKey) || rows.contains { matches($0) }
    }

    /// Whether a single row should be rendered: its section header or its own title matches.
    private func rowVisible(_ key: String, headerKey: String, rows _: [String]) -> Bool {
        guard isSearching else { return true }
        return matches(headerKey) || matches(key)
    }

    // MARK: - Bindings

    /// The auto-block-back interval binding, clamped to a valid `Interval` raw value.
    /// A legacy stored value without a matching case (e.g. the removed 30-minute
    /// option) would otherwise trigger a SwiftUI "selection is invalid" fault.
    private var sanitizedIntervalBinding: Binding<Int> {
        Binding(
            get: {
                guard AutoBlockBackService.Interval(rawValue: autoBlockBackInterval) != nil else {
                    return AutoBlockBackService.Interval.twentyMinutes.rawValue
                }
                return autoBlockBackInterval
            },
            set: { autoBlockBackInterval = $0 }
        )
    }

    /// The interval currently selected in the auto-block-back preference, clamped to a valid case.
    private var currentAutoBlockBackInterval: AutoBlockBackService.Interval {
        AutoBlockBackService.Interval(rawValue: sanitizedIntervalBinding.wrappedValue) ?? .twentyMinutes
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            List {
                preferencesSection
                moderationSection
                securitySection
                aiSection
                internalSection
            }
            .pageTitle(localizationManager.localized("settings.title"))
            .searchable(
                text: $searchQuery,
                placement: .navigationBarDrawer(displayMode: .always),
                prompt: loc("settings.search.placeholder")
            )
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        AppHaptics.impact()
                        isShowingGlobalSearch = true
                    } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel(loc("search.global.title"))
                    .accessibilityHint(loc("search.global.button_hint"))
                }
            }

            // MARK: Sheet — HTTP Request Debug View

            .sheet(isPresented: $isShowingHTTPRequestDebugView) {
                NavigationStack {
                    HTTPRequestDebugView()
                        .environmentObject(httpRequestDebugStore)
                        .environmentObject(localizationManager)
                }
            }

            // MARK: Sheet — Global Search

            .sheet(isPresented: $isShowingGlobalSearch) {
                GlobalSearchView()
                    .environmentObject(container)
                    .environmentObject(accountStore)
                    .environmentObject(workspaceStore)
                    .environmentObject(internalListStore)
                    .environmentObject(localizationManager)
            }

            // MARK: Confirmation — Clear Cache

            .confirmationDialog(
                localizationManager.localized("settings.clear_cache.confirm"),
                isPresented: $isShowingClearCacheConfirmation,
                titleVisibility: .visible
            ) {
                Button(localizationManager.localized("settings.clear_cache"), role: .destructive) {
                    Task { await container.auth.clearAllCaches() }
                    cacheStatusMessage = loc("settings.cache_cleared")
                    AppHaptics.success()
                    NoticeCenter.shared.success(loc("settings.cache_cleared"))
                }
                Button(localizationManager.localized("settings.cancel"), role: .cancel) {}
            } message: {
                Text(localizationManager.localized("settings.clear_cache.message"))
            }
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private var preferencesSection: some View {
        let headerKey = SectionKey.preferences
        let rows = preferencesRows
        if sectionVisible(headerKey, rows: rows) {
            Section {
                if rowVisible("settings.appearance", headerKey: headerKey, rows: rows) {
                    Picker(
                        selection: Binding(
                            get: { appearanceMode },
                            set: { appearanceMode = $0 }
                        )
                    ) {
                        Text(loc: "settings.appearance.light").tag("light")
                        Text(loc: "settings.appearance.system").tag("system")
                        Text(loc: "settings.appearance.dark").tag("dark")
                    } label: {
                        settingLabel(localizationManager.localized("settings.appearance"), icon: "moon.fill", tint: .skyPurple)
                    }
                }

                if rowVisible("settings.language", headerKey: headerKey, rows: rows) {
                    Picker(selection: Binding(
                        get: { localizationManager.currentLanguage },
                        set: { localizationManager.currentLanguage = $0 }
                    )) {
                        ForEach(localizationManager.supportedLanguages, id: \.code) { lang in
                            HStack {
                                Text(lang.displayName)
                                Spacer()
                                Text(lang.code.uppercased())
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .tag(lang.code)
                        }
                    } label: {
                        settingLabel(localizationManager.localized("settings.language"), icon: "globe", tint: .skyPrimary)
                    }
                    .accessibilityHint(loc: "settings.language.hint")
                }
            } header: {
                Text(localizationManager.localized(headerKey))
            }
        }
    }

    @ViewBuilder
    private var moderationSection: some View {
        let headerKey = SectionKey.moderation
        let rows = moderationRows
        if sectionVisible(headerKey, rows: rows) {
            Section {
                if rowVisible("settings.autoblock", headerKey: headerKey, rows: rows) {
                    Toggle(isOn: $autoBlockBackEnabled) {
                        settingLabel(loc("settings.autoblock"), icon: "shield.checkered", tint: .successGreen)
                    }
                    .accessibilityHint(loc("settings.autoblock.hint"))
                    .onChange(of: autoBlockBackEnabled) { _, isOn in
                        if isOn {
                            AppHaptics.success()
                        } else {
                            AppHaptics.selection()
                        }
                    }
                }

                if autoBlockBackEnabled,
                   rowVisible("settings.autoblock.interval", headerKey: headerKey, rows: rows)
                {
                    // Single-row menu picker: label on the left, compact selected value and
                    // chevron on the right. A native `Picker` with this long label wrapped the
                    // value onto a second line, so the row is built by hand.
                    Menu {
                        ForEach(AutoBlockBackService.Interval.allCases) { interval in
                            Button {
                                autoBlockBackInterval = interval.rawValue
                            } label: {
                                if interval == currentAutoBlockBackInterval {
                                    Label {
                                        Text(loc(interval.labelKey))
                                    } icon: {
                                        Image(systemName: "checkmark")
                                    }
                                } else {
                                    Text(loc(interval.labelKey))
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            settingLabel(loc("settings.autoblock.interval"), icon: "clock.arrow.circlepath", tint: .warningOrange)
                                .lineLimit(1)
                                .minimumScaleFactor(0.85)
                            Spacer(minLength: 8)
                            HStack(spacing: 4) {
                                Text(loc(currentAutoBlockBackInterval.labelKey))
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.8)
                                Image(systemName: "chevron.up.chevron.down")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                            .layoutPriority(1)
                        }
                        .contentShape(Rectangle())
                        .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(loc("settings.autoblock.interval"))
                    .accessibilityValue(loc(currentAutoBlockBackInterval.labelKey))
                }

                if rowVisible("settings.confirm_blocks", headerKey: headerKey, rows: rows) {
                    Toggle(isOn: $confirmBlocks) {
                        settingLabel(loc("settings.confirm_blocks"), icon: "hand.raised", tint: .errorRed)
                    }
                    .onChange(of: confirmBlocks) { _, isOn in
                        if isOn {
                            AppHaptics.warning()
                        } else {
                            AppHaptics.selection()
                        }
                    }
                }

                if rowVisible("settings.confirm_unfollow", headerKey: headerKey, rows: rows) {
                    Toggle(isOn: $confirmUnfollow) {
                        settingLabel(loc("settings.confirm_unfollow"), icon: "person.badge.minus", tint: .skyPrimary)
                    }
                    .onChange(of: confirmUnfollow) { _, isOn in
                        if isOn {
                            AppHaptics.selection()
                        } else {
                            AppHaptics.warning()
                        }
                    }
                }

                if rowVisible("settings.autoblock.lists", headerKey: headerKey, rows: rows) {
                    NavigationLink {
                        AutoBlockListPickerView()
                            .environmentObject(container)
                            .environmentObject(accountStore)
                            .environmentObject(internalListStore)
                            .environmentObject(localizationManager)
                    } label: {
                        settingLabel(loc("settings.autoblock.lists"), icon: "list.bullet.clipboard", tint: .successGreen)
                    }
                }
            } header: {
                Text(loc(headerKey))
            } footer: {
                if !isSearching {
                    Text(loc("settings.autoblock.footer"))
                }
            }
        }
    }

    @ViewBuilder
    private var securitySection: some View {
        let headerKey = SectionKey.security
        let rows = securityRows
        if appLockManager.isBiometricsAvailable, sectionVisible(headerKey, rows: rows) {
            Section {
                if rowVisible("settings.biometric_lock", headerKey: headerKey, rows: rows) {
                    Toggle(isOn: $appLockManager.isEnabled) {
                        settingLabel(loc("settings.biometric_lock").replacingOccurrences(of: "{biometric}", with: appLockManager.biometricLabel), icon: biometricIcon, tint: .successGreen)
                    }
                }

                if appLockManager.isEnabled,
                   rowVisible("settings.auto_lock", headerKey: headerKey, rows: rows)
                {
                    Picker(loc("settings.auto_lock"), selection: $appLockManager.timeoutMinutes) {
                        Text(loc: "settings.auto_lock.immediately").tag(0)
                        Text(loc: "settings.auto_lock.1min").tag(1)
                        Text(loc: "settings.auto_lock.5min").tag(5)
                        Text(loc: "settings.auto_lock.15min").tag(15)
                        Text(loc: "settings.auto_lock.30min").tag(30)
                    }
                }
            } header: {
                Text(loc(headerKey))
            } footer: {
                if appLockManager.isEnabled, !isSearching {
                    Text(loc("settings.biometric_footer").replacingOccurrences(of: "{biometric}", with: appLockManager.biometricLabel))
                }
            }
        }
    }

    @ViewBuilder
    private var aiSection: some View {
        let headerKey = SectionKey.ai
        let rows = ["ai.models.title"]
        if sectionVisible(headerKey, rows: rows) {
            Section {
                NavigationLink {
                    AIModelManagementView()
                        .environmentObject(aiService)
                        .environmentObject(localizationManager)
                } label: {
                    settingLabel(localizationManager.localized("ai.models.title"), icon: "brain", tint: .skyPurple)
                }
            } header: {
                Text(localizationManager.localized(headerKey))
            }
        }
    }

    @ViewBuilder
    private var internalSection: some View {
        let headerKey = SectionKey.internal
        let rows = internalRows
        if sectionVisible(headerKey, rows: rows) {
            Section {
                if rowVisible("settings.beta_features", headerKey: headerKey, rows: rows) {
                    Toggle(isOn: $showBetaFeatures) {
                        settingLabel(localizationManager.localized("settings.beta_features"), icon: "flask", tint: .warningOrange)
                    }
                }

                if rowVisible("settings.debug", headerKey: headerKey, rows: rows) {
                    Toggle(isOn: $debugMode) {
                        settingLabel(localizationManager.localized("settings.debug"), icon: "wrench.adjustable", tint: .secondary)
                    }
                    .accessibilityHint(loc: "settings.debug_tools.hint")
                }

                if debugMode {
                    if rowVisible("settings.performance_overlay", headerKey: headerKey, rows: rows) {
                        Toggle(isOn: $performanceOverlayEnabled) {
                            settingLabel(localizationManager.localized("settings.performance_overlay"), icon: "chart.bar.fill", tint: .skyPrimary)
                        }
                    }

                    if rowVisible("settings.dangerous_operations", headerKey: headerKey, rows: rows) {
                        Toggle(isOn: $showDangerousOperations) {
                            settingLabel(localizationManager.localized("settings.dangerous_operations"), icon: "exclamationmark.triangle.fill", tint: .warningOrange)
                        }
                        .accessibilityHint(loc: "settings.dangerous_operations.hint")
                        .onChange(of: showDangerousOperations) { _, isOn in
                            if isOn {
                                AppHaptics.warning()
                            } else {
                                AppHaptics.selection()
                            }
                        }
                    }

                    if rowVisible("debug.http.title", headerKey: headerKey, rows: rows) {
                        Button {
                            isShowingHTTPRequestDebugView = true
                        } label: {
                            settingLabel(localizationManager.localized("debug.http.title"), icon: "antenna.radiowaves.left.and.right", tint: .skyPrimary)
                        }
                    }
                }

                if rowVisible("settings.clear_cache", headerKey: headerKey, rows: rows) {
                    Button(role: .destructive) {
                        AppHaptics.warning()
                        isShowingClearCacheConfirmation = true
                    } label: {
                        settingLabel(localizationManager.localized("settings.clear_cache"), icon: "trash", tint: .errorRed)
                    }
                    .accessibilityHint(loc: "settings.clear_cache.hint")

                    if let cacheStatusMessage {
                        Text(cacheStatusMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                if rowVisible("settings.copy_diagnostics", headerKey: headerKey, rows: rows) {
                    Button {
                        copyDiagnostics()
                    } label: {
                        settingLabel(localizationManager.localized("settings.copy_diagnostics"), icon: "doc.on.doc", tint: .skyPrimary)
                    }
                    .accessibilityHint(loc("settings.copy_diagnostics.hint"))
                }
            } header: {
                HStack {
                    Text(localizationManager.localized(headerKey))
                    Spacer()
                }
                .contentShape(Rectangle())
                // Hidden gesture: double-tapping the "Internal" section header
                // opens the HTTP request debug view regardless of `debugMode`.
                .onTapGesture(count: 2) {
                    isShowingHTTPRequestDebugView = true
                }
            }
        }
    }

    // MARK: - Private Helpers

    /// Copies a diagnostics summary (version, iOS, active account handle, last error)
    /// to the clipboard and confirms with haptic + toast. Never includes secrets.
    private func copyDiagnostics() {
        DiagnosticsReport.copyToPasteboard(
            activeAccountHandle: accountStore.activeAccount?.handle,
            lastErrorMessage: reauthenticationState.reason
        )
        AppHaptics.success()
        NoticeCenter.shared.success(loc("settings.copy_diagnostics.copied"))
    }

    /// Settings row label with a tinted icon tile, matching the shared card system.
    private func settingLabel(_ title: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            RulyxIconTile(systemImage: icon, tint: tint, size: 30)
            Text(title)
        }
    }

    /// Returns the SF Symbol name for the device's biometric type.
    /// - `.faceID` → `"faceid"`
    /// - `.touchID` → `"touchid"`
    /// - default → `"lock.shield"`
    private var biometricIcon: String {
        switch appLockManager.biometricType {
        case .faceID: "faceid"
        case .touchID: "touchid"
        default: "lock.shield"
        }
    }
}

// MARK: - Diagnostics Report

/// Builds a plain-text diagnostics summary for support requests.
/// Includes app version/build, iOS version, the active account handle, and an
/// optional last error message. Never includes passwords, tokens, or app passwords.
enum DiagnosticsReport {
    /// Builds the diagnostics text.
    @MainActor
    static func makeText(
        activeAccountHandle: String?,
        lastErrorMessage: String? = nil
    ) -> String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        let device = UIDevice.current
        let iosVersion = "\(device.systemName) \(device.systemVersion)"

        var lines: [String] = [
            loc("diagnostics.report.app")
                .replacingOccurrences(of: "{version}", with: version)
                .replacingOccurrences(of: "{build}", with: build),
            loc("diagnostics.report.ios")
                .replacingOccurrences(of: "{version}", with: iosVersion),
        ]

        if let handle = activeAccountHandle, !handle.isEmpty {
            lines.append(loc("diagnostics.report.account").replacingOccurrences(of: "{handle}", with: handle))
        } else {
            lines.append(loc("diagnostics.report.no_account"))
        }

        if let lastErrorMessage, !lastErrorMessage.isEmpty {
            lines.append(loc("diagnostics.report.last_error").replacingOccurrences(of: "{message}", with: lastErrorMessage))
        }

        return lines.joined(separator: "\n")
    }

    /// Copies the diagnostics text to the system pasteboard and returns it.
    @MainActor
    @discardableResult
    static func copyToPasteboard(
        activeAccountHandle: String?,
        lastErrorMessage: String? = nil
    ) -> String {
        let text = makeText(activeAccountHandle: activeAccountHandle, lastErrorMessage: lastErrorMessage)
        UIPasteboard.general.string = text
        return text
    }
}

// MARK: - Preview

#Preview {
    SettingsView()
        .environmentObject(PreviewBlueskyClient())
        .environmentObject(LocalizationManager.shared)
        .environmentObject(AppLockManager.shared)
        .environmentObject(HTTPRequestDebugStore.shared)
        .environmentObject(LiveAIService())
        .environmentObject(AccountStore(preview: true))
        .environmentObject(InternalListStore())
        .environmentObject(ModerationWorkspaceStore(preview: true))
}
