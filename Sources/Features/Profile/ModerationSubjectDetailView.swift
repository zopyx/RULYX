import SwiftUI

/// Detail view for a moderation-actioned subject belonging to the current account —
/// the information shown by Bluesky's moderation notice screen: content preview,
/// enforcement/labels, appeal state + appeal submission, action history and the
/// aggregate report summary. Backed by `tools.ozone.inbox.getActionedSubject`.
struct ModerationSubjectDetailView: View {
    let subject: ModerationInboxSubject
    let subjectIdentifier: String
    let notification: ModerationInboxNotification?
    let account: AppAccount
    let appPassword: String
    let client: LiveBlueskyClient

    @State private var detail: ModerationInboxSubjectDetail?
    @State private var isLoading = true
    @State private var errorMessage: String?

    @State private var isShowingAppealSheet = false
    @State private var appealText = ""
    @State private var isSubmittingAppeal = false
    @State private var appealErrorMessage: String?
    @State private var appealSubmittedMessage: String?

    private var enforcement: ModerationInboxEnforcement? {
        detail?.enforcement
    }

    private var canAppeal: Bool {
        detail?.availableActions?.contains("appeal") == true
            && (detail?.appeal?.state ?? "none") == "none"
    }

    var body: some View {
        List {
            noticeHeaderSection

            if isLoading {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text(loc("profile.moderation.loading"))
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

            contentSection
            if let enforcement {
                enforcementSection(enforcement)
            }
            appealSection
            if let detail, !detail.actions.isEmpty {
                actionsSection(detail.actions)
            }
            if let reports = detail?.reports {
                reportsSummarySection(reports)
            }
            detailsSection
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.rulyxCanvas)
        .navigationTitle(loc("profile.moderation.notice.detail.title"))
        .toolbarTitleDisplayMode(.inline)
        .task { await load(force: false) }
        .sheet(isPresented: $isShowingAppealSheet) {
            appealSheet
        }
        .alert(
            appealSubmittedMessage ?? loc("profile.moderation.appeal.success"),
            isPresented: Binding(
                get: { appealSubmittedMessage != nil },
                set: { if !$0 { appealSubmittedMessage = nil } }
            )
        ) {
            Button(loc("actions.ok")) {
                appealSubmittedMessage = nil
            }
        } message: {
            if appealSubmittedMessage != nil {
                Text(loc("profile.moderation.appeal.success_message"))
            }
        }
    }

    // MARK: - Notice header

    private var noticeHeaderSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 6) {
                Text(serviceName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(headerTitle)
                    .font(.title3.weight(.bold))
                if let date = SharedDateFormatters.parseISO8601(noticeDate) {
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 2)
        }
    }

    private var serviceName: String {
        if let src = detail?.src, src != "did:plc:ar7c4by46qjdydhdevvrndac" {
            return src
        }
        return loc("profile.moderation.service.bsky")
    }

    private var noticeDate: String {
        notification?.createdAt ?? detail?.updatedAt ?? detail?.createdAt ?? ""
    }

