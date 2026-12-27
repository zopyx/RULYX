import SwiftUI

// MARK: - Settings View

/// The Settings tab providing user-configurable preferences.
///
/// Sections:
/// - **Preferences**: appearance mode (light/dark/system) and language picker
/// - **Security**: biometric lock toggle and auto-lock timeout (only shown when
///   biometrics are available on the device)
/// - **AI**: navigation to AI model management
/// - **Internal**: beta features toggle, debug mode toggle, clear cache, and
///   a hidden HTTP request debug view (revealed by double-tapping the section header)
struct SettingsView: View {
    // MARK: - Properties

    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @EnvironmentObject private var appLockManager: AppLockManager
    @EnvironmentObject private var httpRequestDebugStore: HTTPRequestDebugStore
    @EnvironmentObject private var aiService: LiveAIService
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var internalListStore: InternalListStore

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
                // MARK: Preferences Section

                Section {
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
                } header: {
                    Text(localizationManager.localized("settings.preferences"))
                }

                Section {
                    Toggle(isOn: $autoBlockBackEnabled) {
                        settingLabel(loc("settings.autoblock"), icon: "shield.checkered", tint: .successGreen)
                    }
                    .accessibilityHint(loc("settings.autoblock.hint"))

                    if autoBlockBackEnabled {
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

                    Toggle(isOn: $confirmBlocks) {
                        settingLabel(loc("settings.confirm_blocks"), icon: "hand.raised", tint: .errorRed)
                    }

                    Toggle(isOn: $confirmUnfollow) {
                        settingLabel(loc("settings.confirm_unfollow"), icon: "person.badge.minus", tint: .skyPrimary)
                    }

                    NavigationLink {
                        AutoBlockListPickerView()
                            .environmentObject(container)
                            .environmentObject(accountStore)
                            .environmentObject(internalListStore)
                            .environmentObject(localizationManager)
                    } label: {
                        settingLabel(loc("settings.autoblock.lists"), icon: "list.bullet.clipboard", tint: .successGreen)
                    }
                } header: {
                    Text(loc("settings.moderation"))
                } footer: {
                    Text(loc("settings.autoblock.footer"))
                }

                // MARK: Security Section (Biometrics)

                if appLockManager.isBiometricsAvailable {
                    Section {
                        Toggle(isOn: $appLockManager.isEnabled) {
                            settingLabel(loc("settings.biometric_lock").replacingOccurrences(of: "{biometric}", with: appLockManager.biometricLabel), icon: biometricIcon, tint: .successGreen)
                        }

                        if appLockManager.isEnabled {
                            Picker(loc("settings.auto_lock"), selection: $appLockManager.timeoutMinutes) {
                                Text(loc: "settings.auto_lock.immediately").tag(0)
                                Text(loc: "settings.auto_lock.1min").tag(1)
                                Text(loc: "settings.auto_lock.5min").tag(5)
                                Text(loc: "settings.auto_lock.15min").tag(15)
                                Text(loc: "settings.auto_lock.30min").tag(30)
                            }
                        }
                    } header: {
                        Text(loc: "settings.security")
                    } footer: {
                        if appLockManager.isEnabled {
                            Text(loc("settings.biometric_footer").replacingOccurrences(of: "{biometric}", with: appLockManager.biometricLabel))
                        }
                    }
                }

                // MARK: AI Section

                Section {
                    NavigationLink {
                        AIModelManagementView()
                            .environmentObject(aiService)
                            .environmentObject(localizationManager)
                    } label: {
                        settingLabel(localizationManager.localized("ai.models.title"), icon: "brain", tint: .skyPurple)
                    }
                } header: {
                    Text(localizationManager.localized("settings.ai"))
                }

                // MARK: Internal Section

                Section {
                    Toggle(isOn: $showBetaFeatures) {
                        settingLabel(localizationManager.localized("settings.beta_features"), icon: "flask", tint: .warningOrange)
                    }

                    Toggle(isOn: $debugMode) {
                        settingLabel(localizationManager.localized("settings.debug"), icon: "wrench.adjustable", tint: .secondary)
                    }
                    .accessibilityHint(loc: "settings.debug_tools.hint")

                    if debugMode {
                        Toggle(isOn: $performanceOverlayEnabled) {
                            settingLabel("Performance Overlay", icon: "chart.bar.fill", tint: .skyPrimary)
                        }

                        Toggle(isOn: $showDangerousOperations) {
                            settingLabel(localizationManager.localized("settings.dangerous_operations"), icon: "exclamationmark.triangle.fill", tint: .warningOrange)
                        }
                        .accessibilityHint(loc: "settings.dangerous_operations.hint")

                        Button {
                            isShowingHTTPRequestDebugView = true
                        } label: {
                            settingLabel(localizationManager.localized("debug.http.title"), icon: "antenna.radiowaves.left.and.right", tint: .skyPrimary)
                        }
                    }

                    Button(role: .destructive) {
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
                } header: {
                    HStack {
                        Text(localizationManager.localized("settings.internal"))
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
            .pageTitle(localizationManager.localized("settings.title"))

            // MARK: Sheet — HTTP Request Debug View

            .sheet(isPresented: $isShowingHTTPRequestDebugView) {
                NavigationStack {
                    HTTPRequestDebugView()
                        .environmentObject(httpRequestDebugStore)
                        .environmentObject(localizationManager)
                }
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
                }
                Button(localizationManager.localized("settings.cancel"), role: .cancel) {}
            } message: {
                Text(localizationManager.localized("settings.clear_cache.message"))
            }
        }
    }

    // MARK: - Private Helpers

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
}
