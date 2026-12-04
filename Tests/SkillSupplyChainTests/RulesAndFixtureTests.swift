import XCTest
@testable import SkillSupplyChain

final class RulesAndFixtureTests: XCTestCase {
    private let lock = DemoFixtures.lockfile
    private let results = DemoFixtures.results

    func testDemoVerdictsAreTheOnesTheArticleDescribes() throws {
        let byName = Dictionary(uniqueKeysWithValues: results.map { ($0.qualifiedName, $0.verdict) })
        XCTAssertEqual(results.count, 5)
        XCTAssertEqual(byName["ios-platform:swiftui-conventions"], .allow)

        guard case .allowWithWarnings(let warnings) = byName["ios-platform:accessibility-audit"] else {
            return XCTFail("accessibility-audit should load with warnings")
        }
        XCTAssertEqual(warnings.map(\.rule), [.injectedShellCommand, .missingWhenNotToUse])
        XCTAssertEqual(warnings.first?.line, 4)

        guard case .block(let release) = byName["ios-platform:release-checklist"] else { return XCTFail("release") }
        XCTAssertEqual(release.count, 2)
        guard case .drifted = release.first, case .blockingFindings(let rf) = release.last else { return XCTFail("release reasons") }
        XCTAssertEqual(rf.map(\.rule), [.pipeToShell])
        XCTAssertEqual(rf.first?.line, 12)

        guard case .block(let migration) = byName["ios-platform:migration-playbook"] else { return XCTFail("migration") }
        XCTAssertEqual(migration.first, .unpinned)
        guard case .blockingFindings(let mf) = migration.last else { return XCTFail("migration findings") }
        XCTAssertEqual(mf, [Finding(rule: .hiddenCharacter, file: "SKILL.md", line: 7, detail: "U+200B")])
        XCTAssertEqual(migration.count, 2)

        guard case .block(let snapshot) = byName["ios-platform:snapshot-testing"] else { return XCTFail("snapshot") }
        XCTAssertEqual(snapshot.count, 1)
        guard case .revoked = snapshot.first else { return XCTFail("snapshot revoked") }
    }

    func testDemoDenyRules() {
        XCTAssertEqual(PermissionRules.denyRules(for: results, lockfile: lock), [
            "Skill(ios-platform:migration-playbook)",
            "Skill(ios-platform:release-checklist)",
            "Skill(ios-platform:snapshot-testing)",
        ])
    }

    func testRevokedNameGetsARuleEvenWhenNotServed() {
        let gone = SkillLockfile(revoked: [.init(kind: .skill, value: "srv:gone", reason: "r"),
                                           .init(kind: .digest, value: "abc", reason: "r")])
        XCTAssertEqual(PermissionRules.denyRules(for: [], lockfile: gone), ["Skill(srv:gone)"])
    }

    func testRuleForABlockedAndRevokedSkillAppearsOnce() {
        let rules = PermissionRules.denyRules(for: results, lockfile: lock)
        XCTAssertEqual(rules.filter { $0 == "Skill(ios-platform:snapshot-testing)" }.count, 1)
    }

    func testSettingsJSONShape() throws {
        let json = try PermissionRules.settingsJSON(for: results, lockfile: lock)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let permissions = try XCTUnwrap(object["permissions"] as? [String: Any])
        XCTAssertEqual(permissions["deny"] as? [String], PermissionRules.denyRules(for: results, lockfile: lock))
        XCTAssertEqual(object.count, 1)
        XCTAssertEqual(permissions.count, 1)
    }

    func testAuditResultsRoundTripThroughJSONForCIReports() throws {
        let decoded = try JSONDecoder().decode([AuditResult].self, from: JSONEncoder().encode(results))
        XCTAssertEqual(decoded, results)
    }

    func testNoResultsThrowsSoAFailedFetchCannotLiftEveryBlock() {
        XCTAssertThrowsError(try PermissionRules.settingsJSON(for: [], lockfile: lock)) { error in
            XCTAssertEqual(error as? PermissionRules.Failure, .noSkillsAudited)
        }
    }

    func testAllCleanAuditGivesAnEmptyDenyList() throws {
        let clean = [AuditResult(qualifiedName: "srv:a", servedDigest: "d", verdict: .allow)]
        let json = try PermissionRules.settingsJSON(for: clean, lockfile: .init())
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: [String: [String]]])
        XCTAssertEqual(object["permissions"]?["deny"], [])
    }

    func testCIReportJSONUsesNamedKeys() throws {
        let blocked = AuditResult(qualifiedName: "srv:a", servedDigest: "d", verdict: .block(reasons: [.unpinned]))
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(blocked)) as? [String: Any])
        let verdict = try XCTUnwrap(object["verdict"] as? [String: Any])
        let block = try XCTUnwrap(verdict["block"] as? [String: Any])
        XCTAssertNotNil(block["reasons"] as? [Any])
        XCTAssertNil(block["_0"])
    }
}
