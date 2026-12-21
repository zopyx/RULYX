import SwiftUI

// MARK: - Tab Bar Item Data

private struct TabBarItem: Identifiable {
    let tab: WorkspaceTab
    let icon: String
    let label: String

    var id: WorkspaceTab {
        tab
    }
}

// MARK: - Root View

/// The main tab-based view hierarchy with a custom bottom bar that includes
/// the account switcher as an integrated tab item.
struct RootView: View {
    // MARK: - Properties

    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @EnvironmentObject private var chatStore: ChatStore

    /// Accessibility gates: the tab bar keeps its captions only while they are legible, and the
    /// account-switch overlay stops animating when Reduce Motion is on.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// UserDefaults key `"hasSeenOnboarding"`: whether the first-launch onboarding
    /// has been shown. Suppresses the onboarding sheet on subsequent launches.
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false

    /// Account that needs a fresh app password after an authentication failure.
    @State private var reauthRequest: ReauthenticationRequest?
    /// Keeps the shared auth-failure state subscribed before any error surface renders.
    @ObservedObject private var reauthenticationState = ReauthenticationPromptState.shared

    /// UserDefaults key `"appearanceMode"`: the user's preferred color scheme.
    /// Values: `"light"`, `"dark"`, or `"system"` (default).
    @AppStorage("appearanceMode") private var appearanceMode: String = "system"

    /// UserDefaults key `"performanceOverlayEnabled"`: show the performance monitor overlay.
    @AppStorage("performanceOverlayEnabled") private var performanceOverlayEnabled = false
    /// Tracks three-finger triple-tap to toggle overlay visibility.
    @State private var overlayVisible = false

    /// Namespace for the sliding selection pill in the floating tab bar.
    @Namespace private var tabSelectionNamespace

    /// Converts the `appearanceMode` string to a SwiftUI `ColorScheme?`.
    /// Returns `.light`, `.dark`, or `nil` for system-following mode.
    private var preferredScheme: ColorScheme? {
        switch appearanceMode {
        case "light": .light
        case "dark": .dark
        default: nil
        }
    }

    private let tabBarItems: [TabBarItem] = [
        TabBarItem(tab: .triage, icon: "tray.full", label: "tab.triage"),
        TabBarItem(tab: .lists, icon: "list.bullet.rectangle", label: "tab.lists"),
        TabBarItem(tab: .lookup, icon: "magnifyingglass", label: "tab.lookup"),
        TabBarItem(tab: .me, icon: "person.crop.circle", label: "tab.me"),
    ]

    private struct TabBarItemView: View {
        let item: TabBarItem
        let isSelected: Bool
        let localizationManager: LocalizationManager
        let tint: Color

        /// At accessibility sizes the caption cannot be rendered legibly inside a ~45pt slot, so
        /// the slot falls back to its icon — the icon is the same shape VoiceOver announces.
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize

        var body: some View {
            VStack(spacing: 3) {
                Image(systemName: item.icon)
                    .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                    .scaledToFit()
                if !dynamicTypeSize.isAccessibilitySize {
                    Text(localizationManager.localized(item.label))
                        .font(.caption2)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .multilineTextAlignment(.center)
                }
            }
            .foregroundStyle(isSelected ? tint : Color(uiColor: .secondaryLabel))
        }
    }

    // MARK: - Body

    var body: some View {
        mainBody
            .onReceive(NotificationCenter.default.publisher(for: .authenticationFailed)) { notification in
                presentReauthentication(for: notification)
            }
            .onAppear {
                presentReauthenticationIfNeeded()
            }
            .onChange(of: reauthenticationState.isAuthFailure) { _, isAuthFailure in
                if isAuthFailure {
                    presentReauthenticationIfNeeded()
                }
            }
            .sheet(item: $reauthRequest) { request in
                ReauthenticationSheet(request: request)
            }
    }

    private func presentReauthentication(for notification: Notification) {
        let accountID = (notification.userInfo?["accountID"] as? String).flatMap(UUID.init)
        presentReauthentication(
            accountID: accountID,
            reason: notification.userInfo?["message"] as? String
        )
    }

    private func presentReauthenticationIfNeeded() {
        guard reauthenticationState.isAuthFailure else { return }
        presentReauthentication(
            accountID: reauthenticationState.failedAccountID,
            reason: reauthenticationState.reason
        )
    }

    private func presentReauthentication(accountID: UUID?, reason: String?) {
        guard reauthRequest == nil else { return }
        let account = accountID.flatMap { id in
            accountStore.accounts.first { $0.id == id }
        } ?? accountStore.activeAccount
        guard let account else { return }
        reauthRequest = ReauthenticationRequest(
            account: account,
            reason: reason
        )
    }

