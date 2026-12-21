import SwiftUI

/// Detail screen for a single moderation report submitted by the current account.
/// Shows the list payload immediately and enriches it with
/// `tools.ozone.inbox.getReport` (record snapshot, reported account/record status,
/// resolution details).
struct ModerationReportDetailView: View {
    let report: ModerationInboxReport
    let account: AppAccount
    let appPassword: String
    let client: LiveBlueskyClient

    @State private var detail: ModerationInboxReportDetailResponse?
    @State private var isLoading = true
    @State private var errorMessage: String?

    private var current: ModerationInboxReport {
        detail?.report ?? report
    }

    var body: some View {
        List {
            summarySection
            detailsSection

            if isLoading {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(loc("profile.moderation.detail.loading"))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            if let errorMessage {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.warningOrange)
                            .accessibilityHidden(true)
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(loc("actions.retry")) {
                            Task { await load(force: true) }
                        }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.skyPrimary)
                    }
                }
            }

            subjectSection
            if let accountStatus = current.accountStatus {
                accountStatusSection(accountStatus)
            }
            if let subjectStatus = current.subjectStatus {
                recordStatusSection(subjectStatus)
            }
            if let record = current.record {
                recordSection(record)
            }
            if let resolution = detail?.resolution {
                resolutionSection(resolution)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
        .navigationTitle(loc("profile.moderation.detail.title"))
        .toolbarTitleDisplayMode(.inline)
        .task { await load(force: false) }
    }

    // MARK: - Sections

    private var summarySection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    RulyxIconTile(
                        systemImage: current.subject?.isAccount == true ? "person.crop.circle" : "text.bubble",
                        tint: statusColor(current.status),
                        size: 32
                    )
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reasonTitle(current.reasonType))
                            .font(.headline)
                        Text(subjectTitle(current.subject))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    RulyxPill(text: statusTitle(current.status), tone: statusTone(current.status))
                }
                if let reason = current.reason, !reason.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(loc("profile.moderation.detail.explanation"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(reason)
                            .font(.subheadline)
                            .textSelection(.enabled)
                    }
                } else {
                    Text(loc("profile.moderation.detail.no_explanation"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var detailsSection: some View {
        Section {
            detailRow(loc("profile.moderation.detail.report_id"), value: "#\(current.reportID)", monospaced: true)
            detailRow(loc("profile.moderation.detail.reason_type"), value: current.reasonType)
            detailRow(loc("profile.moderation.detail.reason_title"), value: reasonTitle(current.reasonType))
            detailRow(loc("profile.moderation.detail.submitted"), value: formattedDate(current.createdAt))
            detailRow(loc("profile.moderation.detail.updated"), value: formattedDate(current.updatedAt))
            detailRow(loc("profile.moderation.detail.scope"), value: scopeTitle(current.scope))
            detailRow(loc("profile.moderation.detail.read"), value: current.isRead ? loc("profile.moderation.read") : loc("profile.moderation.unread"))
            detailRow(loc("profile.moderation.detail.service"), value: serviceTitle(current.src))
            if let action = current.lastActionTaken, !action.isEmpty {
                detailRow(loc("profile.moderation.detail.action"), value: action)
            }
        } header: {
            Text(loc("profile.moderation.detail.details"))
        }
    }

    private var subjectSection: some View {
        Section {
            detailRow(loc("profile.moderation.detail.type"), value: subjectTypeTitle(current.subject?.type))
            if let did = current.subject?.did {
                detailRow(loc("profile.moderation.detail.did"), value: did, monospaced: true)
            }
            if let uri = current.subject?.uri {
                detailRow(loc("profile.moderation.detail.uri"), value: uri, monospaced: true)
            }
            if let cid = current.subject?.cid {
                detailRow(loc("profile.moderation.detail.cid"), value: cid, monospaced: true)
            }
            if let convoId = current.subject?.convoId {
                detailRow(loc("profile.moderation.detail.convo_id"), value: convoId, monospaced: true)
            }
            if let messageId = current.subject?.messageId {
                detailRow(loc("profile.moderation.detail.message_id"), value: messageId, monospaced: true)
            }
        } header: {
            Text(loc("profile.moderation.detail.subject"))
        }
    }

    private func accountStatusSection(_ status: ModerationInboxReportedAccountStatus) -> some View {
        Section {
            detailRow(loc("profile.moderation.enforcement"), value: enforcementTitle(status.enforcement))
            if let hosting = status.hosting, !hosting.isEmpty {
                detailRow(loc("profile.moderation.detail.hosting"), value: hostingTitle(hosting))
            }
        } header: {
            Text(loc("profile.moderation.detail.account_status"))
        }
    }

    private func recordStatusSection(_ status: ModerationInboxReportedRecordStatus) -> some View {
        Section {
            detailRow(loc("profile.moderation.detail.takendown"), value: yesNo(status.takendown))
            if let deleted = status.deleted {
                detailRow(loc("profile.moderation.detail.deleted"), value: yesNo(deleted))
            }
        } header: {
            Text(loc("profile.moderation.detail.record_status"))
        }
    }

    private func recordSection(_ record: JSONValue) -> some View {
        Section {
            Text(prettyJSON(record))
                .font(.system(.caption, design: .monospaced))
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.rulyxInset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        } header: {
            Text(loc("profile.moderation.detail.record"))
        }
    }

    private func resolutionSection(_ resolution: ModerationInboxResolution) -> some View {
        Section {
            detailRow(loc("profile.moderation.outcome"), value: outcomeTitle(resolution.outcome))
            if let action = resolution.actionTaken, !action.isEmpty {
                detailRow(loc("profile.moderation.detail.action"), value: action)
            }
            if let scope = resolution.scope, !scope.isEmpty {
                detailRow(loc("profile.moderation.detail.scope"), value: scopeTitle(scope))
            }
            detailRow(loc("profile.moderation.detail.resolved_at"), value: formattedDate(resolution.resolvedAt))
        } header: {
            HStack(spacing: 8) {
                Text(loc("profile.moderation.detail.resolution"))
                Spacer()
                RulyxPill(text: outcomeTitle(resolution.outcome), tone: outcomeTone(resolution.outcome))
            }
        }
    }

    // MARK: - Rows

    @ViewBuilder
    private func detailRow(
        _ label: String,
        value: String,
        monospaced: Bool = false
    ) -> some View {
        if monospaced || value.count > 28 {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(monospaced ? .system(.caption, design: .monospaced) : .subheadline)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 2)
        } else {
            HStack {
                Text(label)
                Spacer(minLength: 12)
                Text(value)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.trailing)
            }
        }
    }

    // MARK: - Loading

    private func load(force: Bool) async {
        if !force, detail != nil {
            return
        }
        isLoading = true
        errorMessage = nil
        do {
            detail = try await client.fetchModerationInboxReport(
                id: report.reportID,
                account: account,
                appPassword: appPassword
            )
        } catch {
            if force || detail == nil {
                errorMessage = loc("profile.moderation.detail.error")
            }
            AppLogger.moderation.error(
                "Failed to load moderation report detail: \(error.localizedDescription, privacy: .public)"
            )
        }
        isLoading = false
    }

    // MARK: - Formatting

    private func formattedDate(_ iso: String) -> String {
        guard let date = SharedDateFormatters.parseISO8601(iso) else { return iso }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func serviceTitle(_ src: String) -> String {
        if src == "did:plc:ar7c4by46qjdydhdevvrndac" {
            return loc("profile.moderation.service.bsky")
        }
        return src
    }

    private func scopeTitle(_ value: String?) -> String {
        switch value {
        case "network": loc("profile.moderation.scope.network")
        case "app": loc("profile.moderation.scope.app")
        case "labelOnly": loc("profile.moderation.scope.label_only")
        default: value ?? "—"
        }
    }

    private func yesNo(_ value: Bool) -> String {
        value ? loc("profile.moderation.strikes.yes") : loc("profile.moderation.strikes.no")
    }

    private func reasonTitle(_ rawValue: String) -> String {
        if let reason = ModerationReportReasonType(rawValue: rawValue) {
            return reason.localizedTitle
        }
        return rawValue.components(separatedBy: "#").last ?? rawValue
    }

    private func statusTitle(_ value: String) -> String {
        switch value {
        case "pending": loc("profile.moderation.status.pending")
        case "resolved": loc("profile.moderation.status.resolved")
        default: value
        }
    }

    private func statusColor(_ value: String) -> Color {
        switch value {
        case "resolved": .successGreen
        case "pending": .warningOrange
        default: .skyPrimary
        }
    }

    private func statusTone(_ value: String) -> RulyxPill.Tone {
        switch value {
        case "resolved": .green
        case "pending": .orange
        default: .accent
        }
    }

    private func enforcementTitle(_ value: String) -> String {
        switch value {
        case "none": loc("profile.moderation.enforcement.none")
        case "labeled": loc("profile.moderation.enforcement.labeled")
        case "removed": loc("profile.moderation.enforcement.removed")
        case "suspended": loc("profile.moderation.enforcement.suspended")
        case "takendown": loc("profile.moderation.enforcement.takendown")
        default: value
        }
    }

    private func hostingTitle(_ value: String) -> String {
        switch value {
        case "active": loc("profile.moderation.hosting.active")
        case "deleted": loc("profile.moderation.hosting.deleted")
        case "deactivated": loc("profile.moderation.hosting.deactivated")
        case "suspended": loc("profile.moderation.enforcement.suspended")
        case "takendown": loc("profile.moderation.enforcement.takendown")
        default: value
        }
    }

    private func outcomeTitle(_ value: String) -> String {
        switch value {
        case "actionTaken": loc("profile.moderation.outcome.action_taken")
        case "noAction": loc("profile.moderation.outcome.no_action")
        case "other": loc("profile.moderation.outcome.other")
        default: value
        }
    }

    private func outcomeTone(_ value: String) -> RulyxPill.Tone {
        switch value {
        case "actionTaken": .green
        case "noAction": .neutral
        default: .orange
        }
    }

    private func subjectTypeTitle(_ type: String?) -> String {
        guard let type else { return loc("profile.moderation.subject.other") }
        if type.contains("repoRef") {
            return loc("profile.moderation.subject.account")
        }
        if type.contains("strongRef") {
            return loc("profile.moderation.subject.post")
        }
        if type.contains("messageRef") || type.contains("convoRef") {
            return loc("profile.moderation.subject.chat")
        }
        return type
    }

    private func subjectTitle(_ subject: ModerationInboxSubject?) -> String {
        guard let subject else { return loc("profile.moderation.subject.other") }
        if subject.isAccount {
            return "\(loc("profile.moderation.subject.account")) \(shortIdentifier(subject.did ?? ""))"
        }
        if let uri = subject.uri {
            if uri.contains("/app.bsky.feed.post/") {
                return "\(loc("profile.moderation.subject.post")) \(shortIdentifier(ownerDID(from: uri) ?? uri))"
            }
            return "\(loc("profile.moderation.subject.other")) \(shortIdentifier(uri))"
        }
        if subject.convoId != nil || subject.messageId != nil {
            return loc("profile.moderation.subject.chat")
        }
        return loc("profile.moderation.subject.other")
    }

    private func ownerDID(from uri: String) -> String? {
        guard uri.hasPrefix("at://") else { return nil }
        return uri.dropFirst("at://".count).split(separator: "/").first.map(String.init)
    }

    private func shortIdentifier(_ value: String) -> String {
        guard value.count > 22 else { return value }
        return "\(value.prefix(12))…\(value.suffix(6))"
    }

    private func prettyJSON(_ value: JSONValue) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) {
            return text
        }
        return ""
    }
}
