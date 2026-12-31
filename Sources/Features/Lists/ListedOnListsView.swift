import SwiftUI

// MARK: - ListedOnListsView

/// Lists that a given profile belongs to, from the public index plus AppView metadata.
/// Shows list name, description, owner handle, member count, and relative date added.
///
/// The walk behind this screen is long for a well-listed profile — one metadata request per
/// owning repo — so the view renders three states: **loading** (with a determinate bar once
/// the number of lists is known), **empty**, and **content**. While the walk is still running
/// a progress row stays above the already-resolved entries, and rows whose member count is
/// still loading say so.
struct ListedOnListsView: View {
    /// The entries resolved so far; the array can grow while `isLoading` is true.
    let entries: [ListedOnListEntry]
    /// True while the "listed on" walk is still running.
    var isLoading = false
    /// Progress of the running walk, when known.
    var progress: ListedOnProgress?
    /// Error from the walk; shown when nothing could be loaded at all.
    var errorMessage: String?

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var ownerHandles: [String: String] = [:]
    @State private var memberCounts: [String: Int] = [:]
    @State private var isLoadingCounts = false

    /// Entries sorted newest-first by date added.
    private var sortedEntries: [ListedOnListEntry] {
        entries.sorted { a, b in
            date(from: a.dateAdded) > date(from: b.dateAdded)
        }
    }

    // MARK: - Body

