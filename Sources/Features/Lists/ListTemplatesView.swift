import SwiftUI

/// A predefined list template that users can create with one tap.
struct ListTemplate: Identifiable {
    let id: String
    let name: String
    let description: String
    let kind: BlueskyList.Kind
    let presetDescription: String
}

private let templates: [ListTemplate] = [
    ListTemplate(id: "spam-watch", name: "Spam Watch", description: "Accounts frequently reported for spam patterns", kind: .moderation, presetDescription: "Track accounts reported for spam"),
    ListTemplate(id: "reply-guys", name: "Reply Guys", description: "Aggressive reply actors tracked for moderation review", kind: .moderation, presetDescription: "Monitor aggressive commenters"),
    ListTemplate(id: "trusted-sources", name: "Trusted Sources", description: "Accounts curated for signal over noise", kind: .regular, presetDescription: "Curate high-quality accounts"),
    ListTemplate(id: "community-core", name: "Community Core", description: "People to monitor for community health updates", kind: .regular, presetDescription: "Track engaged community members"),
    ListTemplate(id: "new-reports", name: "New Reports", description: "Freshly observed accounts pending deeper review", kind: .moderation, presetDescription: "Queue accounts for review"),
    ListTemplate(id: "emergency-block", name: "Emergency Block", description: "Urgent accounts requiring immediate blocking", kind: .moderation, presetDescription: "Quick-action block list"),
]

/// Picker view showing predefined list templates (Spam Watch, Reply Guys,
/// Trusted Sources, etc.) that create a new list with one tap.
struct ListTemplatesView: View {
    @EnvironmentObject private var accountStore: AccountStore
    @EnvironmentObject private var container: BlueskyServiceContainerWrapper
    @EnvironmentObject private var localizationManager: LocalizationManager
    @Environment(\.dismiss) private var dismiss
    let onListCreated: (BlueskyList) -> Void
    @State private var isCreating = false

    var body: some View {
        ZStack {
            Color.rulyxCanvas
                .ignoresSafeArea()

            List(templates) { template in
                Button {
                    create(template)
                } label: {
                    HStack(spacing: RulyxSpacing.sm) {
                        RulyxIconTile(
                            systemImage: template.kind.symbolName,
                            tint: template.kind == .moderation ? .warningOrange : .skyPrimary,
                            size: 28
                        )

                        VStack(alignment: .leading, spacing: 1) {
                            Text(template.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            Text(template.presetDescription)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }

                        Spacer(minLength: RulyxSpacing.xxs)

                        RulyxPill(
                            text: template.kind.title,
                            tone: template.kind == .moderation ? .orange : .accent
                        )
                    }
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.vertical, 10)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                }
                .disabled(isCreating)
                .buttonStyle(.plain)
                .accessibilityHint(loc("list_templates.create.hint"))
                .listRowInsets(EdgeInsets(top: 3, leading: 16, bottom: 3, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.clear)

            if isCreating {
                HStack(spacing: RulyxSpacing.xs) {
                    ProgressView()
                        .controlSize(.small)
                    Text(loc("list_templates.creating"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, RulyxSpacing.md)
                .padding(.vertical, 10)
                .rulyxCard(cornerRadius: RulyxRadius.button, hasShadow: false)
            }
        }
        .pageTitle(Text(loc("list_templates.title")))
    }

    private func create(_ template: ListTemplate) {
        guard let account = accountStore.activeAccount,
              let appPassword = accountStore.appPassword(for: account) else { return }
        isCreating = true
        Task {
            do {
                let list = try await container.list.createList(name: template.name, description: template.description, kind: template.kind, account: account, appPassword: appPassword)
                onListCreated(list)
                dismiss()
            } catch {}
            isCreating = false
        }
    }
}

#Preview {
    NavigationStack { ListTemplatesView(onListCreated: { _ in }) }
        .environmentObject(AccountStore(preview: true))
        .environmentObject(PreviewBlueskyClient())
}
