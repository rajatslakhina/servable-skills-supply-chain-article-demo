import CryptoKit
import Foundation

/// A skill as an MCP server serves it: the name Claude Code shows (`server:skill`)
/// and the skill's text files, keyed by path relative to the skill folder.
public struct ServedSkill: Sendable, Hashable {
    public let qualifiedName: String
    public let files: [String: String]

    public init(qualifiedName: String, files: [String: String]) {
        self.qualifiedName = qualifiedName
        self.files = files
    }

    /// The skill's entry file, if the server sent one.
    public var skillMarkdown: String? { files["SKILL.md"] }

    /// SHA-256 of every file, as lowercase hex. See ``SkillDigest``.
    public var digest: String { SkillDigest.of(files) }
}

/// A content digest for a skill: what the lockfile pins and what a reviewer signed off.
///
/// Files are hashed in path order, and every path and body is prefixed with its
/// UTF-8 byte length, so the order the server lists files in doesn't matter and
/// `("a", "bc")` can't produce the same digest as `("ab", "c")`. The text is hashed
/// byte for byte, with no Unicode normalisation: an inserted zero-width character
/// changes the digest, which is the point.
public enum SkillDigest {
    public static func of(_ files: [String: String]) -> String {
        var hasher = SHA256()
        for path in files.keys.sorted(by: { Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8)) }) {
            let body = files[path] ?? ""
            append(Array(path.utf8), to: &hasher)
            append(Array(body.utf8), to: &hasher)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private static func append(_ bytes: [UInt8], to hasher: inout SHA256) {
        var length = UInt64(bytes.count).littleEndian
        withUnsafeBytes(of: &length) { hasher.update(bufferPointer: $0) }
        hasher.update(data: bytes)
    }
}
