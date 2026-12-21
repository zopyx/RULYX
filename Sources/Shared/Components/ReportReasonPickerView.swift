import SwiftUI

// MARK: - ReportReasonPickerView

/// Sectioned, searchable picker for the full Ozone report reason taxonomy
/// (`tools.ozone.report.defs`). Pushed from `SimplifiedReportSheet`.
struct ReportReasonPickerView: View {
    @Binding var selection: ModerationReportReasonType
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private struct SectionModel: Identifiable {
        let category: ModerationReportReasonCategory
        let reasons: [ModerationReportReasonType]

        var id: String {
            category.rawValue
        }
    }

    private var sections: [SectionModel] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return ModerationReportReasonCategory.allCases.compactMap { category in
            let reasons = category.reasons.filter { reason in
                term.isEmpty
                    || reason.localizedTitle.lowercased().contains(term)
                    || reason.rawValue.lowercased().contains(term)
            }
            guard !reasons.isEmpty else { return nil }
            return SectionModel(category: category, reasons: reasons)
        }
    }

    var body: some View {
        List {
            if sections.isEmpty {
                ContentUnavailableView.search(text: query)
                    .listRowBackground(Color.clear)
            } else {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.reasons) { reason in
                            Button {
                                selection = reason
                                dismiss()
                            } label: {
                                HStack(spacing: 12) {
                                    Text(reason.localizedTitle)
                                        .font(.body)
                                        .foregroundStyle(.primary)
                                        .multilineTextAlignment(.leading)
                                    Spacer(minLength: 8)
                                    if selection == reason {
                                        Image(systemName: "checkmark")
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(Color.skyPrimary)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(selection == reason ? .isSelected : [])
                        }
                    } header: {
                        Text(section.category.localizedTitle)
                            .textCase(nil)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .searchable(text: $query, prompt: loc("report.reason.search"))
        .navigationTitle(loc("report.reason.picker_title"))
        .toolbarTitleDisplayMode(.inline)
    }
}

@MainActor
extension ModerationReportReasonCategory {
    /// Localized category header for the reason picker.
    var localizedTitle: String {
        loc(titleKey)
    }
}

@MainActor
extension ModerationReportReasonType {
    /// Localized title for each report reason.
    var localizedTitle: String {
        let key = switch self {
        case .violenceAnimal: "violence_animal"
        case .violenceThreats: "violence_threats"
        case .violenceGraphic: "violence_graphic"
        case .violenceGlorification: "violence_glorification"
        case .violenceExtremist: "violence_extremist"
        case .violenceTrafficking: "violence_trafficking"
        case .violenceOther: "violence_other"
        case .sexualAbuseContent: "sexual_abuse"
        case .sexualNCII: "sexual_ncii"
        case .sexualDeepfake: "sexual_deepfake"
        case .sexualAnimal: "sexual_animal"
        case .sexualUnlabeled: "sexual_unlabeled"
        case .sexualOther: "sexual_other"
        case .childSafetyCSAM: "child_csam"
        case .childSafetyGroom: "child_groom"
        case .childSafetyPrivacy: "child_privacy"
        case .childSafetyHarassment: "child_harassment"
        case .childSafetyOther: "child_other"
        case .harassmentTroll: "harassment_troll"
        case .harassmentTargeted: "harassment_targeted"
        case .harassmentHateSpeech: "harassment_hate_speech"
        case .harassmentDoxxing: "harassment_doxxing"
        case .harassmentOther: "harassment_other"
        case .misleadingBot: "misleading_bot"
        case .misleadingImpersonation: "misleading_impersonation"
        case .misleadingSpam: "misleading_spam"
        case .misleadingScam: "misleading_scam"
        case .misleadingElections: "misleading_elections"
        case .misleadingOther: "misleading_other"
        case .ruleSiteSecurity: "rule_site_security"
        case .ruleProhibitedSales: "rule_prohibited_sales"
        case .ruleBanEvasion: "rule_ban_evasion"
        case .ruleOther: "rule_other"
        case .selfHarmContent: "self_harm_content"
        case .selfHarmED: "self_harm_ed"
        case .selfHarmStunts: "self_harm_stunts"
        case .selfHarmSubstances: "self_harm_substances"
        case .selfHarmOther: "self_harm_other"
        case .appeal: "appeal"
        case .other: "other"
        }
        return loc("profile.report.reason.\(key)")
    }
}

#Preview {
    NavigationStack {
        ReportReasonPickerView(selection: .constant(.misleadingSpam))
    }
}
