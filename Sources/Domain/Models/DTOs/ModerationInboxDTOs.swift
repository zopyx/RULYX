import Foundation

// MARK: - Moderation Inbox (tools.ozone.inbox.*)

//
// User-scoped moderation inbox API served by the moderation service and proxied
// through the account's PDS. Unlike tools.ozone.report.* (moderator-only), these
// endpoints are authenticated as the ordinary user and default to the
// authenticated account's DID.

// MARK: - Reports submitted by the authenticated account

/// Response from `tools.ozone.inbox.listReports`.
struct ModerationInboxReportsResponse: Decodable, Equatable {
    let cursor: String?
    let reports: [ModerationInboxReport]
}

/// A moderation report submitted by the authenticated account.
struct ModerationInboxReport: Decodable, Identifiable, Equatable {
    let src: String
    let reportID: Int
    let isRead: Bool
    let reasonType: String
    let reason: String?
    let lastActionTaken: String?
    let scope: String?
    let subject: ModerationInboxSubject?
    let status: String
    let createdAt: String
    let updatedAt: String

    // Detail-only fields (present on `tools.ozone.inbox.getReport`).
    let record: JSONValue?
    let accountStatus: ModerationInboxReportedAccountStatus?
    let subjectStatus: ModerationInboxReportedRecordStatus?

    var id: String {
        "\(src)#\(reportID)"
    }

    private enum CodingKeys: String, CodingKey {
        case src
        case reportID = "id"
        case isRead
        case reasonType
        case reason
        case lastActionTaken
        case scope
        case subject
        case status
        case createdAt
        case updatedAt
        case record
        case accountStatus
        case subjectStatus
    }
}

// MARK: - Report detail (tools.ozone.inbox.getReport)

/// Response from `tools.ozone.inbox.getReport`.
struct ModerationInboxReportDetailResponse: Decodable, Equatable {
    let report: ModerationInboxReport
    let resolution: ModerationInboxResolution?
}

/// Resolution of a submitted report (present once resolved).
struct ModerationInboxResolution: Decodable, Equatable {
    let outcome: String
    let actionTaken: String?
    let scope: String?
    let resolvedAt: String
}

/// Current status of the reported account or record owner.
struct ModerationInboxReportedAccountStatus: Decodable, Equatable {
    let enforcement: String
    let hosting: String?
}

/// Current status of a reported record.
struct ModerationInboxReportedRecordStatus: Decodable, Equatable {
    let takendown: Bool
    let deleted: Bool?
}

/// Subject union as returned in inbox views (repoRef / strongRef / chat refs).
struct ModerationInboxSubject: Decodable, Equatable {
    let type: String?
    let did: String?
    let uri: String?
    let cid: String?
    let convoId: String?
    let messageId: String?

    private enum CodingKeys: String, CodingKey {
        case type = "$type"
        case did
        case uri
        case cid
        case convoId
        case messageId
    }

    var isAccount: Bool {
        if did != nil {
            return true
        }
        return type?.contains("repoRef") == true
    }
}

// MARK: - Moderation actions against the authenticated account

/// Response from `tools.ozone.inbox.listActionedSubjects`.
struct ModerationInboxActionedSubjectsResponse: Decodable, Equatable {
    let cursor: String?
    let subjects: [ModerationInboxActionedSubject]
}

/// A subject belonging to the viewer that has moderation actions against it.
struct ModerationInboxActionedSubject: Decodable, Identifiable, Equatable {
    let src: String
    let subject: ModerationInboxSubject
    let enforcement: ModerationInboxEnforcement
    let appeal: ModerationInboxAppeal?
    let availableActions: [String]?
    let latestAction: ModerationInboxAction?
    let actionCount: Int?
    let isRead: Bool?
    let createdAt: String
    let updatedAt: String

    var id: String {
        "\(src)#\(subject.uri ?? subject.did ?? subject.convoId ?? "subject")#\(updatedAt)"
    }

    private enum CodingKeys: String, CodingKey {
        case src
        case subject
        case enforcement
        case appeal
        case availableActions
        case latestAction
        case actionCount
        case isRead
        case createdAt
        case updatedAt
    }
}

/// Current enforcement state of a subject.
struct ModerationInboxEnforcement: Decodable, Equatable {
    let state: String
    let scope: String?
    let expiresAt: String?
    let labels: [String]?
}