    private var mainBody: some View {
        VStack(spacing: 0) {
            ZStack {
                switch workspaceStore.selectedTab {
                case .triage: TriageView()
                case .lists: ModerationSplitView()
                case .lookup: LookupView()
                case .me: MeView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.bottom, 8)
        }
        .safeAreaInset(edge: .top) {
            if let statusMessage = chatStore.statusMessage {
                ChatStatusBanner(message: statusMessage)
            }
        }
        .safeAreaInset(edge: .bottom) {
            floatingTabBar
        }
        .preferredColorScheme(preferredScheme)
        .environment(\.locale, localizationManager.locale)
        .environment(\.layoutDirection, localizationManager.layoutDirection)
        // Full-screen, not a `.sheet`: on iPad (iPhone-compatibility mode) a form sheet renders
        // its presenting content as an empty black area, so the first launch looked like a black
        // screen with a floating white card. A full-screen cover also matches what onboarding is.
        .fullScreenCover(isPresented: .init(get: { !hasSeenOnboarding }, set: { hasSeenOnboarding = !$0 })) {
            onboardingContent
        }
        .overlay(alignment: .top) {
            if overlayVisible || performanceOverlayEnabled {
                PerformanceMonitorOverlay()
                    .environmentObject(HTTPRequestDebugStore.shared)
            }
        }
        .highPriorityGesture(threeFingerGesture)
    }

    // MARK: - Floating Tab Bar

    /// The floating Liquid Glass tab bar. Slots are sized to the available width and slide
    /// horizontally whenever they no longer fit (small device, large Dynamic Type).
    private var floatingTabBar: some View {
        FloatingGlassToolbar(
            itemCount: tabBarItems.count,
            selectedID: workspaceStore.selectedTab.rawValue
        ) { itemWidth in
            ForEach(tabBarItems) { item in
                tabBarButton(for: item, itemWidth: itemWidth)
                    .id(item.tab.rawValue)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
    }

    /// A single tab slot in the floating bar.
    private func tabBarButton(for item: TabBarItem, itemWidth: CGFloat) -> some View {
        let isSelected = workspaceStore.selectedTab == item.tab

        return Button {
            if isSelected, item.tab == .lists {
                workspaceStore.returnToModerationRoot()
            } else {
                workspaceStore.selectedTab = item.tab
            }
        } label: {
            TabBarItemView(
                item: item,
                isSelected: isSelected,
                localizationManager: localizationManager,
                tint: .skyPrimary
            )
            .frame(width: itemWidth)
            .frame(maxHeight: .infinity)
            .contentShape(Capsule())
            .appHoverLift()
            .background {
                if isSelected {
                    selectionIndicator
                        .matchedGeometryEffect(id: "tabSelection", in: tabSelectionNamespace)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tab-\(item.tab.rawValue)")
    }

    /// The pill behind the selected slot.
    ///
    /// Deliberately a plain tinted capsule, not a second `glassEffect`: a tinted glass shape
    /// nested in the bar's own glass renders as an oversized opaque blob on iOS 26 (and
    /// `matchedGeometryEffect` makes it morph). The bar carries the Liquid Glass look.
    private var selectionIndicator: some View {
        Capsule()
            .fill(Color.skyPrimary.opacity(0.16))
            .padding(.vertical, 5)
    }

    /// Three-finger triple-tap gesture that toggles the performance overlay.
    /// Disabled when VoiceOver is running.
    private var threeFingerGesture: some Gesture {
        if UIAccessibility.isVoiceOverRunning {
            return TapGesture().onEnded {}
        }
        return TapGesture(count: 3)
            .onEnded { overlayVisible.toggle() }
    }

    private var onboardingContent: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    // MARK: Header

                    VStack(spacing: 8) {
                        Image(systemName: "checklist.checked")
                            .font(.system(size: 48))
                            .foregroundStyle(Color.skyPrimary)
                        Image("RulyxLogo")
                            .resizable()
                            .scaledToFit()
                            .frame(height: 36)
                        Text(verbatim: localizationManager.localized("onboarding.title"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Text(verbatim: localizationManager.localized("onboarding.subtitle"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 32)

                    // MARK: Feature Rows

                    VStack(alignment: .leading, spacing: 16) {
                        OnboardingRow(icon: "checklist.checked", color: .skyPrimary, title: localizationManager.localized("tab.moderation"), description: localizationManager.localized("onboarding.moderation.desc"))
                        OnboardingRow(icon: "person.circle", color: .skyPrimary, title: localizationManager.localized("tab.accounts"), description: localizationManager.localized("onboarding.accounts.desc"))
                        OnboardingRow(icon: "gearshape", color: .orange, title: localizationManager.localized("tab.settings"), description: localizationManager.localized("onboarding.settings.desc"))
                        OnboardingRow(icon: "sparkles.rectangle.stack", color: .purple, title: localizationManager.localized("tab.info"), description: localizationManager.localized("onboarding.info.desc"))
                    }

                    // MARK: Get Started Button

                    Button {
                        hasSeenOnboarding = true
                    } label: {
                        Text(verbatim: localizationManager.localized("onboarding.get_started"))
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    .buttonStyle(.borderedProminent)
                    // Custom glass-material prominent button style used consistently
                    // throughout the app for primary action buttons.
                    .glassProminentButton()
                    .padding(.horizontal)
                }
                .padding()
            }
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(localizationManager.localized("onboarding.close")) {
                        hasSeenOnboarding = true
                    }
                    .accessibilityLabel(loc: "onboarding.close.label")
                    .accessibilityIdentifier("Close")
                }
            }
        }
    }

    // MARK: - Private Helpers

    /// The bottom safe area inset for the custom tab bar.
    private var safeAreaBottomInset: CGFloat {
        if let windowScene = UIApplication.shared.connectedScenes.first as? UIWindowScene,
           let window = windowScene.windows.first
        {
            _ = window.safeAreaInsets.bottom
        }
        return 0
    }
}

// MARK: - Preview

#Preview {
    RootView()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
        .environmentObject(ModerationWorkspaceStore(preview: true))
}
