import SwiftUI

/// Filter options for the HTTP request debug list.
enum HTTPRequestDebugFilter: String, CaseIterable, Identifiable {
    case succeeded
    case failed

    var id: String {
        rawValue
    }

    /// Localization key for the filter's display title.
    var titleKey: String {
        switch self {
        case .succeeded: "debug.http.state.succeeded"
        case .failed: "debug.http.state.failed"
        }
    }

    func matches(_ entry: HTTPRequestDebugEntry) -> Bool {
        switch self {
        case .succeeded: entry.state == .succeeded
        case .failed: entry.state == .failed
        }
    }
}

/// Tab selection for the debug view.
private enum DebugViewTab: String, CaseIterable, Identifiable {
    case list
    case stats
    var id: String {
        rawValue
    }

    var localizationKey: String {
        switch self {
        case .list: "debug.http.tab.list"
        case .stats: "debug.http.tab.stats"
        }
    }
}

/// A debug view that displays logged HTTP requests, their status codes,
/// durations, and error response bodies, plus a stats dashboard.
/// Supports switching between a chronological list and a stats dashboard.
struct HTTPRequestDebugView: View {
    @EnvironmentObject private var debugStore: HTTPRequestDebugStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @Environment(\.dismiss) private var dismiss
    @State private var selectedFilter: HTTPRequestDebugFilter = .succeeded
    @State private var selectedErrorEntry: HTTPRequestDebugEntry?
    @State private var selectedTab: DebugViewTab = .list

    private var filteredEntries: [HTTPRequestDebugEntry] {
        debugStore.entries.filter { selectedFilter.matches($0) }
    }

