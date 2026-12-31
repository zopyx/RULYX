import SwiftUI

// MARK: - PendingActionsSheet

/// Sheet showing queued moderation actions with progress, cancel, and retry.
struct PendingActionsSheet: View {
    @EnvironmentObject private var workspaceStore: ModerationWorkspaceStore
    @EnvironmentObject private var localizationManager: LocalizationManager
    @Binding var isPresented: Bool

    var body: some View {
        NavigationStack {
            ZStack {
                Color.rulyxCanvas
                    .ignoresSafeArea()

                if workspaceStore.queuedActions.isEmpty {
                    EmptyStatePanel(
                        title: loc("pending.empty.title"),
                        message: loc("pending.empty.desc"),
                        systemImage: "tray"
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    List {
                        ForEach(workspaceStore.queuedActions) { action in
                            VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
                                HStack(spacing: RulyxSpacing.xs) {
                                    Text(action.title)
                                        .font(.subheadline.weight(.semibold))
                                        .lineLimit(1)
                                    Spacer(minLength: RulyxSpacing.xxs)
                                    statusBadge(action.status)
                                }

                                switch action.status {
                                case .pending:
                                    Text(loc: "pending.waiting")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                case let .running(done, total, handle):
                                    ProgressView(value: Double(done), total: Double(total))
                                        .progressViewStyle(.linear)
                                        .tint(.skyPrimary)
                                    Text(
                                        verbatim: String.localized(
                                            "pending.progress",
                                            replacements: [
                                                "done": "\(done)",
                                                "total": "\(total)",
                                                "handle": handle.map { " \u{2014} \($0)" } ?? "",
                                            ]
                                        )
                                    )
                                    .font(.caption)
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                case let .completed(succeeded, failed):
                                    if failed > 0 {
                                        Text(verbatim: String.localized("pending.succeeded_failed", replacements: ["succeeded": "\(succeeded)", "failed": "\(failed)"]))
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Text(verbatim: String.localized("pending.completed", replacements: ["succeeded": "\(succeeded)"]))
                                            .font(.caption)
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)
                                    }
                                }

                                if case .pending = action.status {
                                    Button(loc("pending.cancel_button"), role: .destructive) {
                                        workspaceStore.actionQueue.cancel(action.id)
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.errorRed)
                                    .buttonStyle(.plain)
                                    .frame(minHeight: 32)
                                    .accessibilityHint(loc("action_queue.cancel.hint"))
                                }
                                if case .completed = action.status {
                                    Button(loc("pending.retry_button")) {
                                        workspaceStore.actionQueue.retry(action.id)
                                    }
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(Color.skyPrimary)
                                    .buttonStyle(.plain)
                                    .frame(minHeight: 32)
                                    .accessibilityHint(loc("action_queue.retry.hint"))
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, RulyxSpacing.md)
                            .padding(.vertical, 10)
                            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                            .listRowInsets(EdgeInsets(top: 3, leading: 16, bottom: 3, trailing: 16))
                            .listRowSeparator(.hidden)
                            .listRowBackground(Color.clear)
                        }
                        .onDelete { indexSet in
                            for index in indexSet {
                                workspaceStore.actionQueue.cancel(workspaceStore.queuedActions[index].id)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .background(Color.clear)
                }
            }
            .pageTitle(Text(loc("pending.title")))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(loc("pending.done_button")) { isPresented = false }
                        .accessibilityHint(loc("action_queue.close.hint"))
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    /// Renders a badge for the current status (pending, running, completed with/without failures).
    @ViewBuilder
    private func statusBadge(_ status: QueuedActionStatus) -> some View {
        switch status {
        case .pending:
            RulyxPill(text: loc("pending.status.pending"), tone: .neutral)
        case .running:
            RulyxPill(text: loc("pending.badge_running"), tone: .accent)
        case let .completed(succeeded, failed):
            if failed > 0 {
                RulyxPill(text: "\(succeeded)/\(succeeded + failed)", tone: .orange)
            } else {
                RulyxPill(text: loc("pending.status.done"), tone: .green)
            }
        }
    }
}