    private var headerTitle: String {
        if let notification {
            switch notification.reason {
            case "actionTaken":
                switch notification.target.actionType {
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
        if let enforcement {
            return enforcementTitle(enforcement.state)
        }
        return loc("profile.moderation.notice.reportedSubject")
    }

    // MARK: - Content preview

    private var contentSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 10) {
                    RulyxIconTile(systemImage: contentSymbol, tint: .skyPrimary, size: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(contentTypeTitle)
                            .font(.subheadline.weight(.semibold))
                        Text(contentBody)
                            .font(.subheadline)
                            .foregroundStyle(detail?.record == nil ? .secondary : .primary)
                            .lineLimit(8)
                    }
                    Spacer(minLength: 0)
                }
                if let byline = contentByline {
                    HStack(spacing: 5) {
                        Image(systemName: "person.fill")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .accessibilityHidden(true)
                        Text(byline)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
                if let record = detail?.record {
                    DisclosureGroup {
                        Text(prettyJSON(record))
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .padding(.top, 4)
                    } label: {
                        Text(loc("profile.moderation.detail.record"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .padding(.vertical, 2)
        } header: {
            Text(loc("profile.moderation.notice.your_content"))
        }
    }

    private var contentRecord: [String: JSONValue]? {
        if case let .object(dict) = detail?.record {
            return dict
        }
        return nil
    }

    private var contentRecordType: String {
        if case let .string(value) = contentRecord?["$type"] {
            return value
        }
        return subject.type ?? ""
    }

    private var contentTypeTitle: String {
        let type = contentRecordType
        if type.contains("app.bsky.feed.post") || subject.uri?.contains("/app.bsky.feed.post/") == true {
            return loc("profile.moderation.subject.post")
        }
        if type.contains("app.bsky.graph.list") {
            return loc("profile.moderation.notice.content.type.list")
        }
        if type.contains("app.bsky.actor.profile") {
            return loc("profile.moderation.notice.content.type.profile")
        }
        if type.contains("app.bsky.feed.generator") {
            return loc("profile.moderation.notice.content.type.feed")
        }
        if subject.isAccount {
            return loc("profile.moderation.subject.account")
        }
        return loc("profile.moderation.notice.content.type.unknown")
    }

    private var contentSymbol: String {
        let type = contentRecordType
        if type.contains("app.bsky.feed.post") || subject.uri?.contains("/app.bsky.feed.post/") == true {
            return "text.bubble"
        }
        if type.contains("app.bsky.graph.list") {
            return "list.bullet"
        }
        if type.contains("app.bsky.actor.profile") || subject.isAccount {
            return "person.crop.circle"
        }
        if type.contains("app.bsky.feed.generator") {
            return "dot.radiowaves.left.and.right"
        }
        return "doc.text"
    }

    private var contentBody: String {
        guard let record = contentRecord else {
            return loc("profile.moderation.notice.content_unavailable")
        }
        if case let .string(text) = record["text"], !text.isEmpty {
            return text
        }
        if case let .string(name) = record["name"] {
            if case let .string(description) = record["description"], !description.isEmpty {
                return "\(name)\n\(description)"
            }
            return name
        }
        if case let .string(description) = record["description"], !description.isEmpty {
            return description
        }
        if let displayName = accountDisplayName {
            return displayName
        }
        return loc("profile.moderation.notice.content_unavailable")
    }

    private var accountDisplayName: String? {
        if case let .object(profile) = detail?.account?.profile,
           case let .string(name) = profile["displayName"], !name.isEmpty
        {
            return name
        }
        return nil
    }

    private var contentByline: String? {
        if let displayName = accountDisplayName {
            return loc("profile.moderation.notice.by").replacingOccurrences(of: "{name}", with: displayName)
        }
        if let handle = detail?.account?.handle, !handle.isEmpty {
            return loc("profile.moderation.notice.by").replacingOccurrences(of: "{name}", with: "@\(handle)")
        }
        if let owner = ownerDID(from: subject.uri ?? "") {
            return loc("profile.moderation.notice.by").replacingOccurrences(of: "{name}", with: shortIdentifier(owner))
        }
        return nil
    }

    // MARK: - Enforcement / labels

    private func enforcementSection(_ enforcement: ModerationInboxEnforcement) -> some View {
        Section {
            HStack {
                Text(loc("profile.moderation.enforcement"))
                Spacer()
                Text(enforcementTitle(enforcement.state))
                    .foregroundStyle(.secondary)
            }
            if let scope = enforcement.scope, !scope.isEmpty {
                HStack {
                    Text(loc("profile.moderation.detail.scope"))
                    Spacer()
                    Text(scopeTitle(scope))
                        .foregroundStyle(.secondary)
                }
            }
            if let labels = enforcement.labels, !labels.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(loc("profile.moderation.labels"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    RulyxPill(text: labels.map(labelTitle).joined(separator: ", "), tone: .orange)
                }
                .padding(.vertical, 2)
            }
            if let expiresAt = enforcement.expiresAt, let date = SharedDateFormatters.parseISO8601(expiresAt) {
                HStack {
                    Text(loc("profile.moderation.detail.expires"))
                    Spacer()
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                        .foregroundStyle(.secondary)
                }
            }
        } header: {
            Text(loc("profile.moderation.notice.label_prefix"))
        }
    }

    // MARK: - Appeal

    private var appealSection: some View {
        Section {
            if let appeal = detail?.appeal, appeal.state != "none" {
                HStack {
                    Text(loc("profile.moderation.appeal"))
                    Spacer()
                    RulyxPill(text: appealTitle(appeal.state), tone: appealTone(appeal.state))
                }
                if let outcome = appeal.outcome, !outcome.isEmpty {
                    HStack {
                        Text(loc("profile.moderation.outcome"))
                        Spacer()
                        Text(appealOutcomeTitle(outcome))
                            .foregroundStyle(.secondary)
                    }
                }
                if let appealedAt = appeal.appealedAt, let date = SharedDateFormatters.parseISO8601(appealedAt) {
                    detailRow(loc("profile.moderation.appeal.appealed_at"), value: date.formatted(date: .abbreviated, time: .shortened))
                }
                if let resolvedAt = appeal.resolvedAt, let date = SharedDateFormatters.parseISO8601(resolvedAt) {
                    detailRow(loc("profile.moderation.detail.resolved_at"), value: date.formatted(date: .abbreviated, time: .shortened))
                }
                if let appealedAction = appeal.appealedAction, !appealedAction.isEmpty {
                    detailRow(loc("profile.moderation.detail.action"), value: actionTitle(appealedAction))
                }
                if let resolutionAction = appeal.resolutionAction, !resolutionAction.isEmpty {
                    detailRow(loc("profile.moderation.appeal.resolution_action"), value: actionTitle(resolutionAction))
                }
                if let note = appeal.note, !note.isEmpty {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(loc("profile.moderation.appeal.your_explanation"))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        Text(note)
                            .font(.subheadline)
                    }
                }
            } else if canAppeal {
                VStack(alignment: .leading, spacing: 8) {
                    Text(loc("profile.moderation.notice.appeal_explainer"))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if let until = detail?.appeal?.appealableUntil,
                       let date = SharedDateFormatters.parseISO8601(until)
                    {
                        detailRow(loc("profile.moderation.appeal.until"), value: date.formatted(date: .abbreviated, time: .omitted))
                    }
                    Button {
                        appealText = ""
                        appealErrorMessage = nil
                        isShowingAppealSheet = true
                    } label: {
                        Label(loc("profile.moderation.appeal.action"), systemImage: "arrow.uturn.backward.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding(.vertical, 4)
            }
        } header: {
            Text(loc("profile.moderation.appeal"))
        }
    }

    private var appealSheet: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $appealText)
                        .frame(minHeight: 140)
                        .overlay(alignment: .topLeading) {
                            if appealText.isEmpty {
                                Text(loc("profile.moderation.appeal.placeholder"))
                                    .font(.subheadline)
                                    .foregroundStyle(.tertiary)
                                    .padding(.top, 8)
                                    .padding(.leading, 5)
                                    .allowsHitTesting(false)
                            }
                        }
                } header: {
                    Text(loc("profile.moderation.appeal.explanation"))
                } footer: {
                    Text("\(min(appealText.count, ModerationReportLimits.maxReasonGraphemes))/\(ModerationReportLimits.maxReasonGraphemes)")
                        .font(.caption2)
                        .monospacedDigit()
                }
                if let appealErrorMessage {
                    Section {
                        Text(appealErrorMessage)
                            .font(.footnote)
                            .foregroundStyle(Color.errorRed)
                    }
                }
            }
            .navigationTitle(loc("profile.moderation.appeal.submit"))
            .toolbarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(loc("actions.cancel")) {
                        isShowingAppealSheet = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await submitAppeal() }
                    } label: {
                        if isSubmittingAppeal {
                            ProgressView()
                        } else {
                            Text(loc("actions.submit"))
                        }
                    }
                    .disabled(isSubmittingAppeal)
                }
            }
            .interactiveDismissDisabled(isSubmittingAppeal)
        }
        .onChange(of: appealText) { _, newValue in
            if newValue.count > ModerationReportLimits.maxReasonGraphemes {
                appealText = String(newValue.prefix(ModerationReportLimits.maxReasonGraphemes))
            }
        }
    }

