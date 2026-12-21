import Foundation

// MARK: - Moderation Report

/// Request body for `com.atproto.moderation.createReport`
/// (lexicon: `lexicons/com/atproto/moderation/createReport.json`).
///
/// Required: `reasonType`, `subject`. `reason` is limited by the lexicon to
/// 2000 graphemes / 20000 UTF-8 bytes; `ModerationReportLimits` enforces both.
struct CreateModerationReportRequest: Encodable, Equatable {
    let reasonType: String
    let reason: String?
    let subject: ModerationReportSubject
    /// Optional tool metadata identifying the reporting client.
    let modTool: ModerationReportTool?
}

/// The subject of a moderation report — either a repo (`repoRef`, by DID) or a
/// record (`strongRef`, by URI + CID). The lexicon subject union requires
/// `did` for repoRef and both `uri` and `cid` for strongRef.
enum ModerationReportSubject: Encodable, Equatable {
    /// Report an account by DID (`com.atproto.admin.defs#repoRef`).
    case repo(did: String)
    /// Report a record such as a post or list (`com.atproto.repo.strongRef`).
    case record(uri: String, cid: String)

    private enum CodingKeys: String, CodingKey {
        case type = "$type"
        case did
        case uri
        case cid
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case let .repo(did):
            try container.encode("com.atproto.admin.defs#repoRef", forKey: .type)
            try container.encode(did, forKey: .did)
        case let .record(uri, cid):
            try container.encode("com.atproto.repo.strongRef", forKey: .type)
            try container.encode(uri, forKey: .uri)
            try container.encode(cid, forKey: .cid)
        }
    }
}

/// Metadata about the client tool that submitted a moderation report.
/// The lexicon describes `meta` as arbitrary JSON about the *tool* — never put
/// reporter account data in here; the service already knows the reporter via
/// the `reportedBy` DID.
struct ModerationReportTool: Encodable, Equatable {
    /// Name/identifier of the reporting client, e.g. `RULYX/1.0.19 (iOS)`.
    let name: String
    /// Additional metadata about the source tool (version/build/platform).
    let meta: [String: String]?

    /// The metadata RULYX attaches to every report it submits.
    static func rulyx(bundle: Bundle = .main) -> ModerationReportTool {
        let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0"
        let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        var meta = ["platform": "iOS"]
        if let build, !build.isEmpty {
            meta["build"] = build
        }
        return ModerationReportTool(name: "RULYX/\(version) (iOS)", meta: meta)
    }
}

/// Response from `com.atproto.moderation.createReport`.
struct CreateModerationReportResponse: Decodable, Equatable {
    let id: Int
    let reasonType: String
    let reason: String?
    let subject: ModerationReportSubjectView?
    let reportedBy: String
    let createdAt: String
}

/// The `subject` echoed back in the createReport response (repoRef or strongRef).
struct ModerationReportSubjectView: Decodable, Equatable {
    let type: String?
    let did: String?
    let uri: String?
    let cid: String?

    private enum CodingKeys: String, CodingKey {
        case type = "$type"
        case did
        case uri
        case cid
    }
}

// MARK: - Report Limits

/// Client-side enforcement of the `createReport` input constraints so reports
/// are never rejected by the moderation service for field length.
enum ModerationReportLimits {
    /// Lexicon `maxGraphemes` for the free-form `reason` field.
    static let maxReasonGraphemes = 2000
    /// Lexicon `maxLength` (UTF-8 bytes) for the free-form `reason` field.
    static let maxReasonUTF8Bytes = 20000

    /// Clamp free text to both limits. Swift `String.prefix` counts extended
    /// grapheme clusters, matching the lexicon's `maxGraphemes`.
    static func boundedReason(_ text: String) -> String {
        var clipped = String(text.prefix(maxReasonGraphemes))
        while clipped.utf8.count > maxReasonUTF8Bytes, !clipped.isEmpty {
            clipped.removeLast()
        }
        return clipped
    }

    /// Trim whitespace, return nil for blank text, and clamp to the lexicon limits.
    static func normalizedReason(_ text: String?) -> String? {
        guard let text else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let bounded = boundedReason(trimmed)
        return bounded.isEmpty ? nil : bounded
    }
}