    var body: some View {
        NavigationStack {
            ZStack {
                atmosphericBackground
                    .ignoresSafeArea()

                Group {
                    if sortedEntries.isEmpty, isLoading {
                        loadingPanel
                    } else if sortedEntries.isEmpty, let errorMessage {
                        EmptyStatePanel(title: loc("lists.listed_on.empty"), message: errorMessage)
                    } else if sortedEntries.isEmpty {
                        EmptyStatePanel(title: loc("lists.listed_on.empty"))
                    } else {
                        entriesScroll
                    }
                }
            }
            .navigationTitle("")
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    ToolbarCloseButton()
                }
            }
            .task {
                await loadOwnerHandles()
                if let account = accountStore.activeAccount,
                   let appPassword = accountStore.appPassword(for: account)
                {
                    await loadMemberCounts(account: account, appPassword: appPassword)
                }
            }
        }
    }

    // MARK: - Backdrop

    /// Light brand wash instead of the flat system gray — one cheap linear gradient.
    private var atmosphericBackground: some View {
        LinearGradient(
            colors: [Color.skyPrimary.opacity(0.10), Color(.systemGroupedBackground)],
            startPoint: .top,
            endPoint: .center
        )
    }

    // MARK: - Content

    private var entriesScroll: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                heroCard
                if isLoading {
                    progressRow
                }
                ForEach(Array(sortedEntries.enumerated()), id: \.element.id) { index, entry in
                    NavigationLink {
                        ListDetailView(
                            list: blueskyList(from: entry),
                            onListUpdated: { _ in }
                        )
                        .environmentObject(accountStore)
                    } label: {
                        cardRow(entry, rank: index + 1)
                    }
                    .buttonStyle(ShinyCardButtonStyle())
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 6)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
    }

    // MARK: - Hero

    private var heroCard: some View {
        let gradient = LinearGradient(
            colors: [Color.skyPrimary, Color.skyAccent],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        return HStack(spacing: 12) {
            Image(systemName: "list.bullet.rectangle.portrait.fill")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 38, height: 38)
                .background(.white.opacity(0.18), in: RoundedRectangle(cornerRadius: 11, style: .continuous))

            VStack(alignment: .leading, spacing: 0) {
                Text("\(sortedEntries.count)")
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .contentTransition(.numericText())
                Text(loc("lists.lists_on_profile"))
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }
            Spacer(minLength: 4)
            if isLoading {
                ProgressView()
                    .tint(.white)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(gradient, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    /// Sits above the entries while the walk is still running, so a partial screen still
    /// shows that more is coming.
    private var progressRow: some View {
        HStack(spacing: 10) {
            if let fraction = progress?.fraction {
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .tint(Color.skyPrimary)
            } else {
                ProgressView()
                    .scaleEffect(0.6)
            }
            Text(progressCaption)
                .appFont(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Color.surfacePrimary.opacity(0.7), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Loading states

    /// Fills the screen while nothing has resolved yet: a determinate bar once the list count
    /// is known, a spinner during the (open-ended) membership walk before that.
    @ViewBuilder private var loadingPanel: some View {
        if case let .lists(resolved, total) = progress, total > 0 {
            VStack(spacing: 12) {
                ProgressView(value: Double(resolved), total: Double(total))
                    .progressViewStyle(.linear)
                    .tint(Color.skyPrimary)
                Text(progressCaption)
                    .appFont(.label)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
            .frame(maxWidth: .infinity, minHeight: 120)
            .padding()
            .accessibilityElement(children: .combine)
        } else {
            LoadingPanel(message: loc("lists.listed_on.loading_memberships"))
        }
    }

    /// Localized caption of the current phase: "12 of 150 lists" once the count is known.
    private var progressCaption: String {
        switch progress {
        case .memberships, .none:
            loc("lists.listed_on.loading_memberships")
        case let .lists(resolved, total):
            loc("lists.listed_on.loading_lists")
                .replacingOccurrences(of: "{done}", with: "\(resolved)")
                .replacingOccurrences(of: "{total}", with: "\(total)")
        }
    }

    // MARK: - Rows

    /// Unique accent per list, derived from the name so the same list always gets the same
    /// colour — a subtle visual fingerprint across repeat visits.
    private func accentColor(for entry: ListedOnListEntry) -> Color {
        let palette: [Color] = [.skyPrimary, .skyAccent, .skyPurple, .skyOrange]
        let sum = entry.name.unicodeScalars.reduce(0) { $0 + Int($1.value) }
        return palette[sum % palette.count]
    }

    /// Builds the card view for one listed-on entry.
    private func cardRow(_ entry: ListedOnListEntry, rank: Int) -> some View {
        ListedOnCard(
            entry: entry,
            accent: accentColor(for: entry),
            memberCount: memberCounts[entry.url],
            isLoadingCounts: isLoadingCounts,
            ownerHandle: ownerHandles[entry.url],
            dateText: formatDateRelative(dateString: entry.dateAdded),
            rank: rank
        )
    }

    /// Converts a listed-on entry into a `BlueskyList` model for navigation.
    private func blueskyList(from entry: ListedOnListEntry) -> BlueskyList {
        BlueskyList(
            id: atURI(from: entry.url, ownerDID: entry.did) ?? entry.url,
            name: entry.name,
            description: entry.description ?? "",
            memberCount: memberCounts[entry.url],
            kind: .regular,
            avatarURL: nil
        )
    }

    // MARK: - Enrichment

    /// Resolves the DID for each entry to a human-readable handle via batch profile fetch.
    private func loadOwnerHandles() async {
        let dids = Set(entries.map(\.did))
        guard !dids.isEmpty else { return }
        do {
            let actors = try await LiveBlueskyClient.fetchProfileBatch(identifiers: Array(dids), httpClient: HTTPClient())
            for actor in actors {
                for entry in entries where entry.did == actor.did {
                    ownerHandles[entry.url] = actor.handle
                }
            }
        } catch {
            AppLogger.performance.error("Failed to fetch owner handles: \(error.localizedDescription, privacy: .public)")
        }
    }

    /// Fetches member counts for each list from the Bluesky API in parallel.
    private func loadMemberCounts(account: AppAccount, appPassword: String) async {
        isLoadingCounts = true
        defer { isLoadingCounts = false }

        await withTaskGroup(of: (String, Int?).self) { group in
            for entry in entries {
                guard let atURI = atURI(from: entry.url, ownerDID: entry.did) else { continue }
                group.addTask {
                    do {
                        let (list, _) = try await container.list.fetchListDetails(
                            uri: atURI,
                            account: account,
                            appPassword: appPassword
                        )
                        return (entry.url, list.memberCount)
                    } catch {
                        return (entry.url, nil)
                    }
                }
            }

            for await (url, count) in group {
                if let count {
                    memberCounts[url] = count
                }
            }
        }
    }

    /// Formats a date string relative to now (< 28 days) or as an abbreviated date.
    private func formatDateRelative(dateString: String) -> String {
        guard let date = SharedDateFormatters.parseISO8601(dateString) else { return dateString }

        let daysSince = Calendar.current.dateComponents([.day], from: date, to: Date()).day ?? 0
        if daysSince < 28 {
            let relativeFormatter = RelativeDateTimeFormatter()
            relativeFormatter.unitsStyle = .short
            relativeFormatter.locale = Locale(identifier: LocalizationManager.shared.currentLanguage)
            return relativeFormatter.localizedString(for: date, relativeTo: Date())
        }
        return date.formatted(date: .numeric, time: .omitted)
    }

    /// Parses an ISO 8601 string to Date, returning distantPast on failure.
    private func date(from string: String) -> Date {
        SharedDateFormatters.parseISO8601(string) ?? .distantPast
    }
}

/// Gives the list cards a soft press animation (slight scale + fade) instead of the default
/// opaque highlight, matching the glassy card look.
private struct ShinyCardButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// Compact card for one listed-on entry: list name with owner handle underneath, plus a
/// tiny trailing line with member count and relative date.
private struct ListedOnCard: View {
    let entry: ListedOnListEntry
    let accent: Color
    let memberCount: Int?
    let isLoadingCounts: Bool
    let ownerHandle: String?
    let dateText: String
    let rank: Int

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.name)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let ownerHandle {
                    Text("@\(ownerHandle)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 6)

            trailingInfo
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            Color.surfacePrimary.opacity(colorScheme == .dark ? 0.92 : 0.96),
            in: RoundedRectangle(cornerRadius: 14, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(accent.opacity(0.28), lineWidth: 1)
        )
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("listed-on-row-\(rank)")
    }

    @ViewBuilder private var trailingInfo: some View {
        if let memberCount {
            Text("\(memberCount)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(accent)
                .monospacedDigit()
        } else if isLoadingCounts {
            ProgressView()
                .scaleEffect(0.5)
        }
        Text(dateText)
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .lineLimit(1)
    }
}

/// Builds an AT URI from a list URL and owner DID.
private func atURI(from url: String, ownerDID: String) -> String? {
    let parts = url.split(separator: "/")
    guard parts.count >= 2, let rkey = parts.last else { return nil }
    return "at://\(ownerDID)/app.bsky.graph.list/\(rkey)"
}
