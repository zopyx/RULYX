import SwiftUI

// MARK: - ProfileModerationInboxViewModel

/// Loads the user-scoped moderation inbox data for the active account:
/// account standing, submitted reports (pending/resolved) and moderation
/// actions against the account's own subjects. Backed by `tools.ozone.inbox.*`.
@MainActor
final class ProfileModerationInboxViewModel: ObservableObject {
    @Published private(set) var status: ModerationInboxAccountStatus?
    @Published private(set) var reports: [ModerationInboxReport] = []
    @Published private(set) var actionedSubjects: [ModerationInboxActionedSubject] = []
    @Published private(set) var notifications: [ModerationInboxNotification] = []
    @Published private(set) var reportsCursor: String?
    @Published private(set) var actionedCursor: String?
    @Published private(set) var isLoadingMoreReports = false
    @Published private(set) var isLoadingMoreSubjects = false
    @Published private(set) var isLoading = false
    @Published private(set) var hasLoaded = false
    @Published private(set) var errorMessage: String?

    private var loadedAccountID: UUID?

    /// Loads all three inbox resources for the account. Partial failures keep the data
    /// that did load and surface an inline retry row.
    func load(account: AppAccount, appPassword: String, using client: LiveBlueskyClient) async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        var failures = 0

        do {
            status = try await client.fetchModerationInboxAccountStatus(account: account, appPassword: appPassword)
        } catch {
            failures += 1
            log(error, resource: "accountStatus")
        }
        do {
            let response = try await client.fetchModerationInboxReports(account: account, appPassword: appPassword)
            reports = response.reports
            reportsCursor = response.cursor
        } catch {
            failures += 1
            log(error, resource: "listReports")
        }
        do {
            let response = try await client.fetchModerationInboxActionedSubjects(account: account, appPassword: appPassword)
            actionedSubjects = response.subjects
            actionedCursor = response.cursor
        } catch {
            failures += 1
            log(error, resource: "listActionedSubjects")
        }
        do {
            notifications = try await client.fetchModerationInboxNotifications(account: account, appPassword: appPassword).notifications
        } catch {
            failures += 1
            log(error, resource: "listNotifications")
        }

        if failures > 0 {
            errorMessage = loc("profile.moderation.error")
        }
        loadedAccountID = account.id
        hasLoaded = true
        isLoading = false
    }

    /// Fetches the next page of submitted moderation reports.
    func loadMoreReports(account: AppAccount, appPassword: String, using client: LiveBlueskyClient) async {
        guard let cursor = reportsCursor, !isLoadingMoreReports else { return }
        isLoadingMoreReports = true
        defer { isLoadingMoreReports = false }
        do {
            let response = try await client.fetchModerationInboxReports(
                cursor: cursor,
                account: account,
                appPassword: appPassword
            )
            let existing = Set(reports.map(\.id))
            reports.append(contentsOf: response.reports.filter { !existing.contains($0.id) })
            reportsCursor = response.cursor
        } catch {
            log(error, resource: "listReports (more)")
        }
    }

    /// Fetches the next page of moderation actions against the account.
    func loadMoreActionedSubjects(account: AppAccount, appPassword: String, using client: LiveBlueskyClient) async {
        guard let cursor = actionedCursor, !isLoadingMoreSubjects else { return }
        isLoadingMoreSubjects = true
        defer { isLoadingMoreSubjects = false }
        do {
            let response = try await client.fetchModerationInboxActionedSubjects(
                cursor: cursor,
                account: account,
                appPassword: appPassword
            )
            let existing = Set(actionedSubjects.map(\.id))
            actionedSubjects.append(contentsOf: response.subjects.filter { !existing.contains($0.id) })
            actionedCursor = response.cursor
        } catch {
            log(error, resource: "listActionedSubjects (more)")
        }
    }

    /// Clears data when the profile stops being the current account.
    func reset() {
        status = nil
        reports = []
        actionedSubjects = []
        notifications = []
        reportsCursor = nil
        actionedCursor = nil
        isLoadingMoreReports = false
        isLoadingMoreSubjects = false
        errorMessage = nil
        hasLoaded = false
        isLoading = false
        loadedAccountID = nil
    }

    private func log(_ error: Error, resource: String) {
        AppLogger.moderation.error(
            "Failed to load moderation inbox \(resource, privacy: .public): \(error.localizedDescription, privacy: .public)"
        )
    }
}

