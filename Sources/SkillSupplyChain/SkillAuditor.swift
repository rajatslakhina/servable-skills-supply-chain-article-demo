import Foundation

/// Why a skill must not load.
public enum BlockReason: Sendable, Hashable, Codable {
    /// The lockfile's kill switch names this skill or this exact version.
    case revoked(reason: String)
    /// No one has reviewed any version of this skill.
    case unpinned
    /// The server now serves different content from the version that was reviewed.
    case drifted(pinned: String, served: String)
    /// The served text trips a blocking lint rule.
    case blockingFindings(findings: [Finding])
}

public enum Verdict: Sendable, Hashable, Codable {
    case allow
    /// Loads, but the skill falls short of the team's writing conventions.
    case allowWithWarnings(findings: [Finding])
    /// Every reason that applies, in the order revoked, unpinned, drifted, findings.
    case block(reasons: [BlockReason])

    public var isBlocked: Bool {
        if case .block = self { return true }
        return false
    }
}

/// One skill's verdict. `Codable`, so a CI job can write the whole audit as a JSON report.
public struct AuditResult: Sendable, Hashable, Identifiable, Codable {
    public let qualifiedName: String
    public let servedDigest: String
    public let verdict: Verdict
    public var id: String { qualifiedName }

    public init(qualifiedName: String, servedDigest: String, verdict: Verdict) {
        self.qualifiedName = qualifiedName
        self.servedDigest = servedDigest
        self.verdict = verdict
    }
}

/// Compares what a server serves today with what the team reviewed.
///
/// It decides; it doesn't enforce. Enforcement is a scheduled CI job that runs the
/// audit and ships ``PermissionRules`` to managed settings (see the README).
public struct SkillAuditor: Sendable {
    public let lockfile: SkillLockfile

    public init(lockfile: SkillLockfile) {
        self.lockfile = lockfile
    }

    public func audit(_ skill: ServedSkill) -> AuditResult {
        let served = skill.digest
        var reasons: [BlockReason] = []

        if let revocation = lockfile.revoked.first(where: { $0.matches(skill, digest: served) }) {
            reasons.append(.revoked(reason: revocation.reason))
        }
        if let pin = lockfile.skills[skill.qualifiedName] {
            if pin.digest != served {
                reasons.append(.drifted(pinned: pin.digest, served: served))
            }
        } else {
            reasons.append(.unpinned)
        }

        let findings = SkillLint.findings(in: skill)
        let blocking = findings.filter { $0.severity == .blocking }
        if !blocking.isEmpty {
            reasons.append(.blockingFindings(findings: blocking))
        }

        let verdict: Verdict
        if !reasons.isEmpty {
            verdict = .block(reasons: reasons)
        } else if findings.isEmpty {
            verdict = .allow
        } else {
            verdict = .allowWithWarnings(findings: findings)
        }
        return AuditResult(qualifiedName: skill.qualifiedName, servedDigest: served, verdict: verdict)
    }

    /// Audits every skill, sorted by qualified name.
    public func audit(_ skills: [ServedSkill]) -> [AuditResult] {
        skills.map(audit).sorted { $0.qualifiedName < $1.qualifiedName }
    }
}

/// Turns blocked verdicts into Claude Code permission rules.
///
/// `Skill(server:skill)` in `permissions.deny` is the documented way to block one MCP
/// skill (Claude Code docs, MCP, "Set rules for a server's skills"). The docs promise that only the
/// server-wide `Skill(mcp__<server>__*)` rule also blocks typed commands, so pair these with a
/// `UserPromptExpansion` hook on the same names. Rules match the server name as each machine
/// registered it, so the server should be managed too. This type only writes the rules;
/// whoever runs the audit decides where they go (managed settings, in the README's setup).
public enum PermissionRules {
    /// One rule per blocked skill, plus one per skill the lockfile revokes by name even
    /// when the server isn't serving it today, so it stays off if it comes back.
    /// A revocation by digest has no rule of its own: it blocks a skill by name only
    /// while the server serves that exact version.
    public static func denyRules(for results: [AuditResult], lockfile: SkillLockfile) -> [String] {
        var names = Set(results.filter(\.verdict.isBlocked).map(\.qualifiedName))
        for revocation in lockfile.revoked where revocation.kind == .skill {
            names.insert(revocation.value)
        }
        return names.map { "Skill(\($0))" }.sorted()
    }

    public enum Failure: Error, Equatable {
        /// The audit had no results, which usually means the fetch failed, not that the server serves nothing.
        case noSkillsAudited
    }

    /// A settings fragment, `{"permissions": {"deny": [...]}}`, pretty-printed with sorted keys.
    /// Throws ``Failure/noSkillsAudited`` when given no results, so a failed fetch can't publish a
    /// fragment that lifts every drift and unpinned block. A non-empty, all-clean audit gives `deny: []`.
    public static func settingsJSON(for results: [AuditResult], lockfile: SkillLockfile) throws -> String {
        guard !results.isEmpty else { throw Failure.noSkillsAudited }
        struct Settings: Encodable {
            struct Permissions: Encodable { let deny: [String] }
            let permissions: Permissions
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(Settings(permissions: .init(deny: denyRules(for: results, lockfile: lockfile))))
        return String(decoding: data, as: UTF8.self)
    }
}
