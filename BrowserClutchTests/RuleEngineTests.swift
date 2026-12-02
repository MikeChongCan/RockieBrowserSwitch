@testable import BrowserClutch
import XCTest

final class RuleEngineTests: XCTestCase {
    // MARK: - Basic Routing

    func testReturnsDefaultBrowserWhenNoRules() throws {
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertEqual(options.browser, "com.apple.Safari")
        XCTAssertFalse(options.private)
        XCTAssertFalse(options.newWindow)
    }

    func testReturnsDefaultBrowserWhenNoMatch() throws {
        let rule = Rule(
            id: "slack-rule",
            priority: 100,
            source: SourceMatch(name: "Slack"),
            domain: nil,
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com"))
        let options = engine.find(forURL: url, sourceApp: ("Discord", "com.discord"))

        XCTAssertEqual(options.browser, "com.apple.Safari")
    }

    // MARK: - Source Matching

    func testMatchesSourceApp() throws {
        let rule = Rule(
            id: "slack-rule",
            priority: 100,
            source: SourceMatch(name: "Slack"),
            domain: nil,
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com"))
        let options = engine.find(forURL: url, sourceApp: ("Slack", "com.tinyspeck.slackmacgap"))

        XCTAssertEqual(options.browser, "com.google.Chrome")
    }

    func testSourceRuleRequiresSourceApp() throws {
        let rule = Rule(
            id: "slack-rule",
            priority: 100,
            source: SourceMatch(name: "Slack"),
            domain: nil,
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertEqual(options.browser, "com.apple.Safari")
    }

    // MARK: - Domain Matching

    func testMatchesDomain() throws {
        let rule = Rule(
            id: "github-rule",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "github.com"),
            browser: "org.mozilla.firefox"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com/user/repo"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertEqual(options.browser, "org.mozilla.firefox")
    }

    // MARK: - Combined Matching

    func testMatchesSourceAndDomain() throws {
        let rule = Rule(
            id: "slack-github",
            priority: 100,
            source: SourceMatch(name: "Slack"),
            domain: DomainMatch(exact: "github.com"),
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com/user/repo"))
        let options = engine.find(forURL: url, sourceApp: ("Slack", "com.tinyspeck.slackmacgap"))

        XCTAssertEqual(options.browser, "com.google.Chrome")
    }

    func testSourceAndDomainBothRequired() throws {
        let rule = Rule(
            id: "slack-github",
            priority: 100,
            source: SourceMatch(name: "Slack"),
            domain: DomainMatch(exact: "github.com"),
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://gitlab.com/user/repo"))
        let options = engine.find(forURL: url, sourceApp: ("Slack", "com.tinyspeck.slackmacgap"))

        XCTAssertEqual(options.browser, "com.apple.Safari")
    }

    // MARK: - Priority

    func testHigherPriorityWins() throws {
        let lowPriority = Rule(
            id: "low-priority",
            priority: 10,
            source: nil,
            domain: DomainMatch(contains: "github"),
            browser: "org.mozilla.firefox"
        )
        let highPriority = Rule(
            id: "high-priority",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "github.com"),
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [lowPriority, highPriority])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com/user/repo"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertEqual(options.browser, "com.google.Chrome")
    }

    func testPrioritySortingIndependentOfOrder() throws {
        let lowPriority = Rule(
            id: "low-priority",
            priority: 10,
            source: nil,
            domain: DomainMatch(exact: "github.com"),
            browser: "org.mozilla.firefox"
        )
        let highPriority = Rule(
            id: "high-priority",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "github.com"),
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [lowPriority, highPriority])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com/user/repo"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertEqual(options.browser, "com.google.Chrome")
    }

    // MARK: - Launch Options

    func testPrivateModeFromRule() throws {
        let rule = Rule(
            id: "private-rule",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "private.com"),
            browser: "com.google.Chrome",
            private: true
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://private.com"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertTrue(options.private)
    }

    func testNewWindowFromRule() throws {
        let rule = Rule(
            id: "new-window-rule",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "popup.com"),
            browser: "com.google.Chrome",
            newWindow: true
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://popup.com"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertTrue(options.newWindow)
    }

    // MARK: - Edge Cases

    func testRuleWithNoMatchersSkipped() throws {
        let rule = Rule(
            id: "empty-rule",
            priority: 100,
            source: nil,
            domain: nil,
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertEqual(options.browser, "com.apple.Safari")
    }

    // MARK: - Graceful Fallback (Never Block User)

    func testInvalidRegexFallsBackToDefault() throws {
        let rule = Rule(
            id: "invalid-regex",
            priority: 100,
            source: nil,
            domain: DomainMatch(pattern: "[invalid(regex"),
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertEqual(options.browser, "com.apple.Safari")
    }

    func testInvalidSourcePatternFallsBackToDefault() throws {
        let rule = Rule(
            id: "invalid-source",
            priority: 100,
            source: SourceMatch(pattern: "[invalid(regex"),
            domain: nil,
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com"))
        let options = engine.find(forURL: url, sourceApp: ("Slack", "com.slack"))

        XCTAssertEqual(options.browser, "com.apple.Safari")
    }

    func testURLWithoutHostFallsBackToDefault() throws {
        let rule = Rule(
            id: "domain-rule",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "github.com"),
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "file:///path/to/file.html"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertEqual(options.browser, "com.apple.Safari")
    }

    func testEmptyDomainMatchFallsBackToDefault() throws {
        let rule = Rule(
            id: "empty-domain",
            priority: 100,
            source: nil,
            domain: DomainMatch(),
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertEqual(options.browser, "com.apple.Safari")
    }

    func testEmptySourceMatchFallsBackToDefault() throws {
        let rule = Rule(
            id: "empty-source",
            priority: 100,
            source: SourceMatch(),
            domain: nil,
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com"))
        let options = engine.find(forURL: url, sourceApp: ("Slack", "com.slack"))

        XCTAssertEqual(options.browser, "com.apple.Safari")
    }

    func testValidRuleStillMatchesAfterInvalidRule() throws {
        let invalidRule = Rule(
            id: "invalid",
            priority: 200,
            source: nil,
            domain: DomainMatch(pattern: "[invalid"),
            browser: "org.mozilla.firefox"
        )
        let validRule = Rule(
            id: "valid",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "github.com"),
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [invalidRule, validRule])
        let engine = RuleEngine(config: config)

        let url = try XCTUnwrap(URL(string: "https://github.com"))
        let options = engine.find(forURL: url, sourceApp: nil)

        XCTAssertEqual(options.browser, "com.google.Chrome")
    }

    // MARK: - Profiles

    func testRuleProfileIsPassedThrough() throws {
        let rule = Rule(
            id: "profile-rule",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "github.com"),
            browser: "com.google.Chrome",
            profile: "Profile 1"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let options = try engine.find(forURL: XCTUnwrap(URL(string: "https://github.com")), sourceApp: nil)

        XCTAssertEqual(options.profile, "Profile 1")
    }

    func testRuleWithoutProfileLeavesProfileNil() throws {
        let rule = Rule(
            id: "no-profile",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "github.com"),
            browser: "com.google.Chrome"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])
        let engine = RuleEngine(config: config)

        let options = try engine.find(forURL: XCTUnwrap(URL(string: "https://github.com")), sourceApp: nil)

        XCTAssertNil(options.profile)
    }

    func testDefaultProfileUsedWhenNoRuleMatches() throws {
        let config = RoutingConfig(
            defaultBrowser: "com.google.Chrome",
            rules: [],
            defaultProfile: "Profile 2"
        )
        let engine = RuleEngine(config: config)

        let options = try engine.find(forURL: XCTUnwrap(URL(string: "https://github.com")), sourceApp: nil)

        XCTAssertEqual(options.browser, "com.google.Chrome")
        XCTAssertEqual(options.profile, "Profile 2")
    }

    func testDefaultProfileUsedWhenRuleDoesNotMatch() throws {
        let rule = Rule(
            id: "nomatch",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "gitlab.com"),
            browser: "com.google.Chrome",
            profile: "Rule Profile"
        )
        let config = RoutingConfig(
            defaultBrowser: "com.apple.Safari",
            rules: [rule],
            defaultProfile: "Default Profile"
        )
        let engine = RuleEngine(config: config)

        let options = try engine.find(forURL: XCTUnwrap(URL(string: "https://github.com")), sourceApp: nil)

        // The default browser is used, so the default profile applies.
        XCTAssertEqual(options.browser, "com.apple.Safari")
        XCTAssertEqual(options.profile, "Default Profile")
    }

    func testMatchingRuleProfileOverridesDefaultProfile() throws {
        let rule = Rule(
            id: "match",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "github.com"),
            browser: "com.google.Chrome",
            profile: "Rule Profile"
        )
        let config = RoutingConfig(
            defaultBrowser: "com.apple.Safari",
            rules: [rule],
            defaultProfile: "Default Profile"
        )
        let engine = RuleEngine(config: config)

        let options = try engine.find(forURL: XCTUnwrap(URL(string: "https://github.com")), sourceApp: nil)

        XCTAssertEqual(options.profile, "Rule Profile")
    }

    func testDefaultProfileIsNilWhenUnset() throws {
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [])
        let engine = RuleEngine(config: config)

        let options = try engine.find(forURL: XCTUnwrap(URL(string: "https://github.com")), sourceApp: nil)

        XCTAssertNil(options.profile)
    }
}
