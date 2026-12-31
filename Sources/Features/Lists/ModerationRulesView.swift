import SwiftUI

// MARK: - ModerationRulesView

/// Lists saved moderation rules with toggle enable/disable and swipe-to-delete,
/// plus a sheet for creating new rules (trigger + action).
struct ModerationRulesView: View {
    @State private var store = ModerationRuleStore()
    @State private var isCreating = false
    @EnvironmentObject private var localizationManager: LocalizationManager

    var body: some View {
        ZStack {
            Color.rulyxCanvas
                .ignoresSafeArea()

            if store.rules.isEmpty {
                EmptyStatePanel(
                    title: loc("rules.no_rules"),
                    message: loc("rules.no_rules_desc"),
                    systemImage: "wand.and.rays"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.rules) { rule in
                        HStack(spacing: RulyxSpacing.sm) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(rule.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                Text(loc("rules.rule_format").replacingOccurrences(of: "{trigger}", with: triggerLocalized(rule.trigger)).replacingOccurrences(of: "{action}", with: actionLocalized(rule.action)))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            Spacer(minLength: RulyxSpacing.xxs)
                            Toggle("", isOn: Binding(get: { rule.isEnabled }, set: { _ in store.toggle(rule) }))
                                .labelsHidden()
                                .tint(.skyPrimary)
                                .controlSize(.small)
                                .accessibilityHint(rule.isEnabled ? loc("moderation_rule.disable.hint") : loc("moderation_rule.enable.hint"))
                        }
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { store.delete(rule) } label: { Label(loc("actions.delete"), systemImage: "trash") }
                                .accessibilityHint(loc("moderation_rule.delete.hint"))
                        }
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
        .pageTitle(loc("rules.title"))
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { Button { isCreating = true } label: { Image(systemName: "plus") }.accessibilityLabel(loc("rules.new_title")).accessibilityHint(loc("moderation_rule.create.hint")) }
        }
        .sheet(isPresented: $isCreating) { EditRuleView(store: store) }
    }
}

/// Returns the localized label for a given moderation rule trigger.
@MainActor
private func triggerLocalized(_ trigger: ModerationRule.Trigger) -> String {
    switch trigger {
    case .accountYoungerThan: loc("rules.trigger.account_younger_than")
    case .followerCountBelow: loc("rules.trigger.follower_count_below")
    case .followerCountAbove: loc("rules.trigger.follower_count_above")
    case .handleContains: loc("rules.trigger.handle_contains")
    case .hasLabel: loc("rules.trigger.has_label")
    }
}

/// Returns the localized label for a given moderation rule action.
@MainActor
private func actionLocalized(_ action: ModerationRule.Action) -> String {
    switch action {
    case .addToModList: loc("rules.action.add_to_mod_list")
    case .block: loc("rules.action.block")
    case .mute: loc("rules.action.mute")
    case .report: loc("rules.action.report")
    }
}

// MARK: - EditRuleView

/// Form for creating a new moderation rule with trigger and action selection.
private struct EditRuleView: View {
    var store: ModerationRuleStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var trigger: ModerationRule.Trigger = .handleContains
    @State private var triggerValue = ""
    @State private var action: ModerationRule.Action = .block

    var body: some View {
        NavigationStack {
            List {
                VStack(spacing: 0) {
                    TextField(loc("rules.name_placeholder"), text: $name)
                        .font(.subheadline)
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                }
                .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                VStack(spacing: 0) {
                    Picker(loc("rules.trigger"), selection: $trigger) {
                        ForEach(ModerationRule.Trigger.allCases) { t in Text(triggerLocalized(t)).tag(t) }
                    }
                    .pickerStyle(.menu)
                    .tint(.primary)
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.vertical, 6)
                    .frame(minHeight: 44)
                    .accessibilityHint(loc("moderation_rule.condition.hint"))

                    if trigger == .handleContains || trigger == .hasLabel {
                        Rectangle()
                            .fill(Color.rulyxSeparator)
                            .frame(height: 1)
                            .padding(.leading, RulyxSpacing.md)

                        TextField(loc("rules.value_placeholder"), text: $triggerValue)
                            .font(.subheadline)
                            .padding(.horizontal, RulyxSpacing.md)
                            .padding(.vertical, 10)
                            .frame(minHeight: 44)
                    }

                    Rectangle()
                        .fill(Color.rulyxSeparator)
                        .frame(height: 1)
                        .padding(.leading, RulyxSpacing.md)

                    Picker(loc("rules.action"), selection: $action) {
                        ForEach(ModerationRule.Action.allCases) { a in Text(actionLocalized(a)).tag(a) }
                    }
                    .pickerStyle(.menu)
                    .tint(.primary)
                    .padding(.horizontal, RulyxSpacing.md)
                    .padding(.vertical, 6)
                    .frame(minHeight: 44)
                    .accessibilityHint(loc("moderation_rule.action.hint"))
                }
                .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .pageTitle(loc("rules.new_title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(loc("actions.cancel")) { dismiss() }.accessibilityHint(loc("moderation_rule.discard.hint")) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(loc("actions.save")) {
                        store.save(ModerationRule(name: name, trigger: trigger, triggerValue: triggerValue, action: action))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityHint(loc("moderation_rule.save.hint"))
                }
            }
        }
    }
}

#Preview {
    NavigationStack { ModerationRulesView() }
}
