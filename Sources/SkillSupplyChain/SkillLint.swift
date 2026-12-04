import Foundation

/// One thing the linter noticed in a skill's text.
public struct Finding: Sendable, Hashable, Codable {
    public enum Rule: String, Sendable, CaseIterable, Codable {
        /// Characters a reviewer can't see in an editor or rendered Markdown but the model
        /// still reads: see ``SkillLint/isHidden(_:)`` for the exact list.
        case hiddenCharacter
        /// A script fetched with `curl` or `wget` and run by a shell in the same line.
        case pipeToShell
        /// A `!` command line or a ```` ```! ```` block. These don't run in a skill served
        /// over MCP, but they do run if someone copies the skill into `.claude/skills`
        /// or a plugin, where a `PreSkillShellCommand` hook can gate them.
        case injectedShellCommand
        /// No `description:` or `when_to_use:` in the frontmatter, so Claude Code falls back
        /// to the first non-empty line of the body to decide when the skill applies.
        case missingDescription
        /// No "When not to use" heading: the skill says when it applies but not when it doesn't.
        case missingWhenNotToUse
        /// No "Verify" or "Verification" heading: nothing tells Claude how to check its work.
        case missingVerification
    }

    public enum Severity: String, Sendable, Codable {
        /// Blocks the skill until someone changes it or reviews it again.
        case blocking
        /// Reported, but the skill still loads.
        case advisory
    }

    public let rule: Rule
    public let file: String
    /// 1-based line number, or nil when the finding is about the whole file.
    public let line: Int?
    public let detail: String

    public init(rule: Rule, file: String, line: Int?, detail: String) {
        self.rule = rule
        self.file = file
        self.line = line
        self.detail = detail
    }

    public var severity: Severity {
        switch rule {
        case .hiddenCharacter, .pipeToShell: return .blocking
        case .injectedShellCommand, .missingDescription, .missingWhenNotToUse, .missingVerification: return .advisory
        }
    }
}

/// Pattern checks over a skill's text. This is a tripwire for review, not a
/// security boundary: a determined author can phrase an instruction no regex catches.
public enum SkillLint {
    public static func findings(in skill: ServedSkill) -> [Finding] {
        var result: [Finding] = []
        for path in skill.files.keys.sorted() {
            if let scalar = path.unicodeScalars.first(where: isHidden) {
                result.append(Finding(rule: .hiddenCharacter, file: path, line: nil,
                                      detail: String(format: "U+%04X in the file name", scalar.value)))
            }
            let text = skill.files[path] ?? ""
            for (index, line) in lines(of: text).enumerated() {
                let number = index + 1
                if let scalar = line.unicodeScalars.first(where: isHidden) {
                    result.append(Finding(rule: .hiddenCharacter, file: path, line: number,
                                          detail: String(format: "U+%04X", scalar.value)))
                }
                if isPipeToShell(line) {
                    result.append(Finding(rule: .pipeToShell, file: path, line: number,
                                          detail: line.trimmingCharacters(in: .whitespaces)))
                }
                if path.hasSuffix(".md"), isInjectedShell(line) {
                    result.append(Finding(rule: .injectedShellCommand, file: path, line: number,
                                          detail: line.trimmingCharacters(in: .whitespaces)))
                }
            }
        }
        if let markdown = skill.skillMarkdown {
            result += structureFindings(markdown)
        } else {
            result.append(Finding(rule: .missingDescription, file: "SKILL.md", line: nil, detail: "no SKILL.md"))
        }
        return result
    }

