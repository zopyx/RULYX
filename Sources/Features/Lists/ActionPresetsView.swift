import SwiftUI

// MARK: - ActionPresetsView

/// Lists saved action presets (block, mute, report, add-to-list combinations)
/// with swipe-to-delete/duplicate and a sheet for creating new presets.
struct ActionPresetsView: View {
    @StateObject private var store = ActionPresetStore()
    @State private var isCreating = false
    @EnvironmentObject private var localizationManager: LocalizationManager

    var body: some View {
        ZStack {
            Color.rulyxCanvas
                .ignoresSafeArea()

            if store.presets.isEmpty {
                EmptyStatePanel(
                    title: loc("presets.no_presets"),
                    message: loc("presets.no_presets_desc"),
                    systemImage: "square.2.layers.3d"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    ForEach(store.presets) { preset in
                        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
                            Text(preset.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(1)
                            HStack(spacing: RulyxSpacing.xxs) {
                                if preset.shouldBlock {
                                    RulyxPill(text: "Block", tone: .red)
                                }
                                if preset.shouldMute {
                                    RulyxPill(text: "Mute", tone: .orange)
                                }
                                if preset.shouldReport {
                                    RulyxPill(text: "Report", tone: .purple)
                                }
                                if let list = preset.targetListName {
                                    RulyxPill(text: "Add to \(list)", tone: .accent)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                        .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                        .swipeActions(edge: .trailing) {
                            Button(role: .destructive) { store.delete(preset) } label: { Label(loc("actions.delete"), systemImage: "trash") }
                                .accessibilityHint(loc("action_preset.delete.hint"))
                        }
                        .swipeActions(edge: .leading) {
                            Button { store.duplicate(preset) } label: { Label(loc("presets.duplicate"), systemImage: "doc.on.doc") }
                                .accessibilityHint(loc("action_preset.duplicate.hint"))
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
        .navigationTitle(loc("presets.title"))
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { isCreating = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel(loc("presets.new_title"))
                    .accessibilityHint(loc("action_preset.create.hint"))
            }
        }
        .sheet(isPresented: $isCreating) {
            EditActionPresetView(store: store)
        }
    }
}

// MARK: - EditActionPresetView

/// Form sheet for creating or editing an action preset.
struct EditActionPresetView: View {
    @ObservedObject var store: ActionPresetStore
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var shouldBlock = false
    @State private var shouldMute = false
    @State private var shouldReport = false
    @State private var targetListName = ""

    var body: some View {
        NavigationStack {
            List {
                VStack(spacing: 0) {
                    TextField(loc("presets.name_placeholder"), text: $name)
                        .font(.subheadline)
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                }
                .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                .listRowSeparator(.hidden)
                .listRowBackground(Color.clear)

                formGroup(loc("presets.actions_section")) {
                    Toggle(loc("presets.block"), isOn: $shouldBlock)
                        .tint(.skyPrimary)
                        .controlSize(.small)
                        .accessibilityHint(loc("action_preset.block.hint"))
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                    formDivider
                    Toggle(loc("presets.mute"), isOn: $shouldMute)
                        .tint(.skyPrimary)
                        .controlSize(.small)
                        .accessibilityHint(loc("action_preset.mute.hint"))
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                    formDivider
                    Toggle(loc("presets.report"), isOn: $shouldReport)
                        .tint(.skyPrimary)
                        .controlSize(.small)
                        .accessibilityHint(loc("action_preset.report.hint"))
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 8)
                        .frame(minHeight: 44)
                }

                formGroup(loc("presets.add_to_list")) {
                    TextField(loc("presets.list_placeholder"), text: $targetListName)
                        .font(.subheadline)
                        .padding(.horizontal, RulyxSpacing.md)
                        .padding(.vertical, 10)
                        .frame(minHeight: 44)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.rulyxCanvas)
            .pageTitle(loc("presets.new_title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(loc("actions.cancel")) { dismiss() }.accessibilityHint(loc("action_preset.discard.hint")) }
                ToolbarItem(placement: .confirmationAction) {
                    Button(loc("actions.save")) {
                        store.save(ActionPreset(name: name, shouldBlock: shouldBlock, shouldMute: shouldMute, shouldReport: shouldReport, targetListName: targetListName.isEmpty ? nil : targetListName))
                        dismiss()
                    }
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .accessibilityHint(loc("action_preset.save.hint"))
                }
            }
        }
    }

    // MARK: - Layout

    /// A compact section card with footnote header.
    private func formGroup(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: RulyxSpacing.xs) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                content()
            }
            .rulyxCard(cornerRadius: RulyxRadius.card, hasShadow: false)
        }
        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
        .listRowSeparator(.hidden)
        .listRowBackground(Color.clear)
    }

    /// Hairline divider inside a form card.
    private var formDivider: some View {
        Rectangle()
            .fill(Color.rulyxSeparator)
            .frame(height: 1)
            .padding(.leading, RulyxSpacing.md)
    }
}

#Preview {
    NavigationStack { ActionPresetsView() }
}
