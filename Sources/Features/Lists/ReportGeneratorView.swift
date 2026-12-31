import SwiftUI

// MARK: - ReportGeneratorView

/// Generates a text report from the workspace operation log, optionally
/// including summary stats, with a ShareLink for export.
struct ReportGeneratorView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @State private var reportText = ""
    @State private var includeStats = true

    // MARK: - Body

    var body: some View {
        ZStack {
            Color.rulyxCanvas
                .ignoresSafeArea()

            List {
                // Options card
                VStack(spacing: 0) {
                    Toggle(isOn: $includeStats) {
                        Text(loc("report.include_stats"))
                            .font(.subheadline.weight(.semibold))
                    }
                    .tint(.skyPrimary)
                    .controlSize(.small)
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .accessibilityHint(loc("report.include_stats.hint"))
                }
                .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                if !reportText.isEmpty {
                    // Preview card
                    VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
                        Text(loc("report.preview"))
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 4)

                        Text(reportText)
                            .font(.caption.monospaced())
                            .foregroundStyle(.primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, RulyxSpacing.md)
                            .padding(.vertical, 10)
                            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)

                    // Share action
                    ShareLink(item: reportText, subject: Text(loc("report.subject"))) {
                        Label {
                            Text(loc("report.share"))
                        } icon: {
                            Image(systemName: "arrow.down.doc")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.rulyxSecondary)
                    .accessibilityHint(loc("report.share.hint"))
                    .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 8, trailing: 16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }

                // Generate action
                Button {
                    generateReport()
                } label: {
                    Text(loc("report.generate"))
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.rulyxPrimary)
                .accessibilityHint(loc("report.generate.hint"))
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 16, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.clear)
        }
        .pageTitle(loc("report.title"))
    }

    /// Builds a formatted report string from the workspace operation log.
    private func generateReport() {
        var lines: [String] = []
        lines.append(loc("report.doc_title"))
        lines.append(loc("report.doc_generated").replacingOccurrences(of: "{date}", with: Date.now.formatted(date: .complete, time: .shortened)))
        lines.append("")

        let log = workspaceStore.operationLog
        if includeStats {
            let totalOps = log.count
            let totalSuccess = log.reduce(0) { $0 + $1.succeededHandles.count }
            let totalFailed = log.reduce(0) { $0 + $1.failedHandles.count }
            lines.append(loc("report.doc_summary"))
            lines.append(loc("report.doc_total_operations").replacingOccurrences(of: "{count}", with: "\(totalOps)"))
            lines.append(loc("report.doc_accounts_actioned").replacingOccurrences(of: "{count}", with: "\(totalSuccess)"))
            lines.append(loc("report.doc_total_failures").replacingOccurrences(of: "{count}", with: "\(totalFailed)"))
            lines.append("")

            let byType = Dictionary(grouping: log, by: \.title)
                .mapValues(\.count)
                .sorted { $0.value > $1.value }
            lines.append(loc("report.doc_operations_by_type"))
            for (type, count) in byType {
                lines.append(loc("report.doc_operation_line").replacingOccurrences(of: "{type}", with: type).replacingOccurrences(of: "{count}", with: "\(count)"))
            }
            lines.append("")
        }

        lines.append(loc("report.doc_recent_activity"))
        for entry in log.prefix(10) {
            let title = entry.title
            let summary = entry.summary
            let date = entry.createdAt.formatted(date: .abbreviated, time: .shortened)
            lines.append(
                loc("report.doc_activity_line")
                    .replacingOccurrences(of: "{title}", with: title)
                    .replacingOccurrences(of: "{summary}", with: summary)
                    .replacingOccurrences(of: "{date}", with: date)
            )
        }

        reportText = lines.joined(separator: "\n")
    }
}

#Preview {
    NavigationStack { ReportGeneratorView().environmentObject(ModerationWorkspaceStore(preview: true)) }
}
