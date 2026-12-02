@testable import BrowserClutch
import XCTest

/// Priority ties used to be resolved by an unstable sort (bug B5); the order in
/// the config file is now the secondary key.
final class RuleEngineOrderingTests: XCTestCase {
    func testEqualPriorityRulesKeepConfigOrder() throws {
        // Both rules match; without a stable secondary key the winner would be
        // implementation-defined.
        let first = Rule(
            id: "first",
            priority: 100,
            source: nil,
            domain: DomainMatch(contains: "github"),
            browser: "com.google.Chrome"
        )
        let second = Rule(
            id: "second",
            priority: 100,
            source: nil,
            domain: DomainMatch(exact: "github.com"),
            browser: "org.mozilla.firefox"
        )
        let config = RoutingConfig(defaultBrowser: "com.apple.Safari", rules: [first, second])
        let engine = RuleEngine(config: config)

        let options = try engine.find(forURL: XCTUnwrap(URL(string: "https://github.com")), sourceApp: nil)

        XCTAssertEqual(options.browser, "com.google.Chrome")
    }

    func testEqualPriorityOrderIsIndependentOfSortInputOrder() throws {
        let first = Rule(
            id: "first",
            priority: 5,
            source: nil,
            domain: DomainMatch(exact: "a.com"),
            browser: "browser-a"
        )
        let second = Rule(
            id: "second",
            priority: 5,
            source: nil,
            domain: DomainMatch(exact: "a.com"),
            browser: "browser-b"
        )
        let third = Rule(
            id: "third",
            priority: 5,
            source: nil,
            domain: DomainMatch(exact: "a.com"),
            browser: "browser-c"
        )

        for ordering in [[first, second, third], [third, second, first], [second, third, first]] {
            let engine = RuleEngine(config: RoutingConfig(defaultBrowser: "x", rules: ordering))
            let options = try engine.find(forURL: XCTUnwrap(URL(string: "https://a.com")), sourceApp: nil)
            XCTAssertEqual(options.browser, ordering[0].browser, "Order \(ordering.map(\.id)) was not stable")
        }
    }

    func testPriorityStillBeatsConfigOrder() throws {
        let lowFirst = Rule(
            id: "low-first",
            priority: 1,
            source: nil,
            domain: DomainMatch(exact: "a.com"),
            browser: "low"
        )
        let highSecond = Rule(
            id: "high-second",
            priority: 9,
            source: nil,
            domain: DomainMatch(exact: "a.com"),
            browser: "high"
        )
        let config = RoutingConfig(defaultBrowser: "x", rules: [lowFirst, highSecond])
        let engine = RuleEngine(config: config)

        let options = try engine.find(forURL: XCTUnwrap(URL(string: "https://a.com")), sourceApp: nil)

        XCTAssertEqual(options.browser, "high")
    }
}
