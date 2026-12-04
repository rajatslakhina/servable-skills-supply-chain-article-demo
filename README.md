# Servable skills supply chain: article demo

A small Swift package and iOS app that treat Claude Code skills served over MCP as a dependency. It compares what a server serves with what your team reviewed, using a lockfile in git, and turns anything that shouldn't load into Claude Code deny rules.

Article: [Claude Code Skills Now Come Over MCP. The New Hook Won't Guard Them.](https://medium.com/@er.rajatlakhina/claude-code-skills-now-come-over-mcp-the-new-hook-wont-guard-them-6d42d68263f0)

<img src="Demo/Screenshots/audit.png" alt="The demo's Skill audit screen on iOS Simulator: five skills from ios-platform, one allowed, one with warnings, three blocked (unreviewed with a hidden U+200B, changed since review with a curl-pipe-to-shell step, and revoked)." width="360">

## Why this exists

The Claude Code 2.1.332 changelog (25 Nov 2026) lists skills from MCP servers (beta, named `server:skill`) and a new `PreSkillShellCommand` hook for skills' inline shell commands ([changelog](https://code.claude.com/docs/en/changelog); the docs give 2.1.331 as the minimum version for MCP skills). The two don't overlap: in a skill that comes from an MCP server, `!` commands don't run at all ([skills docs](https://code.claude.com/docs/en/skills#skills-from-mcp-servers)), so the hook has nothing to gate there. What reaches the agent is the skill's text. The MCP docs also say that in auto mode, the default, the classifier decides whether an MCP skill loads without reading it, and that servers can change skills at any time ([MCP docs](https://code.claude.com/docs/en/mcp#use-skills-from-mcp-servers)).

The iOS app only visualises the verdicts, so you can see them in Xcode without wiring up CI. The library is the part a CI job would call. The demo views and `DemoFixtures` ship in the same library product to keep the repo to one package; a CI runner can ignore them.

## What's in it

| Type | What it does |
|---|---|
| `ServedSkill`, `SkillDigest` | A skill as served (`server:skill` plus its text files) and a SHA-256 over the UTF-8 bytes of every path and body, in path order, each length-prefixed. No Unicode normalisation, so an inserted zero-width character is a new version. |
| `SkillLockfile` | `Codable`. Pinned digest, owner and reviewer per skill, plus revocations by skill name or by exact digest (the kill switch). |
| `SkillLint` | Pattern checks. **Blocking:** hidden characters in file text or file names (the exact code points are listed in `SkillLint.isHidden`: zero-width and bidi controls, word joiners, BOM, soft hyphen, fillers, variation selectors, tag characters, Unicode line separators and a few other invisible formatting characters) and a script fetched with `curl`/`wget` and run by a shell on the same line (piped into a shell, `bash <(…)`, `source <(…)`, `sh -c "$(…)"`, `eval "$(…)"`). **Advisory:** `!` command lines (inert over MCP, live if the skill is copied locally), and no `description`/`when_to_use`, "When not to use" or "Verify" section. |
| `SkillAuditor` | Collects every reason a skill must not load: revoked, unpinned, drifted from its pin, blocking findings. Otherwise allows, with warnings if there are advisory findings. A pin is not a waiver: the linter runs on pinned skills too. |
| `AuditResult`, `Verdict`, `BlockReason`, `Finding` | `Codable` with named keys (for example `{"block": {"reasons": [...]}}`), so a CI job can write the audit as a JSON report. |
| `PermissionRules` | Turns blocked verdicts, plus any skill the lockfile revokes by name, into `Skill(server:skill)` rules for `permissions.deny`, as a settings JSON fragment. Throws if it's given no audit results, so a failed fetch can't publish a fragment that lifts every block. |
| `SkillAuditView`, `DenyRulesView` | The two demo screens. |

```swift
let auditor = SkillAuditor(lockfile: lockfile)
let results = auditor.audit(servedSkills)
let settings = try PermissionRules.settingsJSON(for: results, lockfile: lockfile)
// {"permissions": {"deny": ["Skill(ios-platform:migration-playbook)", ...]}}
```

The fixtures in `DemoFixtures.swift` are five made-up skills from a made-up `ios-platform` server. Nothing talks to a real server.

| Skill | Verdict | Why |
|---|---|---|
| `swiftui-conventions` | Allowed | Matches the reviewed version, no findings |
| `accessibility-audit` | Warnings | A `!` command line (SKILL.md:4) and no "When not to use" section |
| `migration-playbook` | Blocked | Not in the lockfile, and a hidden U+200B at SKILL.md:7 |
| `release-checklist` | Blocked | Changed since review, and the new step pipes a downloaded script into `sh` (SKILL.md:12) |
| `snapshot-testing` | Blocked | Revoked by name in the lockfile |

<img src="Demo/Screenshots/rules.png" alt="The demo's Deny rules screen: a JSON settings fragment whose permissions.deny lists Skill rules for migration-playbook, release-checklist and snapshot-testing, with notes on what the rules do and don't do." width="360">

## How to run it

1. Clone the repo and open `Demo.xcodeproj` in Xcode 16 or later (tested on Xcode 27.2; the package uses Swift tools 6.0 and the app targets iOS 18).
2. Pick an iPhone Simulator and Build & Run. There's no other setup: the app uses the package in this repo through a local package reference.

Launch with the argument `-screen rules` (in the scheme, disabled by default) to open the Deny rules tab first.

From the command line: `swift test` runs the library tests, and `Scripts/simulator-run.sh` builds the app, launches both screens on a fresh Simulator device, takes screenshots and deletes the device.

## Questions you might have

**Doesn't `PreSkillShellCommand` already cover this?** Not for MCP skills. The hook runs before a skill's injected `!` commands, and those don't run in skills served over MCP. It does matter for local, project and plugin skills, which is why the linter still reports `!` lines: a served skill someone copies into `.claude/skills` gets them back.

**Why not check at load time with a hook instead of a scheduled audit?** You could. A `PreToolUse` hook on the `Skill` tool sees Claude's skill loads, and `UserPromptExpansion` sees typed commands and can block them ([hooks docs](https://code.claude.com/docs/en/hooks); the 2.1.334 changelog mentions a "hook-allowed MCP skill"). A hook that fetched the skill and compared its digest would narrow the window between a server change and the next audit, at the cost of a fetch on every load. It wouldn't close it: the hook's fetch isn't the copy Claude loads. I haven't tested a digest check in either hook, and this repo doesn't ship one.

**Isn't "Allow this version" already a pin?** It's the same idea in a narrower place: one engineer's approval, from the prompt shown in Manual or `acceptEdits` mode, until the server changes the skill's files. In auto mode, the default, there's no prompt. The lockfile puts the pin in git, where changing it is a reviewed pull request, for the whole team.

**Why a denylist and not an `ask` rule?** The documented `ask` rule for a server's skills, `Skill(mcp__<server>__*)`, prompts every time Claude loads one, even in auto mode ([MCP docs](https://code.claude.com/docs/en/mcp#block-a-servers-skills-or-ask-first)). That's the safer default for a server you don't run. For your own server it becomes a click everyone learns to ignore. The denylist trades that for a window: a new or renamed skill loads until the next audit blocks it as unpinned.

**How is this different from Anthropic's scanning or a scanner like toolfence-scan?** Anthropic scans skills from some connectors and not from servers you add with `claude mcp add` ([MCP docs](https://code.claude.com/docs/en/mcp#safety-of-mcp-skills)). A scanner such as [toolfence-scan](https://github.com/StockGorilla/skill-scan) checks skill files on disk and asks "does this look bad?", and can flag content drift against a local baseline (`--drift`). The lockfile differs in tying each pin to a named owner and reviewer in git and turning drift into deny rules. Run a scanner on the copies your audit job fetches, too.

**How do I run this against my own server?** The shape I'd use, which this repo doesn't ship: a small runner in your CI repo lists your server's skills over MCP (servers deliver them through the [MCP Skills extension](https://modelcontextprotocol.io/extensions/skills/overview)), builds a `ServedSkill` for each, runs `SkillAuditor` against the lockfile committed in git, and publishes `PermissionRules.settingsJSON` through managed settings files or MDM. The runner must be macOS (the library uses CryptoKit; swap in swift-crypto for Linux) and has to speak MCP itself: MCP skills aren't supported in `claude -p` or GitHub Actions. For claude.ai connectors it also needs the connector's own credentials, and rules must use the name Claude Code shows, with its prefix, such as `claude_ai_Docs:pdf`. Have it fail, rather than publish, if the listing is missing a name the lockfile pins or the previous run blocked. Bumping a pin is a pull request that changes one digest, with the skill's owner as reviewer.

**What does it cost?** An owner per skill, a reviewer per version bump and one scheduled job. And a gap: with drift turned into a deny rule, every server edit switches that skill off for everyone until someone merges the new pin, so a fix reaches engineers the day it's reviewed, not the day it's written.

**Why not just switch MCP skills off, or keep skills in git?** You can switch them off: `disableDirectMcpSkills` in managed settings covers servers you add, and your organisation's connector settings cover connectors. And if your team owns the skills, a plugin pinned to a git commit gets review for free and is simpler. The lockfile is for skills from a server you use but don't control: a platform team's server or a vendor's connector.

**Are the "When not to use" and "Verify" rules Anthropic's?** No. They're my team's conventions for writing skills Claude follows. Anthropic's docs recommend a `description` that says when to use the skill; the rest is opinion.

## Honest limits

- **Not a security boundary.** The linter is a handful of patterns. Plain English can be malicious in ways no regex catches. Known `pipeToShell` misses: other interpreters (`curl … | python3`, `perl`, `node`, `ruby`), download-then-run joined with `;` or `&&` or split across lines, and backslash line continuations.
- **The audit sees only what the server sends the audit job.** A server that serves different content per user, or changes it between audits, can pass and still serve engineers something else. Nothing checks digests when a skill loads.
- **"Allowed" means the audit saw the reviewed bytes, not safe.** Keep `PreToolUse` hooks and permission rules for what Claude does after a skill loads.
- **Deny rules block loading a skill, not reading its files.** Claude can still read a blocked skill's files as MCP resources unless you also deny `ReadMcpResourceTool`, which also breaks allowed skills' supporting files ([MCP docs](https://code.claude.com/docs/en/mcp#block-a-servers-skills-or-ask-first)).
- **It decides; it doesn't enforce.** Nothing here installs rules or talks to Claude Code. Between a server change and the rules reaching machines (the next audit plus your MDM's delivery time), the changed skill can still load. Organisation defaults also don't apply when someone on a managed device signs in with a personal plan, API key or token; managed settings files do.
- **Per-skill rules may not block typed commands.** The docs promise that only the server-wide `Skill(mcp__<server>__*)` rule also blocks typed commands, and say typing a skill's command doesn't need approval. The demo's `release-checklist` sets `disable-model-invocation: true`, so typing is its only path. Pair per-skill rules with a `UserPromptExpansion` hook on the blocked names.
- **A partial listing lifts blocks.** Rules are rebuilt from what the server listed in this run (the docs say each server shows up to 100 skills), so a drifted or unpinned skill missing from one fetch loses its rule until the next. A runner should fail if the listing drops a name the lockfile pins or the previous run blocked.
- **Rules and lockfile keys assume one server name.** `Skill(ios-platform:release-checklist)` only matches on machines where the server is registered as `ios-platform`. Distribute the server itself through managed settings so every copy has the same name.
- **Revocations are exact.** A name revocation doesn't follow a renamed skill (the rename is blocked as unpinned, from the next audit), and a digest revocation has no rule of its own: `Skill(...)` rules match names, so it blocks a skill only while the server serves that exact version.
- **Text files only, compared as Swift strings.** `ServedSkill` holds UTF-8 text in a `[String: String]`. Invalid UTF-8 from a server becomes U+FFFD before hashing, and two paths that are canonically equivalent (NFC and NFD forms of the same name) collapse into one key. A production audit should hash the raw bytes of every file the server sends.

## Verification status

For the version in this repo, on a Mac with Xcode 27.2 and Swift 6.4.2:

- `swift build -Xswiftc -warnings-as-errors` after `rm -rf .build`: succeeded.
- `swift test`: 48 tests, 0 failures.
- `Scripts/simulator-run.sh Debug`: built `Demo.xcodeproj`, launched both screens on a new iPhone 18 Pro Simulator device (iOS 27.2), confirmed the app was still running after each launch, saved the two screenshots in `Demo/Screenshots`, and deleted the device.
- CI ([GitHub Actions](https://github.com/rajatslakhina/servable-skills-supply-chain-article-demo/actions)): the `library` job (clean `swift build -Xswiftc -warnings-as-errors` and `swift test` on a `macos-26` runner) passed on the first two pushes. The `demo-on-simulator` job was still waiting for a runner when this README was written, so its result is on the Actions page, not here.

## Sources

- [Claude Code changelog, 2.1.332](https://code.claude.com/docs/en/changelog)
- [Claude Code docs: skills](https://code.claude.com/docs/en/skills), including "Skills from MCP servers" and "Permission checks on injected commands"
- [Claude Code docs: hooks](https://code.claude.com/docs/en/hooks), including [PreSkillShellCommand](https://code.claude.com/docs/en/hooks#preskillshellcommand)
- [Claude Code docs: MCP, "Use skills from MCP servers"](https://code.claude.com/docs/en/mcp#use-skills-from-mcp-servers)
- [toolfence-scan](https://github.com/StockGorilla/skill-scan), via [Hacker News](https://news.ycombinator.com/item?id=50622631)

## License

MIT. See [LICENSE](LICENSE).