/// Errors raised before a report is sent because the input cannot satisfy the
/// `createReport` schema.
enum ModerationReportValidationError: LocalizedError, Equatable {
    /// A record subject (post or list) needs a CID for the strongRef.
    case missingRecordCID

    var errorDescription: String? {
        switch self {
        case .missingRecordCID:
            "This item cannot be reported because its content identifier (CID) is missing. Reload and try again."
        }
    }
}

// MARK: - Report Reason Types

/// One category of report reasons from `tools.ozone.report.defs`.
enum ModerationReportReasonCategory: String, CaseIterable, Identifiable, Hashable {
    case violence
    case sexual
    case childSafety = "child_safety"
    case harassment
    case misleading
    case rule
    case selfHarm = "self_harm"
    case appeal
    case other

    var id: String {
        rawValue
    }

    /// Localization key for the category header.
    var titleKey: String {
        "profile.report.category.\(rawValue)"
    }

    /// All reasons belonging to this category, in lexicon order.
    var reasons: [ModerationReportReasonType] {
        ModerationReportReasonType.allCases.filter { $0.category == self }
    }
}

/// Reason types accepted by `com.atproto.moderation.createReport`
/// (`com.atproto.moderation.defs#reasonType`).
///
/// This mirrors the full `tools.ozone.report.defs` taxonomy — the current
/// definitions the lexicon points to for new reports. The legacy
/// `com.atproto.moderation.defs#reason*` tokens are intentionally not exposed.
enum ModerationReportReasonType: String, CaseIterable, Identifiable, Hashable {
    // Violence
    case violenceAnimal = "tools.ozone.report.defs#reasonViolenceAnimal"
    case violenceThreats = "tools.ozone.report.defs#reasonViolenceThreats"
    case violenceGraphic = "tools.ozone.report.defs#reasonViolenceGraphicContent"
    case violenceGlorification = "tools.ozone.report.defs#reasonViolenceGlorification"
    case violenceExtremist = "tools.ozone.report.defs#reasonViolenceExtremistContent"
    case violenceTrafficking = "tools.ozone.report.defs#reasonViolenceTrafficking"
    case violenceOther = "tools.ozone.report.defs#reasonViolenceOther"

    // Sexual
    case sexualAbuseContent = "tools.ozone.report.defs#reasonSexualAbuseContent"
    case sexualNCII = "tools.ozone.report.defs#reasonSexualNCII"
    case sexualDeepfake = "tools.ozone.report.defs#reasonSexualDeepfake"
    case sexualAnimal = "tools.ozone.report.defs#reasonSexualAnimal"
    case sexualUnlabeled = "tools.ozone.report.defs#reasonSexualUnlabeled"
    case sexualOther = "tools.ozone.report.defs#reasonSexualOther"

    // Child safety
    case childSafetyCSAM = "tools.ozone.report.defs#reasonChildSafetyCSAM"
    case childSafetyGroom = "tools.ozone.report.defs#reasonChildSafetyGroom"
    case childSafetyPrivacy = "tools.ozone.report.defs#reasonChildSafetyPrivacy"
    case childSafetyHarassment = "tools.ozone.report.defs#reasonChildSafetyHarassment"
    case childSafetyOther = "tools.ozone.report.defs#reasonChildSafetyOther"

    // Harassment
    case harassmentTroll = "tools.ozone.report.defs#reasonHarassmentTroll"
    case harassmentTargeted = "tools.ozone.report.defs#reasonHarassmentTargeted"
    case harassmentHateSpeech = "tools.ozone.report.defs#reasonHarassmentHateSpeech"
    case harassmentDoxxing = "tools.ozone.report.defs#reasonHarassmentDoxxing"
    case harassmentOther = "tools.ozone.report.defs#reasonHarassmentOther"

    // Misleading & spam
    case misleadingBot = "tools.ozone.report.defs#reasonMisleadingBot"
    case misleadingImpersonation = "tools.ozone.report.defs#reasonMisleadingImpersonation"
    case misleadingSpam = "tools.ozone.report.defs#reasonMisleadingSpam"
    case misleadingScam = "tools.ozone.report.defs#reasonMisleadingScam"
    case misleadingElections = "tools.ozone.report.defs#reasonMisleadingElections"
    case misleadingOther = "tools.ozone.report.defs#reasonMisleadingOther"

