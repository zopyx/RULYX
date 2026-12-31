import SwiftUI

// MARK: - Info View

/// The Info tab providing an overview of the app, feature descriptions, and legal information.
///
/// ## Tabs
/// - **Overview**: hero card with logo, claims grid (free, open-source, no tracking, no ads),
///   GitHub link, security note, and version/build info.
/// - **Features**: detailed breakdown of moderation, export, and list management features.
/// - **Legal**: author info, links to website/imprint/privacy, license, third-party services
///   public indexes, and data classification details.
///
/// ## Easter Eggs
/// - **Triple-tap** the logo → replays the splash screen animation.
/// - **Quadruple-tap** the logo → opens a hidden diagnostics view showing device info,
///   orientation, accessibility settings, and app version.
struct InfoView: View {
    // MARK: - Properties

    @EnvironmentObject private var localizationManager: LocalizationManager

    /// The currently selected info tab (overview / features / legal).
    @State private var selectedTab: InfoTab = .overview

    /// Controls the splash screen replay overlay (triggered by triple-tapping the logo).
    @State private var showSplashReplay = false

    /// Controls the hidden debug diagnostics sheet (triggered by quadruple-tapping the logo).
    @State private var showDebugInfo = false

    /// The three segmented-picker tabs within the Info view.
    enum InfoTab: String, CaseIterable {
        case overview = "Overview"
        case features = "Features"
        case legal = "Legal"
    }

    // MARK: - Body