/// State of the viewer's appeal against the actions on a subject.
struct ModerationInboxAppeal: Decodable, Equatable {
    let state: String
    let appealedAt: String?
    let resolvedAt: String?
    let note: String?
    let outcome: String?
    let appealedAction: String?
    let resolutionAction: String?
    let appealableUntil: String?
}

/// A single moderation action taken against a subject.
struct ModerationInboxAction: Decodable, Equatable {
    let id: Int
    let type: String
    let scope: String?
    let createdAt: String
    let reversedAt: String?
    let expiresAt: String?
    let labels: [String]?
    let policies: [ModerationInboxPolicy]?
}

/// Policy referenced by a takedown action.
struct ModerationInboxPolicy: Decodable, Equatable {
    let key: String
    let displayName: String
    let link: String
}

// MARK: - Account status (standing)

/// Response from `tools.ozone.inbox.getAccountStatus`.
struct ModerationInboxAccountStatus: Decodable, Equatable {
    let src: String
    let standing: String
    let hasActiveStrikes: Bool?
    let enforcement: ModerationInboxEnforcement?
    let updatedAt: String
    let expiresAt: String?
}

// MARK: - Subject detail (tools.ozone.inbox.getActionedSubject)

/// Response from `tools.ozone.inbox.getActionedSubject` (`defs#subjectViewDetail`).
struct ModerationInboxSubjectDetail: Decodable, Equatable {
    let src: String
    let subject: ModerationInboxSubject
    let record: JSONValue?
    let account: ModerationInboxReportedAccount?
    let enforcement: ModerationInboxEnforcement
    let appeal: ModerationInboxAppeal?
    let availableActions: [String]?
    let actions: [ModerationInboxAction]
    let cursor: String?
    let reports: ModerationInboxReportsSummary?
    let isRead: Bool?
    let createdAt: String
    let updatedAt: String
}

/// Best-effort current profile info for an account subject.
struct ModerationInboxReportedAccount: Decodable, Equatable {
    let handle: String?
    let profile: JSONValue?
}

/// Aggregate view of reports filed against a subject (no reporter identities).
struct ModerationInboxReportsSummary: Decodable, Equatable {
    let reasonTypes: [String]
    let firstReportedOn: String
    let lastReportedOn: String
}

// MARK: - Notifications (tools.ozone.inbox.listNotifications)

/// Response from `tools.ozone.inbox.listNotifications`.
struct ModerationInboxNotificationsResponse: Decodable, Equatable {
    let cursor: String?
    let notifications: [ModerationInboxNotification]
}

/// A moderation inbox notification (Hinweis) about reports, actions or standing.
struct ModerationInboxNotification: Decodable, Identifiable, Equatable {
    let id: Int
    let reason: String
    let target: ModerationInboxNotificationTarget
    let isRead: Bool
    let createdAt: String
}

/// Notification target union (reportRef, subjectRef or standingRef).
struct ModerationInboxNotificationTarget: Decodable, Equatable {
    let type: String?
    let reportId: Int?
    let subject: ModerationInboxSubject?
    let status: String?
    let actionType: String?
    let actionId: Int?
    let appealOutcome: String?
    let standing: String?
    let previousStanding: String?

    private enum CodingKeys: String, CodingKey {
        case type = "$type"
        case reportId
        case subject
        case status
        case actionType
        case actionId
        case appealOutcome
        case standing
        case previousStanding
    }
}

// MARK: - Appeal request (tools.ozone.inbox.appealActionedSubject)

/// Request body for `tools.ozone.inbox.appealActionedSubject`.
struct ModerationInboxAppealRequest: Encodable, Equatable {
    let subject: ModerationReportSubject
    let reason: String?
    let modTool: ModerationReportTool?

    init(subject: ModerationInboxSubject, reason: String?) {
        if let did = subject.did {
            self.subject = .repo(did: did)
        } else if let uri = subject.uri, let cid = subject.cid {
            self.subject = .record(uri: uri, cid: cid)
        } else {
            // Fallback: encode an empty repoRef; the server rejects invalid subjects.
            self.subject = .repo(did: subject.did ?? "")
        }
        self.reason = reason
        modTool = .rulyx()
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(subject, forKey: .subject)
        if let reason {
            try container.encode(ModerationReportLimits.boundedReason(reason), forKey: .reason)
        }
        if let modTool {
            try container.encode(modTool, forKey: .modTool)
        }
    }

    private enum CodingKeys: String, CodingKey {
        case subject
        case reason
        case modTool
    }
}
