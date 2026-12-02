@testable import BrowserClutch
import XCTest

final class RoutingConfigTests: XCTestCase {
    // MARK: - JSON Encoding

    func testEncodesConfigToJSON() throws {
        let rule = Rule(
            id: "test-rule",
            priority: 100,
            source: SourceMatch(name: "Slack"),
            domain: DomainMatch(exact: "github.com"),
            browser: "com.google.Chrome",
            private: true,
            newWindow: false
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))

        XCTAssertTrue(json.contains("\"defaultBrowser\""))
        XCTAssertTrue(json.contains("com.apple.Safari"))
        XCTAssertTrue(json.contains("\"rules\""))
        XCTAssertTrue(json.contains("test-rule"))
    }

    func testDecodesConfigFromJSON() throws {
        let json = """
        {
            "version": 1,
            "defaultBrowser": "com.apple.Safari",
            "rules": [
                {
                    "id": "test-rule",
                    "priority": 100,
                    "source": { "name": "Slack" },
                    "domain": { "exact": "github.com" },
                    "browser": "com.google.Chrome",
                    "private": true,
                    "new_window": false
                }
            ]
        }
        """

        let data = try XCTUnwrap(json.data(using: .utf8))
        let config = try JSONDecoder().decode(RoutingConfig.self, from: data)

        XCTAssertEqual(config.version, 1)
        XCTAssertEqual(config.defaultBrowser, "com.apple.Safari")
        XCTAssertEqual(config.rules.count, 1)
        XCTAssertEqual(config.rules[0].id, "test-rule")
        XCTAssertEqual(config.rules[0].priority, 100)
        XCTAssertEqual(config.rules[0].source?.name, "Slack")
        XCTAssertEqual(config.rules[0].domain?.exact, "github.com")
        XCTAssertEqual(config.rules[0].browser, "com.google.Chrome")
        XCTAssertEqual(config.rules[0].private, true)
        XCTAssertEqual(config.rules[0].newWindow, false)
    }

    func testDecodesConfigWithoutVersion() throws {
        let json = """
        {
            "defaultBrowser": "com.apple.Safari",
            "rules": []
        }
        """

        let data = try XCTUnwrap(json.data(using: .utf8))
        let config = try JSONDecoder().decode(RoutingConfig.self, from: data)

        XCTAssertEqual(config.version, 1)
    }

    func testDecodesMinimalRule() throws {
        let json = """
        {
            "version": 1,
            "defaultBrowser": "com.apple.Safari",
            "rules": [
                {
                    "id": "minimal",
                    "priority": 50,
                    "browser": "com.google.Chrome"
                }
            ]
        }
        """

        let data = try XCTUnwrap(json.data(using: .utf8))
        let config = try JSONDecoder().decode(RoutingConfig.self, from: data)

        XCTAssertNil(config.rules[0].source)
        XCTAssertNil(config.rules[0].domain)
        XCTAssertNil(config.rules[0].private)
        XCTAssertNil(config.rules[0].newWindow)
    }

    // MARK: - Round Trip

    func testRoundTripEncoding() throws {
        let rule = Rule(
            id: "roundtrip-rule",
            priority: 75,
            source: SourceMatch(bundleId: "com.tinyspeck.slackmacgap"),
            domain: DomainMatch(pattern: "*.github.com"),
            browser: "org.mozilla.firefox",
            private: false,
            newWindow: true
        )
        let original = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [rule])

        let encoder = JSONEncoder()
        let data = try encoder.encode(original)
        let decoded = try JSONDecoder().decode(RoutingConfig.self, from: data)

        XCTAssertEqual(decoded.version, original.version)
        XCTAssertEqual(decoded.defaultBrowser, original.defaultBrowser)
        XCTAssertEqual(decoded.rules.count, original.rules.count)
        XCTAssertEqual(decoded.rules[0].id, original.rules[0].id)
        XCTAssertEqual(decoded.rules[0].source?.bundleId, original.rules[0].source?.bundleId)
        XCTAssertEqual(decoded.rules[0].domain?.pattern, original.rules[0].domain?.pattern)
    }

    // MARK: - LaunchOptions

    func testLaunchOptionsFromRule() {
        let rule = Rule(
            id: "test",
            priority: 100,
            source: nil,
            domain: nil,
            browser: "com.google.Chrome",
            private: true,
            newWindow: true
        )

        let options = LaunchOptions.from(rule: rule)

        XCTAssertEqual(options.browser, "com.google.Chrome")
        XCTAssertTrue(options.private)
        XCTAssertTrue(options.newWindow)
    }

    func testLaunchOptionsDefaultsNilToFalse() {
        let rule = Rule(
            id: "test",
            priority: 100,
            source: nil,
            domain: nil,
            browser: "com.google.Chrome"
        )

        let options = LaunchOptions.from(rule: rule)

        XCTAssertFalse(options.private)
        XCTAssertFalse(options.newWindow)
    }

    func testLaunchOptionsDefault() {
        let options = LaunchOptions.default(browser: "com.apple.Safari")

        XCTAssertEqual(options.browser, "com.apple.Safari")
        XCTAssertNil(options.profile)
        XCTAssertFalse(options.private)
        XCTAssertFalse(options.newWindow)
    }

    // MARK: - Version 2 / Profiles

    func testDecodesVersionTwoWithProfiles() throws {
        let json = """
        {
            "version": 2,
            "defaultBrowser": "com.google.Chrome.beta",
            "defaultProfile": "Profile 1",
            "rules": [
                {
                    "id": "rule-1",
                    "priority": 10,
                    "domain": { "pattern": "*.work.example" },
                    "browser": "com.google.Chrome.beta",
                    "profile": "Profile 1",
                    "private": false,
                    "new_window": true
                }
            ]
        }
        """

        let config = try JSONDecoder().decode(RoutingConfig.self, from: Data(json.utf8))

        XCTAssertEqual(config.version, 2)
        XCTAssertEqual(config.defaultProfile, "Profile 1")
        XCTAssertEqual(config.rules.first?.profile, "Profile 1")
    }

    func testVersionTwoIsCurrentVersion() {
        XCTAssertEqual(RoutingConfig.currentVersion, 2)
        XCTAssertEqual(RoutingConfig.supportedVersion, 2)
    }

    func testEncodesVersionTwoByDefault() throws {
        let config = RoutingConfig(defaultBrowser: "com.google.Chrome", rules: [])
        let data = try JSONEncoder().encode(config)
        let object = try JSONSerialization.jsonObject(with: data) as? [String: Any]

        XCTAssertEqual(object?["version"] as? Int, 2)
    }

    func testMissingProfileFieldsDecodeToNil() throws {
        let json = """
        {
            "version": 2,
            "defaultBrowser": "com.apple.Safari",
            "rules": [
                { "id": "r", "priority": 1, "browser": "com.apple.Safari" }
            ]
        }
        """

        let config = try JSONDecoder().decode(RoutingConfig.self, from: Data(json.utf8))

        XCTAssertNil(config.defaultProfile)
        XCTAssertNil(config.rules.first?.profile)
        XCTAssertNil(config.hiddenBrowsers)
    }

    func testRoundTripPreservesProfile() throws {
        let rule = Rule(
            id: "profile-rule",
            priority: 5,
            source: nil,
            domain: DomainMatch(exact: "github.com"),
            browser: "org.mozilla.firefox",
            profile: "work"
        )
        let original = RoutingConfig(
            defaultBrowser: "com.google.Chrome",
            rules: [rule],
            defaultProfile: "Profile 2",
            hiddenBrowsers: ["ai.perplexity.comet"]
        )

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(RoutingConfig.self, from: data)

        XCTAssertEqual(decoded.defaultProfile, "Profile 2")
        XCTAssertEqual(decoded.rules.first?.profile, "work")
        XCTAssertEqual(decoded.hiddenBrowsers, ["ai.perplexity.comet"])
        XCTAssertEqual(decoded.hiddenBrowserIds, ["ai.perplexity.comet"])
    }

    func testHiddenBrowserIdsDefaultsToEmpty() {
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [])
        XCTAssertTrue(config.hiddenBrowserIds.isEmpty)
    }

    func testUnknownVersionIsRecognisedAsUnsupported() throws {
        let json = #"{ "version": 99, "defaultBrowser": "x", "rules": [] }"#
        let config = try JSONDecoder().decode(RoutingConfig.self, from: Data(json.utf8))

        XCTAssertEqual(config.version, 99)
        XCTAssertFalse(config.isSupportedVersion)
    }

    func testLaunchOptionsFromRuleCarriesProfile() {
        let rule = Rule(
            id: "r",
            priority: 1,
            source: nil,
            domain: nil,
            browser: "com.google.Chrome",
            profile: "Profile 3"
        )

        XCTAssertEqual(LaunchOptions.from(rule: rule).profile, "Profile 3")
    }

    func testLaunchOptionsFromRuleWithoutProfileIsNil() {
        let rule = Rule(id: "r", priority: 1, source: nil, domain: nil, browser: "com.google.Chrome")
        XCTAssertNil(LaunchOptions.from(rule: rule).profile)
    }

    func testLaunchOptionsDefaultCarriesProfile() {
        let options = LaunchOptions.default(browser: "com.google.Chrome", profile: "Profile 1")

        XCTAssertEqual(options.browser, "com.google.Chrome")
        XCTAssertEqual(options.profile, "Profile 1")
    }

    // MARK: - Rule identity and matchers

    func testRulePreservesAllSourceMatchFields() throws {
        let json = """
        {
            "id": "r",
            "priority": 1,
            "browser": "com.google.Chrome",
            "source": { "name": "Slack", "bundle_id": "com.tinyspeck.slackmacgap", "pattern": "^Slack" }
        }
        """

        let rule = try JSONDecoder().decode(Rule.self, from: Data(json.utf8))

        XCTAssertEqual(rule.source?.name, "Slack")
        XCTAssertEqual(rule.source?.bundleId, "com.tinyspeck.slackmacgap")
        XCTAssertEqual(rule.source?.pattern, "^Slack")
    }

    func testRulePreservesExactAndContainsDomainMatchers() throws {
        let exactJSON = """
        { "id": "r", "priority": 1, "browser": "b", "domain": { "exact": "github.com" } }
        """
        let containsJSON = """
        { "id": "r", "priority": 1, "browser": "b", "domain": { "contains": "github" } }
        """

        let exact = try JSONDecoder().decode(Rule.self, from: Data(exactJSON.utf8))
        let contains = try JSONDecoder().decode(Rule.self, from: Data(containsJSON.utf8))

        XCTAssertEqual(exact.domain?.exact, "github.com")
        XCTAssertNil(exact.domain?.pattern)
        XCTAssertEqual(contains.domain?.contains, "github")
        XCTAssertNil(contains.domain?.pattern)
    }

    func testRuleDecodesWithoutAnyOptionalKeys() throws {
        // A minimal rule shape: only the always-present fields.
        let json = #"{ "id": "r", "priority": 1, "browser": "com.google.Chrome" }"#

        let rule = try JSONDecoder().decode(Rule.self, from: Data(json.utf8))

        XCTAssertNil(rule.source)
        XCTAssertNil(rule.domain)
        XCTAssertNil(rule.profile)
        XCTAssertNil(rule.private)
        XCTAssertNil(rule.newWindow)
    }

    func testRuleDecodesWithSourceButNoDomainKey() throws {
        // `source` present, `domain` key absent entirely.
        let json = """
        { "id": "r", "priority": 1, "browser": "b", "source": { "name": "Slack" } }
        """

        let rule = try JSONDecoder().decode(Rule.self, from: Data(json.utf8))

        XCTAssertEqual(rule.source?.name, "Slack")
        XCTAssertNil(rule.domain)
    }

    func testConfigDecodesWithoutRulesKey() throws {
        let json = #"{ "version": 2, "defaultBrowser": "com.apple.Safari" }"#

        let config = try JSONDecoder().decode(RoutingConfig.self, from: Data(json.utf8))

        XCTAssertTrue(config.rules.isEmpty)
    }
}