// MARK: - ProfileModerationInboxSections

/// Inline sections on the own-profile screen showing the account's standing,
/// submitted moderation requests and moderation actions against the account.
struct ProfileModerationInboxSections: View {
    @ObservedObject var model: ProfileModerationInboxViewModel
    let account: AppAccount
    let appPassword: String
    let client: LiveBlueskyClient
    let onRetry: () -> Void

    @EnvironmentObject private var localizationManager: LocalizationManager

    var body: some View {
        if model.isLoading, !model.hasLoaded {
            Section {
                HStack(spacing: 10) {
                    ProgressView()
                        .accessibilityHidden(true)
                    Text(loc("profile.moderation.loading"))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .accessibilityElement(children: .combine)
            }
        } else if model.hasLoaded {
            standingSection
            reportsSection
            actionsSection
            if let errorMessage = model.errorMessage {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(Color.warningOrange)
                            .accessibilityHidden(true)
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        Button(loc("actions.retry"), action: onRetry)
                            .font(.footnote.weight(.semibold))
                            .buttonStyle(.plain)
                            .foregroundStyle(Color.skyPrimary)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityElement(children: .contain)
                }
            }
        }
    }

    // MARK: Standing

    @ViewBuilder
    private var standingSection: some View {
        if let status = model.status {
            Section {
                HStack {
                    Text(loc("profile.moderation.strikes"))
                    Spacer()
                    Text(status.hasActiveStrikes == true ? loc("profile.moderation.strikes.yes") : loc("profile.moderation.strikes.no"))
                        .foregroundStyle(.secondary)
                }
                if let enforcement = status.enforcement {
                    HStack {
                        Text(loc("profile.moderation.enforcement"))
                        Spacer()
                        Text(enforcementTitle(enforcement.state))
                            .foregroundStyle(.secondary)
                    }
                    if let labels = enforcement.labels, !labels.isEmpty {
                        LabeledContent(loc("profile.moderation.labels"), value: labels.joined(separator: ", "))
                    }
                }
            } header: {
                HStack(spacing: 8) {
                    Text(loc("profile.moderation.status.section"))
                    Spacer()
                    RulyxPill(text: standingTitle(status.standing), tone: standingTone(status.standing))
                }
            }
        }
    }

    // MARK: Moderation notices