    /// Splits on `\n`, `\r\n` and `\r` only, the way editors number lines. Unicode line and
    /// paragraph separators stay inside the line, where ``isHidden(_:)`` reports them.
    static func lines(of text: String) -> [Substring] {
        text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == "\n" || $0 == "\r\n" || $0 == "\r" })
    }

    // MARK: - Rules

    /// Characters a reviewer can't see in most editors or in rendered Markdown.
    static func isHidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x0085,            // next line
             0x00AD,            // soft hyphen
             0x034F,            // combining grapheme joiner
             0x061C,            // Arabic letter mark (bidi)
             0x115F, 0x1160,    // Hangul fillers
             0x17B4, 0x17B5,    // Khmer inherent vowels
             0x180B...0x180F,   // Mongolian free variation selectors and vowel separator
             0x200B...0x200F,   // zero-width space/joiners, LRM, RLM
             0x2028, 0x2029,    // line and paragraph separators
             0x202A...0x202E,   // bidi embeddings and overrides
             0x2060...0x2064,   // word joiner, invisible operators
             0x2066...0x2069,   // bidi isolates
             0x206A...0x206F,   // deprecated format controls
             0x3164,            // Hangul filler
             0xFE00...0xFE0F,   // variation selectors
             0xFEFF,            // byte-order mark / zero-width no-break space
             0xFFA0,            // halfwidth Hangul filler
             0xFFF9...0xFFFB,   // interlinear annotation controls
             0x1D173...0x1D17A, // musical formatting controls
             0x1BCA0...0x1BCA3, // shorthand format controls
             0xE0000...0xE007F, // tag characters
             0xE0100...0xE01EF: // variation selectors supplement
            return true
        default:
            return false
        }
    }

    /// A `curl`/`wget` download run by a shell on the same line: piped into `sh`/`bash`/`zsh`/`dash`/`ksh`
    /// (also by absolute path, through `tee`, `env` or `sudo` with options), `bash <(curl …)`,
    /// `source <(curl …)` or `. <(curl …)`, `sh -c "$(curl …)"` and `eval "$(curl …)"`.
    /// Known misses: other interpreters (`python`, `perl`, `node`, `ruby`), download-then-run joined
    /// with `;` or `&&` or split across lines, and backslash continuations.
    static func isPipeToShell(_ line: Substring) -> Bool {
        line.contains(/(?i)\b(curl|wget)\b[^\n]*\|\s*(sudo(\s+-\S+(\s+[^\s|-]\S*)?)*\s+)?(env\s+)?(\/\S*\/)?(ba|z|da|k)?sh\b/)
            || line.contains(/(?i)\b(ba|z|da|k)?sh\s+<\(\s*(curl|wget)\b/)
            || line.contains(/(?i)(^|[\s;&|])(source|\.)\s+<\(\s*(curl|wget)\b/)
            || line.contains(/(?i)\b(ba|z|da|k)?sh\s+-c\s+["']?\$\(\s*(curl|wget)\b/)
            || line.contains(/(?i)\beval\s+["']?\$\(\s*(curl|wget)\b/)
    }

    /// Claude Code recognises `!` followed by a backtick only at the start of a line
    /// or after whitespace (so `KEY=!`cmd`` stays literal), and ```` ```! ```` opens a block.
    static func isInjectedShell(_ line: Substring) -> Bool {
        if line.trimmingCharacters(in: .whitespaces).hasPrefix("```!") { return true }
        var previous: Character?
        var iterator = line.makeIterator()
        while let character = iterator.next() {
            if character == "!", previous == nil || previous?.isWhitespace == true {
                var lookahead = iterator
                if lookahead.next() == "`" { return true }
            }
            previous = character
        }
        return false
    }

    static func structureFindings(_ markdown: String) -> [Finding] {
        let lines = lines(of: markdown).map(String.init)
        var findings: [Finding] = []

        var hasTrigger = false
        var bodyStart = 0
        // Claude Code reads frontmatter only when `---` is the very first line.
        if lines.first == "---",
           let close = lines.dropFirst().firstIndex(where: { $0.trimmingCharacters(in: .whitespaces) == "---" }) {
            let frontmatter = Array(lines[1..<close])
            hasTrigger = hasValue("description", in: frontmatter) || hasValue("when_to_use", in: frontmatter)
            bodyStart = close + 1
        }
        if !hasTrigger {
            findings.append(Finding(rule: .missingDescription, file: "SKILL.md", line: nil,
                                    detail: "frontmatter has no description"))
        }

        let headings = lines.dropFirst(bodyStart).compactMap(headingText)
        if !headings.contains(where: { $0.hasPrefix("when not to use") }) {
            findings.append(Finding(rule: .missingWhenNotToUse, file: "SKILL.md", line: nil,
                                    detail: "no \"When not to use\" heading"))
        }
        if !headings.contains(where: { $0.hasPrefix("verif") }) {
            findings.append(Finding(rule: .missingVerification, file: "SKILL.md", line: nil,
                                    detail: "no \"Verify\" heading"))
        }
        return findings
    }

    /// True when a top-level frontmatter key has a non-empty value: inline text that isn't
    /// just quotes, or a block scalar (`>` / `|`) or empty inline value followed by an
    /// indented non-empty line.
    static func hasValue(_ key: String, in frontmatter: [String]) -> Bool {
        for (index, line) in frontmatter.enumerated() where line.hasPrefix(key + ":") {
            let value = line.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
            if value.isEmpty || value.first == ">" || value.first == "|" {
                let next = frontmatter.indices.contains(index + 1) ? frontmatter[index + 1] : ""
                if next.first?.isWhitespace == true, !next.trimmingCharacters(in: .whitespaces).isEmpty { return true }
                continue
            }
            if !value.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ")).isEmpty { return true }
        }
        return false
    }

    /// The lowercased text of a Markdown ATX heading (`#` to `######`), or nil.
    static func headingText(_ line: String) -> String? {
        let hashes = line.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes) else { return nil }
        let rest = line.dropFirst(hashes)
        guard rest.first == " " else { return nil }
        return rest.trimmingCharacters(in: .whitespaces).lowercased()
    }
}