    var body: some View {
        ZStack {
            Color.rulyxCanvas
                .ignoresSafeArea()

            VStack(spacing: 0) {
                // Tab picker
                Picker("", selection: $selectedTab) {
                    ForEach(DebugViewTab.allCases) { tab in
                        Text(localizationManager.localized(tab.localizationKey)).tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 8)

                if selectedTab == .list {
                    listContent
                } else {
                    HTTPDebugStatsView()
                        .environmentObject(debugStore)
                        .environmentObject(localizationManager)
                }
            }
        }
        .navigationTitle(localizationManager.localized("debug.http.title"))
        .toolbarTitleDisplayMode(.inline)
        .sheet(item: $selectedErrorEntry) { entry in
            NavigationStack {
                HTTPRequestDebugErrorResponseView(entry: entry)
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ToolbarCloseButton()
            }
        }
    }

    // MARK: - List content (extracted from original body)

    private var listContent: some View {
        VStack(spacing: 0) {
            // Filter chips
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: RulyxSpacing.xs) {
                    ForEach(HTTPRequestDebugFilter.allCases) { filter in
                        let isSelected = selectedFilter == filter
                        Button {
                            selectedFilter = filter
                        } label: {
                            Text(localizationManager.localized(filter.titleKey))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(isSelected ? Color(red: 0.02, green: 0.067, blue: 0.11) : Color.secondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(
                                    isSelected ? Color.skyPrimary : Color.rulyxInset,
                                    in: Capsule()
                                )
                                .overlay(
                                    Capsule()
                                        .strokeBorder(isSelected ? Color.clear : Color.rulyxCardBorder, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isSelected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 16)
            }
            .padding(.top, 8)
            .padding(.bottom, 4)

            if filteredEntries.isEmpty {
                EmptyStatePanel(
                    title: localizationManager.localized("debug.http.title"),
                    message: localizationManager.localized("debug.http.empty"),
                    systemImage: selectedFilter == .failed ? "exclamationmark.triangle" : "checkmark.circle"
                )
                .padding(.top, 24)
                Spacer(minLength: 0)
            } else {
                List {
                    ForEach(filteredEntries) { entry in
                        HTTPRequestDebugRow(
                            entry: entry,
                            onSelectErrorPayload: {
                                selectedErrorEntry = entry
                            }
                        )
                        .listRowInsets(EdgeInsets(top: 3, leading: 16, bottom: 3, trailing: 16))
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
            }
        }
    }
}

// MARK: - Row

/// A single row displaying a logged HTTP request.
///
/// Layout:
///   Line 1: <METHOD> <URL>  <status badge>
///   Line 2: <ISO8601 timestamp>  <duration ms>  <source>
///   Line 3 (failed only): [Response] action
private struct HTTPRequestDebugRow: View {
    let entry: HTTPRequestDebugEntry
    let onSelectErrorPayload: () -> Void

    private var iso8601: DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ssZ"
        return f
    }

    var body: some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xxs) {
            // Line 1: HTTP method + URL + status badge
            HStack(spacing: RulyxSpacing.xs) {
                Text(entry.method)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(entry.url)
                    .font(.caption.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: RulyxSpacing.xxs)
                statusBadge
            }

            // Line 2: ISO8601 timestamp, duration ms, source
            HStack(spacing: RulyxSpacing.xs) {
                Text(entry.startedAt, formatter: iso8601)
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.secondary)

                if let duration = entry.duration {
                    Text("\(Int(duration * 1000))ms")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                } else {
                    Text("running…")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                if let source = entry.source {
                    Text(source)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            // Line 3: Response action (failed only)
            if entry.state == .failed {
                Button("Response", action: onSelectErrorPayload)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.errorRed)
                    .buttonStyle(.plain)
                    .frame(minHeight: 32)
                    .contentShape(Rectangle())
            }
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
    }

    /// Tabular status badge tinted by outcome.
    @ViewBuilder
    private var statusBadge: some View {
        if let code = entry.statusCode {
            let tint: Color = code < 400 ? .successGreen : .errorRed
            Text("\(code)")
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(tint)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(tint.opacity(0.13), in: Capsule())
        } else {
            Text("---")
                .font(.caption2.weight(.semibold))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Color.rulyxInset, in: Capsule())
        }
    }
}

// MARK: - Error detail sheet

private struct HTTPRequestDebugErrorResponseView: View {
    let entry: HTTPRequestDebugEntry
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ZStack {
            Color.rulyxCanvas
                .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: RulyxSpacing.sm) {
                    VStack(alignment: .leading, spacing: 0) {
                        // Status code
                        if let code = entry.statusCode {
                            detailRow(label: "Status") {
                                Text("\(code)")
                                    .font(.title3.weight(.bold))
                                    .monospacedDigit()
                                    .foregroundStyle(Color.errorRed)
                            }
                        }

                        // Error message
                        if let errorMessage = entry.errorMessage {
                            if entry.statusCode != nil {
                                detailDivider
                            }
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Error")
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(errorMessage)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(Color.errorRed)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, RulyxSpacing.md)
                            .padding(.vertical, 10)
                        }

                        // URL for context
                        detailDivider

                        VStack(alignment: .leading, spacing: 2) {
                            Text("URL")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(entry.url)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 10)

                        // Timestamp
                        detailDivider

                        VStack(alignment: .leading, spacing: 2) {
                            Text("Timestamp")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                            Text(entry.startedAt, format: .dateTime)
                                .font(.caption)
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 10)
                    }
                    .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)

                    // Response body
                    if let json = entry.errorResponseJSON {
                        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
                            Text("Response Body")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 4)

                            Text(verbatim: json)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(
                                    Color.rulyxInset,
                                    in: RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: RulyxRadius.button, style: .continuous)
                                        .strokeBorder(Color.rulyxCardBorder, lineWidth: 1)
                                )
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, RulyxSpacing.xl)
            }
        }
        .navigationTitle("Response Details")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                ToolbarCloseButton()
            }
        }
    }

    private func detailRow(label: String, @ViewBuilder value: () -> some View) -> some View {
        HStack(spacing: RulyxSpacing.xs) {
            Text(label)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            Spacer(minLength: RulyxSpacing.xs)
            value()
        }
        .padding(.horizontal, RulyxSpacing.md)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
    }

    private var detailDivider: some View {
        Rectangle()
            .fill(Color.rulyxSeparator)
            .frame(height: 1)
            .padding(.leading, RulyxSpacing.md)
    }
}

#Preview {
    NavigationStack {
        HTTPRequestDebugView()
            .environmentObject(HTTPRequestDebugStore.shared)
            .environmentObject(LocalizationManager.shared)
    }
}