    private func submitAppeal() async {
        guard !isSubmittingAppeal else { return }
        isSubmittingAppeal = true
        appealErrorMessage = nil
        do {
            _ = try await client.appealModerationInboxSubject(
                subject: detail?.subject ?? subject,
                reason: ModerationReportLimits.normalizedReason(appealText),
                account: account,
                appPassword: appPassword
            )
            isSubmittingAppeal = false
            isShowingAppealSheet = false
            appealSubmittedMessage = loc("profile.moderation.appeal.success")
            await load(force: true)
        } catch {
            isSubmittingAppeal = false
            if let apiError = error as? BlueskyAPIError,
               case let .server(message) = apiError,
               !message.isEmpty
            {
                appealErrorMessage = message
            } else {
                appealErrorMessage = loc("profile.moderation.appeal.error")
            }
        }
    }

    // MARK: - Action history

    private func actionsSection(_ actions: [ModerationInboxAction]) -> some View {
        Section {
            ForEach(actions, id: \.id) { action in
                VStack(alignment: .leading, spacing: 5) {
                    HStack(alignment: .top, spacing: 10) {
                        RulyxIconTile(
                            systemImage: actionSymbol(action.type),
                            tint: actionTint(action.type),
                            size: 28
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(actionTitle(action.type))
                                .font(.subheadline.weight(.semibold))
                            if let date = SharedDateFormatters.parseISO8601(action.createdAt) {
                                Text(date.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        Spacer(minLength: 8)
                        if let scope = action.scope, !scope.isEmpty {
                            Text(scopeTitle(scope))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if let labels = action.labels, !labels.isEmpty {
                        Text(labels.map(labelTitle).joined(separator: ", "))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    if let policies = action.policies, !policies.isEmpty {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(policies, id: \.key) { policy in
                                Text(policy.displayName)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    if let reversedAt = action.reversedAt, let date = SharedDateFormatters.parseISO8601(reversedAt) {
                        detailRow(loc("profile.moderation.detail.reversed"), value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                    if let expiresAt = action.expiresAt, let date = SharedDateFormatters.parseISO8601(expiresAt) {
                        detailRow(loc("profile.moderation.detail.expires"), value: date.formatted(date: .abbreviated, time: .shortened))
                    }
                }
                .padding(.vertical, 2)
            }
        } header: {
            Text(loc("profile.moderation.subject.actions"))
        }
    }

    // MARK: - Reports summary

    private func reportsSummarySection(_ summary: ModerationInboxReportsSummary) -> some View {
        Section {
            if summary.reasonTypes.isEmpty {
                Text(loc("profile.moderation.subject.no_reports"))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    Text(loc("profile.moderation.subject.reported_reasons"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(summary.reasonTypes, id: \.self) { reason in
                        Text(reasonTitle(reason))
                            .font(.subheadline)
                    }
                }
                .padding(.vertical, 2)
            }
            detailRow(loc("profile.moderation.subject.first_reported"), value: formattedDay(summary.firstReportedOn))
            detailRow(loc("profile.moderation.subject.last_reported"), value: formattedDay(summary.lastReportedOn))
        } header: {
            Text(loc("profile.moderation.subject.reports_summary"))
        }
    }

    // MARK: - Details

    private var detailsSection: some View {
        Section {
            if let detail {
                detailRow(loc("profile.moderation.detail.service"), value: serviceName, monospaced: true)
                detailRow(loc("profile.moderation.detail.did"), value: detail.subject.did ?? detail.subject.uri ?? subjectIdentifier, monospaced: true)
                if let uri = detail.subject.uri {
                    detailRow(loc("profile.moderation.detail.uri"), value: uri, monospaced: true)
                }
                if let cid = detail.subject.cid {
                    detailRow(loc("profile.moderation.detail.cid"), value: cid, monospaced: true)
                }
                detailRow(loc("profile.moderation.detail.submitted"), value: formattedDate(detail.createdAt))
                detailRow(loc("profile.moderation.detail.updated"), value: formattedDate(detail.updatedAt))
            }
        } header: {
            Text(loc("profile.moderation.detail.details"))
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
            detail = try await client.fetchModerationInboxActionedSubject(
                subject: subjectIdentifier,
                account: account,
                appPassword: appPassword
            )
        } catch {
            if force || detail == nil {
                errorMessage = loc("profile.moderation.detail.error")
            }
            AppLogger.moderation.error(
                "Failed to load actioned subject: \(error.localizedDescription, privacy: .public)"
            )
        }
        isLoading = false
    }

    // MARK: - Rows

    @ViewBuilder
    private func detailRow(_ label: String, value: String, monospaced: Bool = false) -> some View {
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

    // MARK: - Titles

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

    private func scopeTitle(_ value: String) -> String {
        switch value {
        case "network": loc("profile.moderation.scope.network")
        case "app": loc("profile.moderation.scope.app")
        case "labelOnly": loc("profile.moderation.scope.label_only")
        default: value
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

    private func appealOutcomeTitle(_ value: String) -> String {
        switch value {
        case "approved": loc("profile.moderation.appeal.approved")
        case "denied": loc("profile.moderation.appeal.denied")
        default: value
        }
    }

    private func actionTitle(_ value: String) -> String {
        switch value {
        case "labelApplied": loc("profile.moderation.action.labelApplied")
        case "labelRemoved": loc("profile.moderation.action.labelRemoved")
        case "takedown": loc("profile.moderation.action.takedown")
        case "takedownReversed": loc("profile.moderation.action.takedownReversed")
        case "suspend": loc("profile.moderation.action.suspend")
        case "restore": loc("profile.moderation.action.restore")
        default: value
        }
    }

    private func actionSymbol(_ value: String) -> String {
        switch value {
        case "labelApplied": "tag.fill"
        case "labelRemoved": "tag.slash.fill"
        case "takedown", "suspend": "hand.raised.fill"
        case "takedownReversed", "restore": "arrow.uturn.backward.circle.fill"
        default: "shield.lefthalf.filled"
        }
    }

    private func actionTint(_ value: String) -> Color {
        switch value {
        case "labelApplied": .warningOrange
        case "labelRemoved", "takedownReversed", "restore": .successGreen
        case "takedown", "suspend": .errorRed
        default: .secondary
        }
    }

    private func labelTitle(_ value: String) -> String {
        switch value {
        case "spam": loc("profile.moderation.label.spam")
        case "!hide": loc("profile.moderation.label.hide")
        case "!warn": loc("profile.moderation.label.warn")
        case "porn": loc("profile.moderation.label.porn")
        case "nudity": loc("profile.moderation.label.nudity")
        case "gore": loc("profile.moderation.label.gore")
        case "impersonation": loc("profile.moderation.label.impersonation")
        case "scam": loc("profile.moderation.label.scam")
        case "misleading": loc("profile.moderation.label.misleading")
        case "rude": loc("profile.moderation.label.rude")
        case "intolerance": loc("profile.moderation.label.intolerance")
        case "violent": loc("profile.moderation.label.violent")
        case "self-harm": loc("profile.moderation.label.self_harm")
        case "none": loc("profile.moderation.label.none")
        default: value
        }
    }

    private func reasonTitle(_ rawValue: String) -> String {
        if let reason = ModerationReportReasonType(rawValue: rawValue) {
            return reason.localizedTitle
        }
        return rawValue.components(separatedBy: "#").last ?? rawValue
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
            if uri.contains("/app.bsky.graph.list/") {
                return "\(loc("profile.moderation.notice.content.type.list")) \(shortIdentifier(ownerDID(from: uri) ?? uri))"
            }
            return "\(loc("profile.moderation.subject.other")) \(shortIdentifier(uri))"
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

    private func formattedDate(_ iso: String) -> String {
        guard let date = SharedDateFormatters.parseISO8601(iso) else { return iso }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func formattedDay(_ iso: String) -> String {
        guard let date = SharedDateFormatters.parseISO8601(iso) else { return iso }
        return date.formatted(date: .abbreviated, time: .omitted)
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