    private var notificationsSection: some View {
        Section {
            if model.notifications.isEmpty {
                EmptyStateActionView(
                    title: loc("profile.moderation.notifications.empty"),
                    message: loc("profile.moderation.notifications.empty_desc"),
                    systemImage: "bell"
                )
                .listRowInsets(EdgeInsets())
            } else {
                ForEach(model.notifications) { notification in
                    notificationRow(notification)
                }
            }
        } header: {
            HStack(spacing: 8) {
                Text(loc("profile.moderation.notifications.section"))
                if !model.notifications.isEmpty {
                    Text("\(model.notifications.count)")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.skyPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.skyPrimary.opacity(0.12), in: Capsule())
                }
            }
        }
    }

    @ViewBuilder
    private func notificationRow(_ notification: ModerationInboxNotification) -> some View {
        if let subject = notification.target.subject, let identifier = subjectIdentifier(subject) {
            NavigationLink {
                ModerationSubjectDetailView(
                    subject: subject,
                    subjectIdentifier: identifier,
                    notification: notification,
                    account: account,
                    appPassword: appPassword,
                    client: client
                )
            } label: {
                notificationRowContent(notification)
            }
        } else if let reportID = notification.target.reportId,
                  let report = model.reports.first(where: { $0.reportID == reportID })
        {
            NavigationLink {
                ModerationReportDetailView(
                    report: report,
                    account: account,
                    appPassword: appPassword,
                    client: client
                )
            } label: {
                notificationRowContent(notification)
            }
        } else {
            notificationRowContent(notification)
        }
    }

    private func notificationRowContent(_ notification: ModerationInboxNotification) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RulyxIconTile(
                systemImage: notificationIcon(notification),
                tint: notificationTone(notification),
                size: 30
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(notificationTitle(notification))
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if let date = SharedDateFormatters.parseISO8601(notification.createdAt) {
                        Text(date.formatted(date: .abbreviated, time: .shortened))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let subject = notification.target.subject {
                        Text("·")
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                        Text(subjectTitle(subject))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }
            Spacer(minLength: 8)
            if !notification.isRead {
                Circle()
                    .fill(Color.skyPrimary)
                    .frame(width: 7, height: 7)
                    .accessibilityLabel(loc("profile.moderation.unread"))
            }
        }
        .padding(.vertical, 2)
    }

    private func notificationTitle(_ notification: ModerationInboxNotification) -> String {
        let actionType = notification.target.actionType
        switch notification.reason {
        case "actionTaken":
            switch actionType {
            case "labelApplied": return loc("profile.moderation.notice.labelAdded")
            case "labelRemoved": return loc("profile.moderation.notice.labelRemoved")
            default: return loc("profile.moderation.notice.actionTakenGeneric")
            }
        case "reportResolved": return loc("profile.moderation.notice.reportResolved")
        case "reportReopened": return loc("profile.moderation.notice.reportReopened")
        case "actionReversed": return loc("profile.moderation.notice.actionReversed")
        case "appealResolved":
            switch notification.target.appealOutcome {
            case "approved": return loc("profile.moderation.notice.appealApproved")
            case "denied": return loc("profile.moderation.notice.appealDenied")
            default: return loc("profile.moderation.notice.appealResolved")
            }
        case "standingChanged": return loc("profile.moderation.notice.standingChanged")
        default: return notification.reason
        }
    }

    private func notificationIcon(_ notification: ModerationInboxNotification) -> String {
        switch notification.reason {
        case "actionTaken": "tag.fill"
        case "actionReversed": "arrow.uturn.backward.circle.fill"
        case "appealResolved": "checkmark.bubble.fill"
        case "standingChanged": "chart.line.uptrend.xyaxis"
        default: "text.bubble.fill"
        }
    }

    private func notificationTone(_ notification: ModerationInboxNotification) -> Color {
        switch notification.reason {
        case "actionTaken": .warningOrange
        case "actionReversed": .successGreen
        case "appealResolved": .skyPrimary
        default: .secondary
        }
    }

    private func subjectIdentifier(_ subject: ModerationInboxSubject?) -> String? {
        guard let subject else { return nil }
        return subject.uri ?? subject.did
    }

    // MARK: Submitted reports

    private var reportsSection: some View {
        Section {
            if model.reports.isEmpty {
                EmptyStateActionView(
                    title: loc("profile.moderation.reports.empty"),
                    message: loc("profile.moderation.reports.empty_desc"),
                    systemImage: "flag",
                    secondaryAction: .init(title: loc("actions.refresh"), systemImage: "arrow.clockwise") {
                        onRetry()
                    }
                )
                .listRowInsets(EdgeInsets())
            } else {
                ForEach(model.reports) { report in
                    NavigationLink {
                        ModerationReportDetailView(
                            report: report,
                            account: account,
                            appPassword: appPassword,
                            client: client
                        )
                    } label: {
                        reportRow(report)
                    }
                }
                if model.reportsCursor != nil {
                    Button {
                        Task {
                            await model.loadMoreReports(account: account, appPassword: appPassword, using: client)
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if model.isLoadingMoreReports {
                                ProgressView()
                            } else {
                                Text(loc("profile.moderation.load_more"))
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.skyPrimary)
                            }
                            Spacer()
                        }
                    }
                    .disabled(model.isLoadingMoreReports)
                }
            }
        } header: {
            HStack(spacing: 8) {
                Text(loc("profile.moderation.reports.section"))
                if !model.reports.isEmpty {
                    Text("\(model.reports.count)")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.skyPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.skyPrimary.opacity(0.12), in: Capsule())
                }
            }
        }
    }

    private func reportRow(_ report: ModerationInboxReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                RulyxIconTile(
                    systemImage: report.subject?.isAccount == true ? "person.crop.circle" : "text.bubble",
                    tint: statusColor(report.status),
                    size: 30
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(reasonTitle(report.reasonType))
                        .font(.subheadline.weight(.semibold))
                        .lineLimit(2)
                    Text(subjectTitle(report.subject))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                RulyxPill(text: statusTitle(report.status), tone: statusTone(report.status))
            }
            if let reason = report.reason, !reason.isEmpty {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
            }
            HStack(spacing: 6) {
                Text("#\(report.reportID)")
                    .font(.caption2.weight(.semibold))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Text("·")
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
                if let date = SharedDateFormatters.parseISO8601(report.updatedAt) {
                    Text(relativeTimeString(from: date))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let scope = report.scope, !scope.isEmpty {
                    Text("·")
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                    Text(scopeTitle(scope))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                if let action = report.lastActionTaken, !action.isEmpty {
                    Text("·")
                        .foregroundStyle(.tertiary)
                        .accessibilityHidden(true)
                    Text("\(loc("profile.moderation.outcome")): \(action)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if !report.isRead {
                    Circle()
                        .fill(Color.skyPrimary)
                        .frame(width: 7, height: 7)
                        .accessibilityLabel(loc("profile.moderation.unread"))
                }
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: Actions against the account

    private var actionsSection: some View {
        Section {
            if model.actionedSubjects.isEmpty {
                EmptyStateActionView(
                    title: loc("profile.moderation.actions.empty"),
                    message: loc("profile.moderation.actions.empty_desc"),
                    systemImage: "shield.lefthalf.filled",
                    secondaryAction: .init(title: loc("actions.refresh"), systemImage: "arrow.clockwise") {
                        onRetry()
                    }
                )
                .listRowInsets(EdgeInsets())
            } else {
                ForEach(model.actionedSubjects) { item in
                    if let identifier = subjectIdentifier(item.subject) {
                        NavigationLink {
                            ModerationSubjectDetailView(
                                subject: item.subject,
                                subjectIdentifier: identifier,
                                notification: nil,
                                account: account,
                                appPassword: appPassword,
                                client: client
                            )
                        } label: {
                            actionedRow(item)
                        }
                    } else {
                        actionedRow(item)
                    }
                }
                if model.actionedCursor != nil {
                    Button {
                        Task {
                            await model.loadMoreActionedSubjects(account: account, appPassword: appPassword, using: client)
                        }
                    } label: {
                        HStack {
                            Spacer()
                            if model.isLoadingMoreSubjects {
                                ProgressView()
                            } else {
                                Text(loc("profile.moderation.load_more"))
                                    .font(.footnote.weight(.semibold))
                                    .foregroundStyle(Color.skyPrimary)
                            }
                            Spacer()
                        }
                    }
                    .disabled(model.isLoadingMoreSubjects)
                }
            }
        } header: {
            HStack(spacing: 8) {
                Text(loc("profile.moderation.actions.section"))
                if !model.actionedSubjects.isEmpty {
                    Text("\(model.actionedSubjects.count)")
                        .font(.caption2.weight(.semibold))
                        .monospacedDigit()
                        .foregroundStyle(Color.skyPrimary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Color.skyPrimary.opacity(0.12), in: Capsule())
                }
            }
        }
    }

    private func actionedRow(_ item: ModerationInboxActionedSubject) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 10) {
                RulyxIconTile(
                    systemImage: "shield.lefthalf.filled",
                    tint: enforcementTone(item.enforcement.state),
                    size: 30
                )
                VStack(alignment: .leading, spacing: 2) {
                    Text(enforcementTitle(item.enforcement.state))
                        .font(.subheadline.weight(.semibold))
                    Text(subjectTitle(item.subject))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer(minLength: 8)
                if let labels = item.enforcement.labels, !labels.isEmpty {
                    RulyxPill(text: labels.joined(separator: ", "), tone: .orange)
                }
                if item.isRead == false {
                    Circle()
                        .fill(Color.skyPrimary)
                        .frame(width: 7, height: 7)
                        .accessibilityLabel(loc("profile.moderation.unread"))
                }
            }
            if let action = item.latestAction {
                HStack(spacing: 6) {
                    Text(action.type)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    if let date = SharedDateFormatters.parseISO8601(action.createdAt) {
                        Text(relativeTimeString(from: date))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if let expiresAt = action.expiresAt, let date = SharedDateFormatters.parseISO8601(expiresAt) {
                        Text("·")
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                        Text(date.formatted(date: .abbreviated, time: .omitted))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let appeal = item.appeal, appeal.state != "none" {
                HStack(spacing: 6) {
                    Text(loc("profile.moderation.appeal"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    RulyxPill(text: appealTitle(appeal.state), tone: appealTone(appeal.state))
                }
                if let note = appeal.note, !note.isEmpty {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
        }
        .padding(.vertical, 2)
    }

    // MARK: Title helpers

    private func reasonTitle(_ rawValue: String) -> String {
        if let reason = ModerationReportReasonType(rawValue: rawValue) {
            return reason.localizedTitle
        }
        return rawValue.components(separatedBy: "#").last ?? rawValue
    }

    private func standingTitle(_ value: String) -> String {
        switch value {
        case "good": loc("profile.moderation.standing.good")
        case "warning": loc("profile.moderation.standing.warning")
        case "atRisk": loc("profile.moderation.standing.at_risk")
        default: value
        }
    }

    private func standingTone(_ value: String) -> RulyxPill.Tone {
        switch value {
        case "good": .green
        case "warning": .orange
        case "atRisk": .red
        default: .neutral
        }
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

    private func enforcementTone(_ value: String) -> Color {
        switch value {
        case "labeled": .warningOrange
        case "removed", "suspended", "takendown": .errorRed
        default: .secondary
        }
    }

    private func appealTitle(_ value: String) -> String {
        switch value {
        case "pending": loc("profile.moderation.appeal.pending")
        case "resolved": loc("profile.moderation.appeal.resolved")
        case "superseded": loc("profile.moderation.appeal.superseded")
        case "expired": loc("profile.moderation.appeal.expired")
        default: loc("profile.moderation.appeal.none")
        }
    }

    private func appealTone(_ value: String) -> RulyxPill.Tone {
        switch value {
        case "pending": .orange
        case "resolved": .green
        default: .neutral
        }
    }

    private func scopeTitle(_ value: String) -> String {
        switch value {
        case "network": loc("profile.moderation.scope.network")
        case "app": loc("profile.moderation.scope.app")
        case "labelOnly": loc("profile.moderation.scope.label_only")
        default: value
        }
    }

    private func subjectTitle(_ subject: ModerationInboxSubject?) -> String {
        guard let subject else { return loc("profile.moderation.subject.other") }
        if subject.isAccount {
            let did = subject.did ?? ""
            return "\(loc("profile.moderation.subject.account")) \(shortIdentifier(did))"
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
}
