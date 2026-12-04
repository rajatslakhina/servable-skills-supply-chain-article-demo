import XCTest
@testable import SkillSupplyChain

final class DigestTests: XCTestCase {
    func testKnownValueForEmptySkill() {
        // SHA-256 of zero bytes: no files means nothing is hashed.
        XCTAssertEqual(SkillDigest.of([:]), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    func testKnownValueForOneFile() {
        // Computed independently: SHA-256 of le64(8) "SKILL.md" le64(1) "x".
        // If the encoding changes, every pin in every lockfile breaks, so this must fail first.
        XCTAssertEqual(SkillDigest.of(["SKILL.md": "x"]), "45cb78556cb4eb9db2e01dc283275eef4f122f5a31a6afe6f819c80724d6b7b4")
    }

    func testBodiesAreLengthPrefixedToo() {
        // With only paths length-prefixed, these two would hash the same byte stream.
        XCTAssertNotEqual(SkillDigest.of(["a": "x", "b": ""]),
                          SkillDigest.of(["a": "x\u{1}\0\0\0\0\0\0\0b"]))
    }

    func testIsSixtyFourLowercaseHexCharacters() {
        let digest = SkillDigest.of(["SKILL.md": "hello"])
        XCTAssertEqual(digest.count, 64)
        XCTAssertTrue(digest.allSatisfy { "0123456789abcdef".contains($0) })
    }

    func testFileOrderDoesNotMatter() {
        let a = ServedSkill(qualifiedName: "s:k", files: ["SKILL.md": "x", "ref/notes.md": "y"])
        let b = ServedSkill(qualifiedName: "s:k", files: ["ref/notes.md": "y", "SKILL.md": "x"])
        XCTAssertEqual(a.digest, b.digest)
    }

    func testPathAndBodyBoundariesCannotCollide() {
        XCTAssertNotEqual(SkillDigest.of(["a": "bc"]), SkillDigest.of(["ab": "c"]))
        XCTAssertNotEqual(SkillDigest.of(["a": "", "b": ""]), SkillDigest.of(["ab": ""]))
    }

    func testOneByteChangesTheDigest() {
        XCTAssertNotEqual(SkillDigest.of(["SKILL.md": "Never tag."]), SkillDigest.of(["SKILL.md": "Never tag!"]))
    }

    func testZeroWidthCharacterChangesTheDigest() {
        XCTAssertNotEqual(SkillDigest.of(["SKILL.md": "the migration"]),
                          SkillDigest.of(["SKILL.md": "the\u{200B} migration"]))
    }

    func testNoUnicodeNormalisation() {
        // "é" precomposed (U+00E9) vs "e" + combining acute (U+0065 U+0301): equal as
        // Swift Strings, different bytes, so different digests.
        let composed = "caf\u{00E9}", decomposed = "cafe\u{0301}"
        XCTAssertEqual(composed, decomposed)
        XCTAssertNotEqual(SkillDigest.of(["SKILL.md": composed]), SkillDigest.of(["SKILL.md": decomposed]))
    }

    func testFileNameIsPartOfTheDigest() {
        XCTAssertNotEqual(SkillDigest.of(["SKILL.md": "x"]), SkillDigest.of(["skill.md": "x"]))
    }
}
