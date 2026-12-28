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

    /// Accessibility gates: the tab bar keeps its captions only while they are legible, and the
    /// account-switch overlay stops animating when Reduce Motion is on.
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// On regular-width iPad windows the app uses a sidebar split layout instead of the
    /// bottom floating tab bar; compact widths (iPhone, iPad Slide Over) keep the tab bar.
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// UserDefaults key `"hasSeenOnboarding"`: whether the first-launch onboarding
    /// has been shown. Suppresses the onboarding sheet on subsequent launches.
    @AppStorage("hasSeenOnboarding") private var hasSeenOnboarding = false

    /// UserDefaults key `"hasSeenUXOnboarding"`: whether the 3-step UX explainer
    /// (active account vs preferred search account vs internal lists) was shown.
    @AppStorage("hasSeenUXOnboarding") private var hasSeenUXOnboarding = false

    /// Controls the account switcher sheet from the tab bar.
    @State private var showAccountSwitcher = false

    /// Controls the UX explainer overlay (shown once after the main onboarding).
    @State private var showUXOnboarding = false

    /// Controls the global search sheet.
    @State private var showGlobalSearch = false

    /// Account currently being switched to; drives the switching overlay animation.
    @State private var switchingAccount: AppAccount?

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
        TabBarItem(tab: .moderation, icon: "checklist.checked", label: "tab.moderation"),
        TabBarItem(tab: .timeline, icon: "clock.arrow.circlepath", label: "tab.timeline"),
        TabBarItem(tab: .notifications, icon: "bell", label: "tab.notifications"),
        TabBarItem(tab: .chat, icon: "bubble.left.and.bubble.right", label: "tab.chat"),
        TabBarItem(tab: .info, icon: "sparkles.rectangle.stack", label: "tab.info"),
        TabBarItem(tab: .settings, icon: "gearshape", label: "tab.settings"),
    ]

    private struct TabBarItemView: View {
        let item: TabBarItem
        let isSelected: Bool
        let localizationManager: LocalizationManager
        let tint: Color

        /// At accessibility sizes the caption cannot be rendered legibly inside a slot, so
        /// the slot falls back to its icon — the icon is the same shape VoiceOver announces.
        @Environment(\.dynamicTypeSize) private var dynamicTypeSize

        var body: some View {
            Group {
                if isSelected, !dynamicTypeSize.isAccessibilitySize {
                    HStack(spacing: 4) {
                        icon
                        Text(localizationManager.localized(item.label))
                            .font(.caption2.weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                } else {
                    icon
                }
            }
            .foregroundStyle(isSelected ? tint : Color(uiColor: .secondaryLabel))
        }

        /// Filled variant of the symbol when SF Symbols ships one — the selected tab shows the
        /// solid glyph, unselected tabs stay outlined, so the active destination reads at a
        /// glance.
        private static func glyph(for name: String, filled: Bool) -> String {
            guard filled else { return name }
            let candidate = name + ".fill"
            return UIImage(systemName: candidate) != nil ? candidate : name
        }

        private var icon: some View {
            Image(systemName: Self.glyph(for: item.icon, filled: isSelected))
                .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(iconStyle)
                .scaledToFit()
        }

        /// Selected tabs show the filled glyph in the brand tint; unselected tabs keep the neutral
        /// label colour inherited from the enclosing Group (no gradient — the bar stays calm).
        private var iconStyle: AnyShapeStyle {
            guard isSelected else { return AnyShapeStyle(Color(uiColor: .secondaryLabel)) }
            return AnyShapeStyle(tint)
        }
    }

    /// The account switcher button in the bottom tab bar.
    ///
    /// A short tap switches straight to the next account (wrapping around) without opening the
    /// Accounts tab — the quick switch. The Accounts screen stays reachable through the
    /// long-press switcher sheet's "Manage Accounts" row, and a tap falls back to opening that
    /// tab when there is nothing to switch to (zero or one account, e.g. a fresh install).
    /// Long press opens the account switcher sheet from anywhere.
    private var accountSwitcherButton: some View {
        let buttonTint: Color = .skyPrimary
        let isSelected = workspaceStore.selectedTab == .account
        return Group {
            if isSelected, !dynamicTypeSize.isAccessibilitySize {
                HStack(spacing: 4) {
                    avatarSlot(tint: buttonTint, isSelected: isSelected)
                    Text(localizationManager.localized("tab.accounts"))
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                }
            } else {
                avatarSlot(tint: buttonTint, isSelected: isSelected)
            }
        }
        .foregroundStyle(isSelected ? buttonTint : Color(uiColor: .secondaryLabel))
        // Label, hint, traits and the `tab-accounts` identifier are declared by the toolbar slot,
        // which collapses this button into a single accessibility element.
        // ExclusiveGesture: long press takes priority; a quick tap fails the long press
        // and opens the Accounts tab instead of opening the switcher sheet.
        .gesture(
            LongPressGesture(minimumDuration: 0.5)
                .onEnded { _ in
                    Haptics.impact(.rigid)
                    showAccountSwitcher = true
                }
                .exclusively(before: TapGesture(count: 1).onEnded {
                    handleAccountSlotTap()
                })
        )
    }

    /// Short tap: switch straight to the next account in place (no Accounts tab in between).
    /// With fewer than two accounts there is nothing to switch to, so the tap opens the
    /// Accounts tab — the only route to the Add Account form on a fresh install.
    private func handleAccountSlotTap() {
        guard accountStore.accounts.count > 1 else {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) {
                workspaceStore.selectedTab = .account
            }
            return
        }
        cycleToNextAccount(keepingCurrentTab: true)
    }

    /// Cycles to the next account in the saved accounts list, wrapping around and skipping
    /// deactivated accounts (they cannot authenticate without fresh credentials).
    private func cycleToNextAccount(keepingCurrentTab: Bool = false) {
        guard let nextAccount = accountStore.nextSwitchableAccount() else { return }
        Haptics.selection()
        switchAccount(nextAccount, keepingCurrentTab: keepingCurrentTab)
    }

    private func switchAccount(_ account: AppAccount, keepingCurrentTab: Bool = false) {
        let generator = Haptics.preparedSelection()
        if reduceMotion {
            switchingAccount = account
        } else {
            withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                switchingAccount = account
            }
        }
        Task {
            await accountStore.switchAccount(to: account, using: container.liveClient)
            if !keepingCurrentTab {
                workspaceStore.returnToModerationRoot()
            }
            generator.selectionChanged()
            if reduceMotion {
                switchingAccount = nil
            } else {
                withAnimation(.easeOut(duration: 0.25)) {
                    switchingAccount = nil
                }
            }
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
        Group {
            if horizontalSizeClass == .regular {
                splitLayout
            } else {
                compactLayout
            }
        }
        .preferredColorScheme(preferredScheme)
        .environment(\.locale, localizationManager.locale)
        .environment(\.layoutDirection, localizationManager.layoutDirection)
        // Stackable transient banners (errors with optional Retry, confirmations).
        .noticeBanners()
        // App-wide undo snackbar, lifted above the floating tab bar (compact) or inset (iPad).
        .overlay(alignment: .bottom) {
            UndoBarHost()
                .padding(.bottom, horizontalSizeClass == .regular ? 24 : 72)
        }
        .sheet(isPresented: $showAccountSwitcher) {
            AccountSwitcherTabSheet(
                accountStore: accountStore,
                workspaceStore: workspaceStore,
                blueskyClient: container.liveClient,
                onSwitch: { account in switchAccount(account) },
                onSearch: {
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(300))
                        showGlobalSearch = true
                    }
                }
            )
        }
        .sheet(isPresented: $showGlobalSearch) {
            GlobalSearchView()
                .environmentObject(accountStore)
                .environmentObject(container)
                .environmentObject(workspaceStore)
                .environmentObject(localizationManager)
        }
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
        .overlay {
            if let account = switchingAccount {
                switchingOverlay(for: account)
            }
        }
        .overlay {
            if showUXOnboarding {
                UXOnboardingView {
                    finishUXOnboarding()
                }
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7), value: switchingAccount)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: showUXOnboarding)
        // Presents the 3-step UX explainer once, after the main onboarding has been seen.
        .task(id: hasSeenOnboarding) {
            await presentUXOnboardingIfNeeded()
        }
        .highPriorityGesture(threeFingerGesture)
    }

    // MARK: - Layouts

    /// Compact layout (iPhone, iPad Slide Over/Split View narrow): content above the floating
    /// glass tab bar.
    private var compactLayout: some View {
        VStack(spacing: 0) {
            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, 8)
        }
        .safeAreaInset(edge: .top) {
            ChatStatusBannerHost()
        }
        .safeAreaInset(edge: .bottom) {
            floatingTabBar
        }
    }

    /// Regular-width iPad layout: persistent sidebar with the app destinations and the active
    /// account, detail column showing the selected destination.
    private var splitLayout: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 250, ideal: 300, max: 340)
        } detail: {
            tabContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top) {
                    ChatStatusBannerHost()
                }
        }
        .navigationSplitViewStyle(.balanced)
    }

    /// The selected tab's root view.
    @ViewBuilder
    private var tabContent: some View {
        switch workspaceStore.selectedTab {
        case .moderation: ModerationSplitView()
        case .timeline: TimelineTab()
        case .notifications: NotificationTab()
        case .chat: ChatTab()
        case .info: InfoView()
        case .settings: SettingsView()
        case .account: AccountTabView()
        }
    }

    // MARK: - iPad Sidebar

    /// Sidebar destination selection backed by the persisted workspace tab.
    private var sidebarSelection: Binding<WorkspaceTab?> {
        Binding(
            get: { workspaceStore.selectedTab },
            set: { newValue in
                guard let newValue else { return }
                if newValue == workspaceStore.selectedTab, newValue == .moderation {
                    workspaceStore.returnToModerationRoot()
                } else {
                    workspaceStore.selectedTab = newValue
                }
            }
        )
    }

    private var sidebarContent: some View {
        List(selection: sidebarSelection) {
            Section {
                ForEach(tabBarItems) { item in
                    sidebarRow(titleKey: item.label, icon: item.icon)
                        .tag(item.tab)
                        .accessibilityIdentifier("tab-\(item.tab.rawValue)")
                }
            }
            Section {
                sidebarRow(titleKey: "tab.accounts", icon: "person.2")
                    .tag(WorkspaceTab.account)
                    .accessibilityIdentifier("tab-accounts")
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("RULYX")
        .toolbarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            sidebarAccountFooter
        }
    }

    private func sidebarRow(titleKey: String, icon: String) -> some View {
        Label {
            Text(localizationManager.localized(titleKey))
        } icon: {
            Image(systemName: icon)
        }
    }

    /// Active account row pinned to the bottom of the sidebar; tapping opens the account switcher.
    @ViewBuilder
    private var sidebarAccountFooter: some View {
        if let account = accountStore.activeAccount {
            Button {
                showAccountSwitcher = true
            } label: {
                HStack(spacing: 10) {
                    AccountAvatarView(account: account, tint: .accountTint(account.tintColor), size: 32)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(account.displayName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text("@\(account.handle)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .padding(.horizontal, 12)
                .padding(.bottom, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(loc("account.switcher.label"))
            .accessibilityAddTraits(.isButton)
        }
    }

    // MARK: - UX Onboarding

    /// Waits for the splash/onboarding transition, then shows the UX explainer once.
    private func presentUXOnboardingIfNeeded() async {
        guard hasSeenOnboarding, !hasSeenUXOnboarding, !showUXOnboarding else { return }
        try? await Task.sleep(for: .milliseconds(600))
        guard !Task.isCancelled, hasSeenOnboarding, !hasSeenUXOnboarding, !showUXOnboarding else { return }
        showUXOnboarding = true
    }

    /// Marks the UX explainer as seen and dismisses it.
    private func finishUXOnboarding() {
        hasSeenUXOnboarding = true
        showUXOnboarding = false
    }

    // MARK: - Floating Tab Bar

    /// The floating Liquid Glass tab bar. Slots are sized to the available width and slide
    /// horizontally whenever they no longer fit (small device, large Dynamic Type).
    private var floatingTabBar: some View {
        FloatingGlassToolbar(
            itemCount: tabBarItems.count + 1,
            selectedID: workspaceStore.selectedTab.rawValue
        ) { itemWidth in
            ForEach(tabBarItems) { item in
                tabBarButton(for: item, itemWidth: itemWidth)
                    .id(item.tab.rawValue)
            }

            accountSwitcherButton
                .frame(width: slotWidth(for: .account, itemWidth: itemWidth))
                .frame(maxHeight: .infinity)
                .contentShape(Capsule())
                .appHoverLift()
                .background {
                    if workspaceStore.selectedTab == .account {
                        selectionIndicator
                            .matchedGeometryEffect(id: "tabSelection", in: tabSelectionNamespace)
                    }
                }
                // The slot is a tap/long-press gesture pair, not a SwiftUI Button, so SwiftUI
                // never infers the button trait on its own. Collapse the avatar + caption into
                // ONE element and declare label, hint, trait and identifier on it — otherwise
                // the descendants inherit the trait and XCUITest finds several matches for
                // `app.buttons["tab-accounts"]`.
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(loc("account.switcher.label"))
                .accessibilityHint(loc(
                    accountStore.accounts.count > 1
                        ? "account.switcher.toolbar_hint_cycle"
                        : "account.switcher.toolbar_hint"
                ))
                .accessibilityAddTraits(.isButton)
                .accessibilityIdentifier("tab-accounts")
                .id(WorkspaceTab.account.rawValue)
        }
        .padding(.horizontal, 10)
        .padding(.bottom, 4)
    }

    /// A single tab slot in the floating bar.
    private func tabBarButton(for item: TabBarItem, itemWidth: CGFloat) -> some View {
        let isSelected = workspaceStore.selectedTab == item.tab

        return Button {
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.28)) {
                if isSelected, item.tab == .moderation {
                    workspaceStore.returnToModerationRoot()
                } else {
                    workspaceStore.selectedTab = item.tab
                }
            }
        } label: {
            TabBarItemView(
                item: item,
                isSelected: isSelected,
                localizationManager: localizationManager,
                tint: .skyPrimary
            )
            .frame(width: slotWidth(for: item.tab, itemWidth: itemWidth))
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

    /// Pill behind the selected slot.
    ///
    /// Deliberately a plain tinted capsule, not a second `glassEffect`: a tinted glass shape
    /// nested in the bar's own glass renders as an oversized opaque blob on iOS 26 (and
    /// `matchedGeometryEffect` makes it morph). The bar carries the Liquid Glass look.
    private var selectionIndicator: some View {
        Capsule()
            .fill(Color.skyPrimary.opacity(0.16))
            .padding(.vertical, 5)
    }

    /// The avatar (or placeholder) shown in the account tab slot.
    @ViewBuilder
    private func avatarSlot(tint: Color, isSelected: Bool) -> some View {
        if let account = accountStore.activeAccount {
            AccountAvatarView(account: account, tint: .accountTint(account.tintColor), size: 24)
                .overlay {
                    Circle()
                        .stroke(tint.opacity(isSelected ? 1 : 0.3), lineWidth: 2)
                }
        } else {
            Image(systemName: "person.crop.circle")
                .font(.system(size: 22))
        }
    }

    /// Slot width in the floating tab bar: the selected slot grows into a labelled capsule and
    /// the remaining slots share the rest of the bar, so all seven destinations still fit.
    /// At accessibility sizes every slot keeps the uniform icon-only width.
    private func slotWidth(for tab: WorkspaceTab, itemWidth: CGFloat) -> CGFloat {
        guard !dynamicTypeSize.isAccessibilitySize else { return itemWidth }
        let total = itemWidth * CGFloat(tabBarItems.count + 1)
        let selectedWidth = min(112, max(itemWidth, total * 0.32))
        let otherWidth = max(30, (total - selectedWidth) / CGFloat(tabBarItems.count))
        return workspaceStore.selectedTab == tab ? selectedWidth : otherWidth
    }

    /// A centered, animated overlay shown while an account switch is in progress.
    private func switchingOverlay(for account: AppAccount) -> some View {
        ZStack {
            Color.black.opacity(0.4)
                .ignoresSafeArea()
            VStack(spacing: 16) {
                AccountAvatarView(account: account, tint: .accountTint(account.tintColor), size: 56)
                Text(loc("account.switching.to").replacingOccurrences(of: "{name}", with: account.displayName))
                    .font(.headline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 28)
            .padding(.vertical, 22)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .transition(.scale(scale: 0.85).combined(with: .opacity))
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

// MARK: - Account Switcher Row

private struct AccountSwitcherRow: View {
    let account: AppAccount
    let isActive: Bool
    let isDeactivated: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                AccountAvatarView(account: account, tint: .accountTint(account.tintColor), size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.displayName)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.primary)
                    Text(account.handle)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if isActive {
                    RulyxPill(text: loc("account.active"), tone: .accent)
                }
                if isDeactivated {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(Color.warningOrange)
                }
            }
        }
        .buttonStyle(.plain)
        .disabled(isDeactivated)
    }
}

// MARK: - Account Switcher Sheet

/// Compact sheet for switching accounts from the tab bar.
private struct AccountSwitcherTabSheet: View {
    @ObservedObject var accountStore: AccountStore
    @ObservedObject var workspaceStore: ModerationWorkspaceStore
    let blueskyClient: LiveBlueskyClient
    let onSwitch: (AppAccount) -> Void
    let onSearch: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                ForEach(accountStore.accounts) { acct in
                    AccountSwitcherRow(
                        account: acct,
                        isActive: acct.id == accountStore.activeAccountID,
                        isDeactivated: accountStore.isDeactivated(acct),
                        action: { onSwitch(acct)
                            dismiss()
                        }
                    )
                }

                Button {
                    dismiss()
                    onSearch()
                } label: {
                    Label(loc("search.global.title"), systemImage: "magnifyingglass")
                        .foregroundStyle(.primary)
                }
                .accessibilityHint(loc("search.global.button_hint"))
                .listRowSeparator(.hidden)
                .accessibilityIdentifier("global-search-entry")

                Button {
                    dismiss()
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(300))
                        workspaceStore.selectedTab = .account
                    }
                } label: {
                    Label(loc("account.switcher.manage"), systemImage: "slider.horizontal.3")
                        .foregroundStyle(.primary)
                }
                .listRowSeparator(.hidden)
            }
            .listStyle(.plain)
            .listSectionSpacing(.compact)
            .environment(\.defaultMinListHeaderHeight, 0)
            .pageTitle(loc("account.switcher.title"))
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Color(.systemBackground))
    }
}

/// Renders an account avatar (async image or initial-letter placeholder).
private struct AccountAvatarView: View {
    let account: AppAccount
    let tint: Color
    let size: CGFloat

    var body: some View {
        FreshAvatarImage(url: account.avatarURL) {
            Circle()
                .fill(tint)
                .overlay {
                    Text(account.displayName.prefix(1).uppercased())
                        .font(.caption.weight(.bold))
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

// MARK: - ChatStatusBannerHost

/// Hosts the chat status banner in its own view so RootView does not observe
/// `ChatStore`. Chat polling publishes several times per minute; observing it
/// at the root invalidated the entire tab hierarchy on every publish.
private struct ChatStatusBannerHost: View {
    @EnvironmentObject private var chatStore: ChatStore

    var body: some View {
        if let statusMessage = chatStore.statusMessage {
            ChatStatusBanner(message: statusMessage)
        }
    }
}

// MARK: - Preview

#Preview {
    RootView()
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
        .environmentObject(ModerationWorkspaceStore(preview: true))
}
