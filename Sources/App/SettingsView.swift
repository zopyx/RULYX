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
/// - **Internal**: beta features toggle, debug mode toggle, copy diagnostics, and a
///   hidden HTTP request debug view (revealed by double-tapping the section header)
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

    /// Localization key of the appearance selection currently stored.
    private var appearanceLabelKey: String {
        switch appearanceMode {
        case "light": "settings.appearance.light"
        case "dark": "settings.appearance.dark"
        default: "settings.appearance.system"
        }
    }

    /// Ordered auto-lock timeouts shown in the timeout menu.
    private static let autoLockOptions: [(minutes: Int, key: String)] = [
        (0, "settings.auto_lock.immediately"),
        (1, "settings.auto_lock.1min"),
        (5, "settings.auto_lock.5min"),
        (15, "settings.auto_lock.15min"),
        (30, "settings.auto_lock.30min"),
    ]

    /// Localization key of the auto-lock timeout currently stored.
    private var autoLockLabelKey: String {
        Self.autoLockOptions.first(where: { $0.minutes == appLockManager.timeoutMinutes })?.key
            ?? "settings.auto_lock.immediately"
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
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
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
            let showAppearance = rowVisible("settings.appearance", headerKey: headerKey, rows: rows)
            let showLanguage = rowVisible("settings.language", headerKey: headerKey, rows: rows)
            settingsGroup(localizationManager.localized(headerKey)) {
                if showAppearance {
                    paddedRow {
                        appearanceMenu
                    }
                }
                if showAppearance, showLanguage {
                    rowDivider
                }
                if showLanguage {
                    paddedRow {
                        languageMenu
                    }
                    .accessibilityHint(loc("settings.language.hint"))
                }
            }
        }
    }

    @ViewBuilder
    private var moderationSection: some View {
        let headerKey = SectionKey.moderation
        let rows = moderationRows
        if sectionVisible(headerKey, rows: rows) {
            let showAutoBlock = rowVisible("settings.autoblock", headerKey: headerKey, rows: rows)
            let showInterval = autoBlockBackEnabled && rowVisible("settings.autoblock.interval", headerKey: headerKey, rows: rows)
            let showConfirmBlocks = rowVisible("settings.confirm_blocks", headerKey: headerKey, rows: rows)
            let showConfirmUnfollow = rowVisible("settings.confirm_unfollow", headerKey: headerKey, rows: rows)
            let showLists = rowVisible("settings.autoblock.lists", headerKey: headerKey, rows: rows)

            settingsGroup(
                loc(headerKey),
                footer: isSearching ? nil : loc("settings.autoblock.footer")
            ) {
                if showAutoBlock {
                    paddedRow {
                        Toggle(isOn: $autoBlockBackEnabled) {
                            rowLabel(loc("settings.autoblock"), icon: "shield.checkered", tint: .successGreen)
                        }
                        .tint(.skyPrimary)
                        .controlSize(.small)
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

                if showAutoBlock, showInterval {
                    rowDivider
                }

                if showInterval {
                    // Single-row menu picker: label on the left, compact selected value and
                    // chevron on the right. A native `Picker` with this long label wrapped the
                    // value onto a second line, so the row is built by hand.
                    paddedRow {
                        Menu {
                            ForEach(AutoBlockBackService.Interval.allCases) { interval in
                                Button {
                                    autoBlockBackInterval = interval.rawValue
                                } label: {
                                    menuItemLabel(loc(interval.labelKey), selected: interval == currentAutoBlockBackInterval)
                                }
                            }
                        } label: {
                            menuRowLabel {
                                rowLabel(loc("settings.autoblock.interval"), icon: "clock.arrow.circlepath", tint: .warningOrange)
                            } trailing: {
                                loc(currentAutoBlockBackInterval.labelKey)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(loc("settings.autoblock.interval"))
                        .accessibilityValue(loc(currentAutoBlockBackInterval.labelKey))
                    }
                }

                if showAutoBlock || showInterval, showConfirmBlocks {
                    rowDivider
                }

                if showConfirmBlocks {
                    paddedRow {
                        Toggle(isOn: $confirmBlocks) {
                            rowLabel(loc("settings.confirm_blocks"), icon: "hand.raised", tint: .errorRed)
                        }
                        .tint(.skyPrimary)
                        .controlSize(.small)
                    }
                    .onChange(of: confirmBlocks) { _, isOn in
                        if isOn {
                            AppHaptics.warning()
                        } else {
                            AppHaptics.selection()
                        }
                    }
                }

                if showAutoBlock || showInterval || showConfirmBlocks, showConfirmUnfollow {
                    rowDivider
                }

                if showConfirmUnfollow {
                    paddedRow {
                        Toggle(isOn: $confirmUnfollow) {
                            rowLabel(loc("settings.confirm_unfollow"), icon: "person.badge.minus", tint: .skyPrimary)
                        }
                        .tint(.skyPrimary)
                        .controlSize(.small)
                    }
                    .onChange(of: confirmUnfollow) { _, isOn in
                        if isOn {
                            AppHaptics.selection()
                        } else {
                            AppHaptics.warning()
                        }
                    }
                }

                if showAutoBlock || showInterval || showConfirmBlocks || showConfirmUnfollow, showLists {
                    rowDivider
                }

                if showLists {
                    paddedRow {
                        NavigationLink {
                            AutoBlockListPickerView()
                                .environmentObject(container)
                                .environmentObject(accountStore)
                                .environmentObject(localizationManager)
                        } label: {
                            chevronRowLabel {
                                rowLabel(loc("settings.autoblock.lists"), icon: "list.bullet.clipboard", tint: .successGreen)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var securitySection: some View {
        let headerKey = SectionKey.security
        let rows = securityRows
        if appLockManager.isBiometricsAvailable, sectionVisible(headerKey, rows: rows) {
            let showLock = rowVisible("settings.biometric_lock", headerKey: headerKey, rows: rows)
            let showAutoLock = appLockManager.isEnabled && rowVisible("settings.auto_lock", headerKey: headerKey, rows: rows)

            settingsGroup(
                loc(headerKey),
                footer: appLockManager.isEnabled && !isSearching
                    ? loc("settings.biometric_footer").replacingOccurrences(of: "{biometric}", with: appLockManager.biometricLabel)
                    : nil
            ) {
                if showLock {
                    paddedRow {
                        Toggle(isOn: $appLockManager.isEnabled) {
                            rowLabel(
                                loc("settings.biometric_lock").replacingOccurrences(of: "{biometric}", with: appLockManager.biometricLabel),
                                icon: biometricIcon,
                                tint: .successGreen
                            )
                        }
                        .tint(.skyPrimary)
                        .controlSize(.small)
                    }
                }

                if showLock, showAutoLock {
                    rowDivider
                }

                if showAutoLock {
                    paddedRow {
                        Menu {
                            ForEach(Self.autoLockOptions, id: \.minutes) { option in
                                Button {
                                    appLockManager.timeoutMinutes = option.minutes
                                } label: {
                                    menuItemLabel(loc(option.key), selected: appLockManager.timeoutMinutes == option.minutes)
                                }
                            }
                        } label: {
                            menuRowLabel {
                                rowLabel(loc("settings.auto_lock"), icon: "lock.badge.clock", tint: .skyPrimary)
                            } trailing: {
                                loc(autoLockLabelKey)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(loc("settings.auto_lock"))
                        .accessibilityValue(loc(autoLockLabelKey))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var aiSection: some View {
        let headerKey = SectionKey.ai
        let rows = ["ai.models.title"]
        if sectionVisible(headerKey, rows: rows) {
            settingsGroup(localizationManager.localized(headerKey)) {
                paddedRow {
                    NavigationLink {
                        AIModelManagementView()
                            .environmentObject(aiService)
                            .environmentObject(localizationManager)
                    } label: {
                        chevronRowLabel {
                            rowLabel(localizationManager.localized("ai.models.title"), icon: "brain", tint: .skyPurple)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    @ViewBuilder
    private var internalSection: some View {
        let headerKey = SectionKey.internal
        let rows = internalRows
        if sectionVisible(headerKey, rows: rows) {
            let showBeta = rowVisible("settings.beta_features", headerKey: headerKey, rows: rows)
            let showDebug = rowVisible("settings.debug", headerKey: headerKey, rows: rows)
            let showOverlay = debugMode && rowVisible("settings.performance_overlay", headerKey: headerKey, rows: rows)
            let showDangerous = debugMode && rowVisible("settings.dangerous_operations", headerKey: headerKey, rows: rows)
            let showHTTP = debugMode && rowVisible("debug.http.title", headerKey: headerKey, rows: rows)
            let showCopy = rowVisible("settings.copy_diagnostics", headerKey: headerKey, rows: rows)
            let showClear = rowVisible("settings.clear_cache", headerKey: headerKey, rows: rows)

            VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
                Text(localizationManager.localized(headerKey))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    // Hidden gesture: double-tapping the "Internal" section header
                    // opens the HTTP request debug view regardless of `debugMode`.
                    .onTapGesture(count: 2) {
                        isShowingHTTPRequestDebugView = true
                    }

                VStack(spacing: 0) {
                    if showBeta {
                        paddedRow {
                            Toggle(isOn: $showBetaFeatures) {
                                rowLabel(localizationManager.localized("settings.beta_features"), icon: "flask", tint: .warningOrange)
                            }
                            .tint(.skyPrimary)
                            .controlSize(.small)
                        }
                    }

                    if showBeta, showDebug {
                        rowDivider
                    }

                    if showDebug {
                        paddedRow {
                            Toggle(isOn: $debugMode) {
                                rowLabel(localizationManager.localized("settings.debug"), icon: "wrench.adjustable", tint: .secondary)
                            }
                            .tint(.skyPrimary)
                            .controlSize(.small)
                        }
                        .accessibilityHint(loc("settings.debug_tools.hint"))
                    }

                    if showBeta || showDebug, showOverlay {
                        rowDivider
                    }

                    if showOverlay {
                        paddedRow {
                            Toggle(isOn: $performanceOverlayEnabled) {
                                rowLabel(localizationManager.localized("settings.performance_overlay"), icon: "chart.bar.fill", tint: .skyPrimary)
                            }
                            .tint(.skyPrimary)
                            .controlSize(.small)
                        }
                    }

                    if showBeta || showDebug || showOverlay, showDangerous {
                        rowDivider
                    }

                    if showDangerous {
                        paddedRow {
                            Toggle(isOn: $showDangerousOperations) {
                                rowLabel(localizationManager.localized("settings.dangerous_operations"), icon: "exclamationmark.triangle.fill", tint: .warningOrange)
                            }
                            .tint(.skyPrimary)
                            .controlSize(.small)
                        }
                        .accessibilityHint(loc("settings.dangerous_operations.hint"))
                        .onChange(of: showDangerousOperations) { _, isOn in
                            if isOn {
                                AppHaptics.warning()
                            } else {
                                AppHaptics.selection()
                            }
                        }
                    }

                    if showBeta || showDebug || showOverlay || showDangerous, showHTTP {
                        rowDivider
                    }

                    if showHTTP {
                        paddedRow {
                            Button {
                                isShowingHTTPRequestDebugView = true
                            } label: {
                                chevronRowLabel {
                                    rowLabel(localizationManager.localized("debug.http.title"), icon: "antenna.radiowaves.left.and.right", tint: .skyPrimary)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if showBeta || showDebug || showOverlay || showDangerous || showHTTP, showCopy {
                        rowDivider
                    }

                    if showCopy {
                        paddedRow {
                            Button {
                                copyDiagnostics()
                            } label: {
                                HStack(spacing: RulyxSpacing.sm) {
                                    rowLabel(localizationManager.localized("settings.copy_diagnostics"), icon: "doc.on.doc", tint: .skyPrimary)
                                    Spacer(minLength: 8)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .accessibilityHint(loc("settings.copy_diagnostics.hint"))
                    }

                    if showBeta || showDebug || showOverlay || showDangerous || showHTTP || showCopy, showClear {
                        rowDivider
                    }

                    // Destructive action always sits last in the section, in red.
                    if showClear {
                        paddedRow {
                            Button(role: .destructive) {
                                AppHaptics.warning()
                                isShowingClearCacheConfirmation = true
                            } label: {
                                HStack(spacing: RulyxSpacing.sm) {
                                    rowLabel(localizationManager.localized("settings.clear_cache"), icon: "trash", tint: .errorRed, isDestructive: true)
                                    Spacer(minLength: 8)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        .accessibilityHint(loc("settings.clear_cache.hint"))
                    }
                }
                .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)

                if let cacheStatusMessage {
                    RulyxBanner(message: cacheStatusMessage, style: .success)
                }
            }
            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 12, trailing: 16))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
        }
    }

    // MARK: - Layout Building Blocks

    /// A compact section: footnote header, a single rounded card with dense rows and an
    /// optional one-line footer note.
    private func settingsGroup(
        _ title: String,
        footer: String? = nil,
        @ViewBuilder content: () -> some View
    ) -> some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                content()
            }
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    /// Standard row padding and minimum hit target inside a settings card.
    private func paddedRow(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(.horizontal, RulyxSpacing.md)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
    }

    /// Hairline divider between rows, inset past the leading icon tile.
    private var rowDivider: some View {
        Rectangle()
            .fill(Color.rulyxSeparator)
            .frame(height: 1)
            .padding(.leading, 50)
    }

    /// Settings row label with a tinted icon tile, matching the shared card system.
    private func rowLabel(_ title: String, icon: String, tint: Color, isDestructive: Bool = false) -> some View {
        HStack(spacing: RulyxSpacing.sm) {
            RulyxIconTile(systemImage: icon, tint: isDestructive ? .errorRed : tint, size: 28)
            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isDestructive ? Color.errorRed : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
    }

    /// Row with a trailing chevron (navigation rows inside a card).
    private func chevronRowLabel(@ViewBuilder leading: () -> some View) -> some View {
        HStack(spacing: RulyxSpacing.sm) {
            leading()
            Spacer(minLength: 8)
            Image(systemName: "chevron.right")
                .font(.caption2.weight(.semibold))
                .flipsForRightToLeftLayoutDirection(true)
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
    }

    /// Row with a compact trailing value and a menu chevron.
    private func menuRowLabel(@ViewBuilder leading: () -> some View, trailing: () -> String) -> some View {
        HStack(spacing: RulyxSpacing.sm) {
            leading()
                .layoutPriority(1)
            Spacer(minLength: 8)
            HStack(spacing: 4) {
                Text(trailing())
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .layoutPriority(1)
        }
        .contentShape(Rectangle())
        .foregroundStyle(.primary)
    }

    /// Label for an option inside a selection menu, with a checkmark when selected.
    @ViewBuilder
    private func menuItemLabel(_ title: String, selected: Bool) -> some View {
        if selected {
            Label {
                Text(title)
            } icon: {
                Image(systemName: "checkmark")
            }
        } else {
            Text(title)
        }
    }

    private var appearanceMenu: some View {
        Menu {
            Button {
                appearanceMode = "light"
            } label: {
                menuItemLabel(loc("settings.appearance.light"), selected: appearanceMode == "light")
            }
            Button {
                appearanceMode = "system"
            } label: {
                menuItemLabel(loc("settings.appearance.system"), selected: appearanceMode == "system")
            }
            Button {
                appearanceMode = "dark"
            } label: {
                menuItemLabel(loc("settings.appearance.dark"), selected: appearanceMode == "dark")
            }
        } label: {
            menuRowLabel {
                rowLabel(localizationManager.localized("settings.appearance"), icon: "moon.fill", tint: .skyPurple)
            } trailing: {
                loc(appearanceLabelKey)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(loc("settings.appearance"))
        .accessibilityValue(loc(appearanceLabelKey))
    }

    private var languageMenu: some View {
        Menu {
            ForEach(localizationManager.supportedLanguages, id: \.code) { lang in
                Button {
                    localizationManager.currentLanguage = lang.code
                } label: {
                    menuItemLabel("\(lang.displayName) · \(lang.code.uppercased())", selected: localizationManager.currentLanguage == lang.code)
                }
            }
        } label: {
            menuRowLabel {
                rowLabel(localizationManager.localized("settings.language"), icon: "globe", tint: .skyPrimary)
            } trailing: {
                localizationManager.currentLanguage.uppercased()
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(loc("settings.language"))
        .accessibilityValue(localizationManager.currentLanguage.uppercased())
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
        .environmentObject(ModerationWorkspaceStore(preview: true))
}