    // Rules & security
    case ruleSiteSecurity = "tools.ozone.report.defs#reasonRuleSiteSecurity"
    case ruleProhibitedSales = "tools.ozone.report.defs#reasonRuleProhibitedSales"
    case ruleBanEvasion = "tools.ozone.report.defs#reasonRuleBanEvasion"
    case ruleOther = "tools.ozone.report.defs#reasonRuleOther"

    // Self-harm
    case selfHarmContent = "tools.ozone.report.defs#reasonSelfHarmContent"
    case selfHarmED = "tools.ozone.report.defs#reasonSelfHarmED"
    case selfHarmStunts = "tools.ozone.report.defs#reasonSelfHarmStunts"
    case selfHarmSubstances = "tools.ozone.report.defs#reasonSelfHarmSubstances"
    case selfHarmOther = "tools.ozone.report.defs#reasonSelfHarmOther"

    // Appeal / other
    case appeal = "tools.ozone.report.defs#reasonAppeal"
    case other = "tools.ozone.report.defs#reasonOther"

    var id: String {
        rawValue
    }

    /// The category this reason belongs to.
    var category: ModerationReportReasonCategory {
        switch self {
        case .violenceAnimal, .violenceThreats, .violenceGraphic,
             .violenceGlorification, .violenceExtremist, .violenceTrafficking, .violenceOther:
            .violence
        case .sexualAbuseContent, .sexualNCII, .sexualDeepfake,
             .sexualAnimal, .sexualUnlabeled, .sexualOther:
            .sexual
        case .childSafetyCSAM, .childSafetyGroom, .childSafetyPrivacy,
             .childSafetyHarassment, .childSafetyOther:
            .childSafety
        case .harassmentTroll, .harassmentTargeted, .harassmentHateSpeech,
             .harassmentDoxxing, .harassmentOther:
            .harassment
        case .misleadingBot, .misleadingImpersonation, .misleadingSpam,
             .misleadingScam, .misleadingElections, .misleadingOther:
            .misleading
        case .ruleSiteSecurity, .ruleProhibitedSales, .ruleBanEvasion, .ruleOther:
            .rule
        case .selfHarmContent, .selfHarmED, .selfHarmStunts,
             .selfHarmSubstances, .selfHarmOther:
            .selfHarm
        case .appeal:
            .appeal
        case .other:
            .other
        }
    }

    /// The default reason used when no specific reason is chosen.
    static let simplifiedDefault = ModerationReportReasonType.harassmentOther
}

// MARK: - Shared Request Builder

/// Single place that turns report input into a validated `createReport` body,
/// used by every service that submits reports.
enum ModerationReportRequestFactory {
    static func makeRequest(
        reasonType: ModerationReportReasonType,
        reason: String?,
        subject: ModerationReportSubject,
        bundle: Bundle = .main
    ) -> CreateModerationReportRequest {
        makeRequest(
            reasonTypeRawValue: reasonType.rawValue,
            reason: reason,
            subject: subject,
            bundle: bundle
        )
    }

    /// Raw-string variant for callers that pass a lexicon reason token directly.
    static func makeRequest(
        reasonTypeRawValue: String,
        reason: String?,
        subject: ModerationReportSubject,
        bundle: Bundle = .main
    ) -> CreateModerationReportRequest {
        CreateModerationReportRequest(
            reasonType: reasonTypeRawValue,
            reason: ModerationReportLimits.normalizedReason(reason),
            subject: subject,
            modTool: .rulyx(bundle: bundle)
        )
    }

    /// Record subject guarded against a missing CID (strongRef requires one).
    static func recordSubject(uri: String, cid: String?) throws -> ModerationReportSubject {
        guard let cid = cid?.trimmingCharacters(in: .whitespacesAndNewlines), !cid.isEmpty else {
            throw ModerationReportValidationError.missingRecordCID
        }
        return .record(uri: uri, cid: cid)
    }
}
