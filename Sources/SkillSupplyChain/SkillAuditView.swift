#if canImport(SwiftUI)
import SwiftUI

/// The demo's first screen: one row per served skill, with its verdict and every reason.
public struct SkillAuditView: View {
    let results: [AuditResult]
    let lockfile: SkillLockfile

    public init(results: [AuditResult] = DemoFixtures.results, lockfile: SkillLockfile = DemoFixtures.lockfile) {
        self.results = results
        self.lockfile = lockfile
    }

    public var body: some View {
        List {
            Section {
                ForEach(results) { result in
                    AuditRow(result: result, owner: lockfile.skills[result.qualifiedName]?.owner)
                }
            } header: {
                Text("\(results.count) skills served · \(lockfile.skills.count) pinned · \(lockfile.revoked.count) revoked")
            } footer: {
                Text("Digests are SHA-256 over the skill's files. A pin means someone reviewed that exact content.")
            }
        }
        .navigationTitle("Skill audit")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}

struct AuditRow: View {
    let result: AuditResult
    let owner: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(result.qualifiedName)
                    .font(.footnote.monospaced().weight(.semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Spacer(minLength: 8)
                VerdictBadge(verdict: result.verdict)
            }
            Text("served \(String(result.servedDigest.prefix(12)))…\(owner.map { " · owner \($0)" } ?? "")")
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Label(line.text, systemImage: line.symbol)
                    .font(.caption)
                    .foregroundStyle(line.tint)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private struct Line {
        let text: String
        let symbol: String
        let tint: Color
    }

    private var lines: [Line] {
        switch result.verdict {
        case .allow:
            return [Line(text: "Matches the reviewed version; no findings", symbol: "checkmark.seal", tint: .secondary)]
        case .allowWithWarnings(let findings):
            return findings.map { Line(text: Self.describe($0), symbol: "exclamationmark.triangle", tint: .orange) }
        case .block(let reasons):
            return reasons.flatMap(Self.describe)
        }
    }

    private static func describe(_ reason: BlockReason) -> [Line] {
        switch reason {
        case .revoked(let why):
            return [Line(text: "Revoked: \(why)", symbol: "nosign", tint: .red)]
        case .unpinned:
            return [Line(text: "Not in the lockfile: nobody has reviewed it", symbol: "questionmark.diamond", tint: .red)]
        case .drifted(let pinned, let served):
            return [Line(text: "Changed since review: pinned \(pinned.prefix(8))…, served \(served.prefix(8))…",
                         symbol: "arrow.triangle.branch", tint: .red)]
        case .blockingFindings(let findings):
            return findings.map { Line(text: describe($0), symbol: "xmark.octagon", tint: .red) }
        }
    }

    private static func describe(_ finding: Finding) -> String {
        let place = finding.line.map { "\(finding.file):\($0)" } ?? finding.file
        switch finding.rule {
        case .hiddenCharacter: return "Hidden character \(finding.detail) at \(place)"
        case .pipeToShell: return "Pipes a downloaded script into a shell at \(place)"
        case .injectedShellCommand: return "Injected ! command at \(place): inert over MCP, runs if copied locally"
        case .missingDescription: return "No description: Claude Code falls back to the first non-empty line of the body"
        case .missingWhenNotToUse: return "No \"When not to use\" section"
        case .missingVerification: return "No \"Verify\" section"
        }
    }
}

struct VerdictBadge: View {
    let verdict: Verdict

    var body: some View {
        let (title, tint): (String, Color) = switch verdict {
        case .allow: ("Allowed", .green)
        case .allowWithWarnings: ("Warnings", .orange)
        case .block: ("Blocked", .red)
        }
        Text(title)
            .font(.caption2.weight(.bold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint)
    }
}

/// The demo's second screen: the permission rules the audit would ship to managed settings.
public struct DenyRulesView: View {
    let results: [AuditResult]
    let lockfile: SkillLockfile

    public init(results: [AuditResult] = DemoFixtures.results, lockfile: SkillLockfile = DemoFixtures.lockfile) {
        self.results = results
        self.lockfile = lockfile
    }

    public var body: some View {
        List {
            Section("Generated settings fragment") {
                Text((try? PermissionRules.settingsJSON(for: results, lockfile: lockfile)) ?? "Couldn't encode the rules")
                    .font(.caption2.monospaced())
                    .textSelection(.enabled)
            }
            Section("What this does and doesn't do") {
                Text("`Skill(server:skill)` in `permissions.deny` stops Claude loading that MCP skill. The docs don't say it blocks a typed /server:skill command, so add a UserPromptExpansion hook. It doesn't stop Claude reading the server's files as MCP resources.")
                Text("The audit only writes these rules. A scheduled CI job has to run it and deliver them, for example through managed settings on the team's machines.")
                Text("A clean verdict means the server sent the audit the reviewed bytes, not that every engineer got them or that they're safe. Keep PreToolUse hooks and permission rules for what Claude does after a skill loads.")
            }
            .font(.footnote)
        }
        .navigationTitle("Deny rules")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }
}
#endif