    var body: some View {
        ZStack {
            Color.rulyxCanvas
                .ignoresSafeArea()

            NavigationStack {
                VStack(spacing: 0) {
                    // MARK: Segmented Tab Picker

                    Picker(selection: $selectedTab) {
                        ForEach(InfoTab.allCases, id: \.self) { tab in
                            Text(verbatim: localizationManager.localized("info.\(tab.rawValue.lowercased())")).tag(tab)
                        }
                    } label: {
                        Text(verbatim: localizationManager.localized("info.section"))
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)

                    // MARK: Tab Content

                    ScrollView {
                        VStack(spacing: RulyxSpacing.md) {
                            switch selectedTab {
                            case .overview: overviewTab
                            case .features: featuresTab
                            case .legal: legalTab
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.top, 4)
                        .padding(.bottom, RulyxSpacing.xl)
                    }
                }
                // Suppresses the navigation bar title since the view provides its
                // own visual identity via the logo and segmented tabs.
                .navigationTitle("")
                .toolbarTitleDisplayMode(.inline)
                .toolbarBackground(.hidden, for: .navigationBar)
            }
        }

        // MARK: Splash Replay Overlay

        .overlay {
            if showSplashReplay {
                SplashScreenView(isActive: $showSplashReplay)
                    .transition(.opacity)
                    .zIndex(100)
            }
        }

        // MARK: Debug Info Sheet

        .sheet(isPresented: $showDebugInfo) {
            DebugInfoView()
                .environmentObject(localizationManager)
        }
    }

    // MARK: - Overview Tab

    private var overviewTab: some View {
        VStack(spacing: RulyxSpacing.md) {
            heroCard
            claimsGrid
            openSourceCard
            securityNote

            // MARK: Version / Build Row

            HStack(spacing: RulyxSpacing.sm) {
                RulyxIconTile(systemImage: "clock", tint: .skyPrimary, size: 30)

                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: versionString)
                        .font(.subheadline.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(.primary)
                    Text(buildDate)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: RulyxSpacing.xxs)
            }
            .padding(.horizontal, RulyxSpacing.md)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
    }

    /// Reads `CFBundleShortVersionString` and `CFBundleVersion` from Info.plist.
    private var versionString: String {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "?"
        return "v\(version) (\(build))"
    }

    /// Reads the executable's modification date as a proxy for build date.
    /// Formatted as UTC via `SharedDateFormatters.buildTimestampUTC`.
    private var buildDate: String {
        if let url = Bundle.main.executableURL,
           let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let date = attrs[.modificationDate] as? Date
        {
            return SharedDateFormatters.buildTimestampUTC.string(from: date)
        }
        return "Unknown"
    }

    /// The hero card with the RULYX logo.
    /// - **Triple-tap** replays the splash screen.
    /// - **Quadruple-tap** opens the hidden debug diagnostics sheet.
    private var heroCard: some View {
        VStack(spacing: RulyxSpacing.sm) {
            Image("RulyxLogo")
                .resizable()
                .scaledToFit()
                .frame(height: 96)
                .onTapGesture(count: 3) { showSplashReplay = true }
                // Hidden easter egg: quadruple-tap opens debug diagnostics.
                // Uses `highPriorityGesture` to ensure it takes precedence over
                // the triple-tap gesture.
                .highPriorityGesture(TapGesture(count: 4).onEnded { showDebugInfo = true })

            Text(verbatim: localizationManager.localized("onboarding.title"))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, RulyxSpacing.xl)
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
    }

    /// 2×2 grid of claim tiles: free, open-source, no tracking, no ads.
    private var claimsGrid: some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: RulyxSpacing.sm) {
            claimTile(icon: "dollarsign.circle.fill", text: localizationManager.localized("info.claim.free"), color: .skyPrimary)
            claimTile(icon: "swift", text: localizationManager.localized("info.claim.opensource"), color: .skyAccent)
            claimTile(icon: "hand.raised.slash.fill", text: localizationManager.localized("info.claim.notracking"), color: Color(red: 0.05, green: 0.70, blue: 0.60))
            claimTile(icon: "rectangle.slash", text: localizationManager.localized("info.claim.noads"), color: .skyOrange)
        }
    }

    /// Card linking to the GitHub repository.
    private var openSourceCard: some View {
        Link(destination: URL(string: "https://github.com/zopyx/RULYX")!) {
            HStack(spacing: RulyxSpacing.sm) {
                RulyxIconTile(systemImage: "chevron.left.forwardslash.chevron.right", tint: .skyPrimary, size: 30)

                VStack(alignment: .leading, spacing: 1) {
                    Text(verbatim: localizationManager.localized("info.view_github"))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(verbatim: localizationManager.localized("info.github_url"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: RulyxSpacing.xxs)

                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, RulyxSpacing.md)
            .padding(.vertical, 10)
            .frame(minHeight: 44)
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
        .tint(.primary)
        .accessibilityLabel(loc: "info.github.label")
        .accessibilityHint(loc: "info.github.hint")
    }

    /// Note explaining that credentials are stored in the Keychain, not UserDefaults.
    private var securityNote: some View {
        HStack(alignment: .top, spacing: RulyxSpacing.sm) {
            RulyxIconTile(systemImage: "lock.shield", tint: .skyPrimary, size: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: localizationManager.localized("info.keychain.title"))
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                Text(verbatim: localizationManager.localized("info.keychain.desc"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: RulyxSpacing.xxs)
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
    }

    // MARK: - Features Tab

    /// Feature cards describing moderation lists, data export, and block management.
    private var featuresTab: some View {
        VStack(spacing: RulyxSpacing.sm) {
            featureCard(
                icon: "checklist.checked",
                color: .skyPrimary,
                title: localizationManager.localized("info.feature.lists"),
                items: [
                    loc("info.feature.lists.browse"),
                    loc("info.feature.lists.bulk"),
                    loc("info.feature.lists.import"),
                    loc("info.feature.lists.export"),
                ]
            )

            featureCard(
                icon: "rectangle.split.3x1",
                color: .skyOrange,
                title: localizationManager.localized("info.feature.export"),
                items: [
                    loc("info.feature.export.posts"),
                    loc("info.feature.export.media"),
                    loc("info.feature.export.download"),
                ]
            )

            featureCard(
                icon: "hand.raised.square.on.square",
                color: .skyAccent,
                title: localizationManager.localized("info.feature.moderation"),
                items: [
                    loc("info.feature.moderation.block"),
                    loc("info.feature.moderation.block_all"),
                    loc("info.feature.moderation.membership"),
                ]
            )
        }
    }

    // MARK: - Legal Tab

    /// Legal info: author, website, imprint, privacy, license, third-party
    /// services, and data classification.
    private var legalTab: some View {
        VStack(spacing: RulyxSpacing.sm) {
            VStack(spacing: 0) {
                legalRow(icon: "person.crop.square", title: localizationManager.localized("info.legal.author"), value: "Andreas Jung")

                rowDivider

                Link(destination: URL(string: "https://www.py-consultant.com/")!) {
                    legalRow(icon: "globe", title: localizationManager.localized("info.legal.website"), value: "py-consultant.com", link: true)
                }
                .tint(.primary)
                .accessibilityLabel(loc: "info.website.label")
                .accessibilityHint(loc: "info.website.hint")

                rowDivider

                Link(destination: URL(string: "https://www.py-consultant.com/imprint-privacy.html")!) {
                    legalRow(icon: "doc.text", title: localizationManager.localized("info.legal.imprint"), link: true)
                }
                .tint(.primary)
                .accessibilityLabel(loc: "info.imprint.label")
                .accessibilityHint(loc: "info.imprint.hint")

                rowDivider

                Link(destination: URL(string: "https://www.py-consultant.com/imprint-privacy.html")!) {
                    legalRow(icon: "hand.raised", title: localizationManager.localized("info.legal.privacy"), link: true)
                }
                .tint(.primary)
                .accessibilityLabel(loc: "info.privacy.label")
                .accessibilityHint(loc: "info.privacy.hint")

                rowDivider

                legalRow(icon: "doc.text.magnifyingglass", title: localizationManager.localized("info.legal.license"), value: localizationManager.localized("info.legal.license_value"))

                rowDivider

                Link(destination: URL(string: "https://github.com/zopyx/RULYX")!) {
                    legalRow(icon: "chevron.left.forwardslash.chevron.right", title: localizationManager.localized("info.view_github"), value: "github.com/zopyx/RULYX", link: true)
                }
                .tint(.primary)
                .accessibilityLabel(loc: "info.github.label")
                .accessibilityHint(loc: "info.github.hint")
            }
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)

            // MARK: Third-Party Services

            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: localizationManager.localized("info.third_party"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.top, 10)
                    .padding(.bottom, 4)

                Link(destination: URL(string: "https://constellation.microcosm.blue")!) {
                    legalRow(
                        icon: "cloud",
                        title: localizationManager.localized("info.legal.constellation"),
                        value: "constellation.microcosm.blue",
                        link: true
                    )
                }
                .tint(.primary)
                .accessibilityLabel(loc("info.constellation.label"))
                .accessibilityHint(loc("info.constellation.hint"))

                rowDivider

                Link(destination: URL(string: "https://public.api.bsky.app")!) {
                    legalRow(
                        icon: "cloud",
                        title: localizationManager.localized("info.legal.appview"),
                        value: "public.api.bsky.app",
                        link: true
                    )
                }
                .tint(.primary)
                .accessibilityLabel(loc("info.appview.label"))
                .accessibilityHint(loc("info.appview.hint"))

                Text(verbatim: localizationManager.localized("info.sources.desc"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.top, 4)
                    .padding(.bottom, 10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)

            // MARK: Data Classification

            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: localizationManager.localized("info.data_classification"))
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.top, 10)
                    .padding(.bottom, 4)

                dataRow(label: localizationManager.localized("info.data.account"), value: localizationManager.localized("info.data.account_value"))

                rowDivider

                dataRow(label: localizationManager.localized("info.data.api"), value: localizationManager.localized("info.data.api_value"))

                rowDivider

                dataRow(label: localizationManager.localized("info.data.audit"), value: localizationManager.localized("info.data.audit_value"))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
    }

    // MARK: - Reusable Components

    /// A single tile in the 2×2 claims grid (free, open-source, no tracking, no ads).
    private func claimTile(icon: String, text: String, color: Color) -> some View {
        HStack(spacing: RulyxSpacing.xs) {
            RulyxIconTile(systemImage: icon, tint: color, size: 26)
            Text(text)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, RulyxSpacing.xs + 2)
        .padding(.vertical, RulyxSpacing.sm)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
    }

    /// A feature card with a title and bullet-pointed list of capabilities.
    private func featureCard(icon: String, color: Color, title: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            HStack(spacing: RulyxSpacing.sm) {
                RulyxIconTile(systemImage: icon, tint: color, size: 28)

                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
            }

            VStack(alignment: .leading, spacing: 6) {
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .top, spacing: 8) {
                        Circle()
                            .fill(color)
                            .frame(width: 4, height: 4)
                            .padding(.top, 5)

                        Text(item)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .padding(.leading, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, 10)
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
    }

    /// A dense legal row: icon tile, title, optional value, and optional external-link arrow.
    private func legalRow(icon: String, title: String, value: String? = nil, link: Bool = false) -> some View {
        HStack(spacing: RulyxSpacing.sm) {
            RulyxIconTile(systemImage: icon, tint: .skyAccent, size: 28)

            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let value {
                    Text(value)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: RulyxSpacing.xxs)

            if link {
                Image(systemName: "arrow.up.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
        }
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

    /// A label + value row used in the data classification section.
    private func dataRow(label: String, value: String) -> some View {
        HStack(spacing: RulyxSpacing.sm) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer(minLength: RulyxSpacing.xs)
            Text(value)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.primary)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, 10)
        .frame(minHeight: 40)
    }
}

// MARK: - Debug Info View

/// Hidden diagnostics screen accessible by quadruple-tapping the RULYX logo
/// on the Info tab's overview section.
///
/// Displays device model, iOS version, screen dimensions, orientation, low-power
/// mode, thermal state, accessibility settings, and app version/build info.
private struct DebugInfoView: View {
    @EnvironmentObject private var localizationManager: LocalizationManager
    @Environment(\.dismiss) private var dismiss

    /// Collected diagnostics tuples (label, value) populated on appear.
    @State private var diagnostics: [(String, String)] = []

    var body: some View {
        NavigationStack {
            List {
                VStack(spacing: 0) {
                    ForEach(diagnostics.indices, id: \.self) { i in
                        let item = diagnostics[i]
                        HStack(spacing: RulyxSpacing.sm) {
                            Text(item.0)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer(minLength: RulyxSpacing.xs)
                            Text(item.1)
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.primary)
                                .multilineTextAlignment(.trailing)
                        }
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 8)
                        .frame(minHeight: 40)
                        if i != diagnostics.count - 1 {
                            Rectangle()
                                .fill(Color.rulyxSeparator)
                                .frame(height: 1)
                                .padding(.leading, RulyxSpacing.md)
                        }
                    }
                }
                .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .pageTitle(localizationManager.localized("debug.diagnostics"))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    HStack {
                        Button {
                            // Copies all diagnostics as tab-separated text to the clipboard.
                            let text = diagnostics.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
                            UIPasteboard.general.string = text
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                        .accessibilityLabel(localizationManager.localized("post.copy"))

                        ToolbarCloseButton()
                    }
                }
            }
            // Collects diagnostics on view appearance.
            .task { diagnostics = collectDiagnostics() }
        }
    }

    /// Gathers device, OS, accessibility, and app version information for diagnostics.
    private func collectDiagnostics() -> [(String, String)] {
        let device = UIDevice.current
        let screen = UIScreen.main
        let app = Bundle.main
        let process = ProcessInfo.processInfo

        var result: [(String, String)] = []
        let add = { (label: String, value: String) in result.append((label, value)) }

        add("Device Model", deviceModelName)
        add("Device Class", UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")
        add("iOS Version", "\(device.systemName) \(device.systemVersion)")
        add("Screen Size", "\(Int(screen.bounds.width))×\(Int(screen.bounds.height)) pt")
        add("Screen Scale", "\(Int(screen.scale))×")
        add("Screen Native", "\(Int(screen.nativeBounds.width))×\(Int(screen.nativeBounds.height)) px")
        add("Orientation", interfaceOrientation)
        add("Low Power Mode", process.isLowPowerModeEnabled ? "Yes" : "No")
        add("Thermal State", thermalState)
        add("App Language", localizationManager.currentLanguage)
        add("Device Language", Locale.current.language.languageCode?.identifier ?? "-")
        add("Region", Locale.current.region?.identifier ?? "-")
        add("Reduce Motion", UIAccessibility.isReduceMotionEnabled ? "Yes" : "No")
        add("Reduce Transparency", UIAccessibility.isReduceTransparencyEnabled ? "Yes" : "No")
        add("Bold Text", UIAccessibility.isBoldTextEnabled ? "Yes" : "No")
        add("Larger Text", UIAccessibility.isDarkerSystemColorsEnabled ? "Yes" : "No")
        add("Content Size", UIApplication.shared.preferredContentSizeCategory.rawValue)
        add("Total Disk", byteCount(process.physicalMemory))
        add("Thermal State", process.thermalState == .nominal ? "Nominal" : process.thermalState == .fair ? "Fair" : process.thermalState == .serious ? "Serious" : "Critical")
        add("Build Date", buildDate)
        let ver = app.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let bld = app.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        add("Version", "v\(ver) (\(bld))")
        add("App Version", ver)
        add("App Build", bld)

        return result
    }

    /// Reads the device model via `sysctlbyname("hw.machine")`.
    private var deviceModelName: String {
        var size = 0
        sysctlbyname("hw.machine", nil, &size, nil, 0)
        var machine = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.machine", &machine, &size, nil, 0)
        let data = Data(bytes: machine, count: machine.count)
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .init(charactersIn: "\0")) ?? ""
    }

    /// Returns a human-readable string for the current interface orientation.
    private var interfaceOrientation: String {
        let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene
        switch scene?.interfaceOrientation {
        case .portrait: return "Portrait"
        case .landscapeLeft: return "Landscape Left"
        case .landscapeRight: return "Landscape Right"
        case .portraitUpsideDown: return "Portrait Upside Down"
        default: return "Unknown"
        }
    }

    /// Returns a human-readable string for the current thermal state.
    private var thermalState: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: "Nominal"
        case .fair: "Fair"
        case .serious: "Serious"
        case .critical: "Critical"
        @unknown default: "Unknown"
        }
    }

    /// Reads the executable's modification date as a proxy for build date (UTC).
    private var buildDate: String {
        if let url = Bundle.main.executableURL,
           let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
           let date = attrs[.modificationDate] as? Date
        {
            return SharedDateFormatters.buildTimestampUTC.string(from: date)
        }
        return "Unknown"
    }

    /// Formats a byte count as a human-readable memory string.
    private func byteCount(_ bytes: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        return formatter.string(fromByteCount: Int64(bytes))
    }
}

// MARK: - Preview

#Preview {
    InfoView()
}
