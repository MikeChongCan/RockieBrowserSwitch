import Foundation

final class RuleEngine {
    private let config: RoutingConfig
    private let rules: [Rule]
    private let log = Logger.shared

    init(config: RoutingConfig) {
        self.config = config
        // Bug B5: `sorted(by:)` alone is not stable, so rules sharing a
        // priority could be evaluated in an arbitrary order. The index in the
        // config file is the secondary key.
        rules = config.rules.enumerated()
            .sorted { lhs, rhs in
                if lhs.element.priority != rhs.element.priority {
                    return lhs.element.priority > rhs.element.priority
                }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    func find(forURL url: URL, sourceApp: (name: String, bundleId: String)?) -> LaunchOptions {
        for rule in rules where matches(rule: rule, url: url, sourceApp: sourceApp) {
            log.debug("Rule '\(rule.id)' matched")
            return LaunchOptions.from(rule: rule)
        }
        return LaunchOptions.default(browser: config.defaultBrowser, profile: config.defaultProfile)
    }

    private func matches(rule: Rule, url: URL, sourceApp: (name: String, bundleId: String)?) -> Bool {
        guard rule.source != nil || rule.domain != nil else { return false }
        if rule.source != nil && sourceApp == nil {
            return false
        }

        if let sourceMatch = rule.source, let sourceApp = sourceApp {
            if !sourceMatch.matches(appName: sourceApp.name, bundleId: sourceApp.bundleId) {
                return false
            }
        }

        if let domainMatch = rule.domain {
            if !domainMatch.matches(url: url) {
                return false
            }
        }

        return true
    }
}
