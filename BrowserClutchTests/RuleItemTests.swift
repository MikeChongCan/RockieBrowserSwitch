@testable import BrowserClutch
import XCTest

/// `RuleItem` is the settings-row model; its matcher rules and equality drive
/// validation and duplicate detection.
final class RuleItemTests: XCTestCase {
    private func domainRule() -> RuleItem {
        RuleItem(
            id: "d",
            appName: nil,
            source: nil,
            domain: DomainMatch(pattern: "*.example.com"),
            browser: "com.google.Chrome"
        )
    }

    // MARK: - hasMatcher

    func testDomainOnlyRuleHasMatcher() {
        XCTAssertTrue(domainRule().hasMatcher)
    }

    func testAppNameOnlyRuleHasMatcher() {
        var rule = domainRule()
        rule.domain = nil
        rule.appName = "Slack"

        XCTAssertTrue(rule.hasMatcher)
    }

    func testSourceNameOnlyRuleHasMatcher() {
        var rule = domainRule()
        rule.domain = nil
        rule.source = SourceMatch(name: "Slack")

        XCTAssertTrue(rule.hasMatcher)
    }

    func testSourceBundleIdOnlyRuleHasMatcher() {
        var rule = domainRule()
        rule.domain = nil
        rule.source = SourceMatch(bundleId: "com.tinyspeck.slackmacgap")

        XCTAssertTrue(rule.hasMatcher)
    }

    func testSourcePatternOnlyRuleHasMatcher() {
        var rule = domainRule()
        rule.domain = nil
        rule.source = SourceMatch(pattern: "^Slack")

        XCTAssertTrue(rule.hasMatcher)
    }

    func testRuleWithoutAnyMatcherIsInvalid() {
        var rule = domainRule()
        rule.domain = nil

        XCTAssertFalse(rule.hasMatcher)
    }

    func testEmptyDomainMatchObjectIsStillAMatcher() {
        // DomainMatch() matches nothing at runtime, but the field is present, so
        // the row is not rejected as "needs app or domain".
        var rule = domainRule()
        rule.domain = DomainMatch()

        XCTAssertTrue(rule.hasMatcher)
    }

    func testBlankAppNameIsNotAMatcher() {
        var rule = domainRule()
        rule.domain = nil
        rule.appName = "   "

        XCTAssertFalse(rule.hasMatcher)
    }

    func testEmptySourceObjectIsNotAMatcher() {
        var rule = domainRule()
        rule.domain = nil
        rule.source = SourceMatch()

        XCTAssertFalse(rule.hasMatcher)
    }

    // MARK: - effectiveSource

    func testEffectiveSourcePrefersExplicitSource() {
        var rule = domainRule()
        rule.appName = "Picked"
        rule.source = SourceMatch(bundleId: "com.tinyspeck.slackmacgap")

        XCTAssertEqual(rule.effectiveSource?.bundleId, "com.tinyspeck.slackmacgap")
        XCTAssertNil(rule.effectiveSource?.name)
    }

    func testEffectiveSourceDerivesFromAppName() {
        var rule = domainRule()
        rule.appName = "Slack"

        XCTAssertEqual(rule.effectiveSource?.name, "Slack")
    }

    func testEffectiveSourceIsNilWithoutAppOrSource() {
        XCTAssertNil(domainRule().effectiveSource)
    }

    func testEffectiveSourceIgnoresEmptySourceObject() {
        var rule = domainRule()
        rule.source = SourceMatch()
        rule.appName = "Slack"

        XCTAssertEqual(rule.effectiveSource?.name, "Slack")
    }

    // MARK: - Equality (must include source)

    func testEqualityComparesSource() {
        var left = domainRule()
        left.source = SourceMatch(bundleId: "com.a")
        var right = domainRule()
        right.source = SourceMatch(bundleId: "com.b")

        XCTAssertNotEqual(left, right)
    }

    func testEqualityComparesSourceName() {
        var left = domainRule()
        left.source = SourceMatch(name: "Slack")
        var right = domainRule()
        right.source = SourceMatch(name: "Discord")

        XCTAssertNotEqual(left, right)
    }

    func testEqualityComparesSourcePattern() {
        var left = domainRule()
        left.source = SourceMatch(pattern: "^S")
        var right = domainRule()
        right.source = SourceMatch(pattern: "^D")

        XCTAssertNotEqual(left, right)
    }

    func testEqualityComparesDomainExact() {
        var left = domainRule()
        left.domain = DomainMatch(exact: "a.com")
        var right = domainRule()
        right.domain = DomainMatch(exact: "b.com")

        XCTAssertNotEqual(left, right)
    }

    func testEqualityComparesProfile() {
        var left = domainRule()
        left.profile = "Profile 1"
        var right = domainRule()
        right.profile = "Profile 2"

        XCTAssertNotEqual(left, right)
    }

    func testIdenticalRulesAreEqual() {
        XCTAssertEqual(domainRule(), domainRule())
    }

    func testEqualityIncludesIdentifier() {
        var right = domainRule()
        right.id = "other"

        XCTAssertNotEqual(domainRule(), right)
    }

    // MARK: - urlPattern setter keeps the matcher kind

    func testSetterKeepsExactMatcher() {
        var rule = domainRule()
        rule.domain = DomainMatch(exact: "github.com")
        rule.urlPattern = "gitlab.com"

        XCTAssertEqual(rule.domain?.exact, "gitlab.com")
        XCTAssertNil(rule.domain?.pattern)
    }

    func testSetterKeepsContainsMatcher() {
        var rule = domainRule()
        rule.domain = DomainMatch(contains: "github")
        rule.urlPattern = "gitlab"

        XCTAssertEqual(rule.domain?.contains, "gitlab")
        XCTAssertNil(rule.domain?.pattern)
    }

    func testSetterDefaultsToGlobPattern() {
        var rule = domainRule()
        rule.domain = DomainMatch(pattern: "*.a.com")
        rule.urlPattern = "*.b.com"

        XCTAssertEqual(rule.domain?.pattern, "*.b.com")
    }

    func testSetterClearsDomainWhenEmpty() {
        var rule = domainRule()
        rule.urlPattern = "   "

        XCTAssertNil(rule.domain)
    }
}
