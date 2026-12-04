import Foundation

/// The team's record of which skill versions were reviewed, who owns each skill,
/// and which skills or versions are switched off. It lives in git, so a change to
/// it goes through code review like any other dependency bump.
public struct SkillLockfile: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        /// ``SkillDigest`` of the version that was reviewed.
        public let digest: String
        /// The person or team who answers for this skill.
        public let owner: String
        /// Who reviewed the pinned version.
        public let reviewedBy: String

        public init(digest: String, owner: String, reviewedBy: String) {
            self.digest = digest
            self.owner = owner
            self.reviewedBy = reviewedBy
        }
    }

    /// The kill switch: a skill name, or one exact version, that must not load.
    public struct Revocation: Codable, Sendable, Equatable {
        public enum Kind: String, Codable, Sendable {
            /// Matches every version of a skill, by its qualified name.
            case skill
            /// Matches one version, by its digest, whatever the skill is called.
            case digest
        }

        public let kind: Kind
        public let value: String
        public let reason: String

        public init(kind: Kind, value: String, reason: String) {
            self.kind = kind
            self.value = value
            self.reason = reason
        }

        func matches(_ skill: ServedSkill, digest: String) -> Bool {
            switch kind {
            case .skill: return value == skill.qualifiedName
            case .digest: return value == digest
            }
        }
    }

    /// Pinned versions, keyed by qualified name (`server:skill`).
    public var skills: [String: Entry]
    public var revoked: [Revocation]

    public init(skills: [String: Entry] = [:], revoked: [Revocation] = []) {
        self.skills = skills
        self.revoked = revoked
    }
}
