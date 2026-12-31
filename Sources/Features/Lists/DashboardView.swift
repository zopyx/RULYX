import Charts
import SwiftUI

/// Dashboard view showing moderation activity stats — operations by type,
/// recent operation log, and top moderated accounts.
struct DashboardView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager

    // MARK: - Body

    var body: some View {
        List {
            Section {
                RulyxHeroStrip(
                    value: "\(workspaceStore.operationLog.count)",
                    label: loc("dashboard.total_ops"),
                    systemImage: "chart.bar.fill"
                )
                .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)

                RulyxListRow(
                    title: loc("dashboard.accounts"),
                    systemImage: "person.2.fill",
                    trailingValue: "\(accountStore.accounts.count)",
                    showsChevron: false
                )
                RulyxListRow(
                    title: loc("dashboard.total_ops"),
                    systemImage: "checklist",
                    trailingValue: "\(workspaceStore.operationLog.count)",
                    showsChevron: false
                )
            } header: {
                RulyxSectionHeader(loc("dashboard.overview"))
            }
            .listRowBackground(Color.rulyxCard)

            if !workspaceStore.operationLog.isEmpty {
                Section {
                    Chart(operationCounts, id: \.0) { type, count in
                        BarMark(x: .value("Type", type), y: .value("Count", count))
                            .foregroundStyle(Color.skyPrimary.gradient)
                    }
                    .frame(height: 180)
                    .chartXAxis { AxisMarks { AxisValueLabel() } }
                } header: {
                    RulyxSectionHeader(loc("dashboard.by_type"))
                }
                .listRowBackground(Color.rulyxCard)

                Section {
                    ForEach(workspaceStore.operationLog.prefix(10)) { entry in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: RulyxSpacing.xs) {
                                Text(entry.title)
                                    .font(.subheadline.weight(.semibold))
                                    .lineLimit(1)
                                Spacer(minLength: RulyxSpacing.xxs)
                                Text(entry.createdAt, style: .date)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                    .monospacedDigit()
                            }
                            Text(entry.summary)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .padding(.vertical, 2)
                    }
                } header: {
                    RulyxSectionHeader(loc("dashboard.recent"))
                }
                .listRowBackground(Color.rulyxCard)

                Section {
                    let top = topModeratedAccounts()
                    if top.isEmpty {
                        Text(loc("dashboard.no_data_yet")).foregroundStyle(.secondary)
                    } else {
                        ForEach(top.prefix(10), id: \.0) { handle, count in
                            HStack(spacing: RulyxSpacing.xs) {
                                Text(handle)
                                    .font(.subheadline.monospaced())
                                    .lineLimit(1)
                                Spacer(minLength: RulyxSpacing.xxs)
                                RulyxCountPill(count: count)
                            }
                        }
                    }
                } header: {
                    RulyxSectionHeader(loc("dashboard.top_moderated"))
                }
                .listRowBackground(Color.rulyxCard)
            } else {
                EmptyStatePanel(
                    title: loc("dashboard.no_data"),
                    message: loc("dashboard.no_data_desc"),
                    systemImage: "chart.bar"
                )
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
        .pageTitle(loc("dashboard.title"))
    }

    // MARK: - Computed properties

    /// Aggregated operation counts keyed by title, sorted descending.
    private var operationCounts: [(String, Int)] {
        let grouped = Dictionary(grouping: workspaceStore.operationLog, by: \.title)
        return grouped.map { ($0.key, $0.value.count) }.sorted { $0.1 > $1.1 }
    }

    /// Returns the most-frequently moderated handles, sorted by count descending.
    private func topModeratedAccounts() -> [(String, Int)] {
        var counts: [String: Int] = [:]
        for entry in workspaceStore.operationLog {
            for handle in entry.succeededHandles {
                counts[handle, default: 0] += 1
            }
        }
        return counts.sorted { $0.value > $1.value }
    }
}

#Preview {
    NavigationStack {
        DashboardView()
            .environmentObject(AccountStore(preview: true))
            .environmentObject(ModerationWorkspaceStore(preview: true))
    }
}
