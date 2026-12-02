import Foundation

struct RoutingConfig: Codable {
    static let currentVersion = 2

    /// The newest version this build knows how to read. Anything above it is
    /// treated as "written by a newer build" and never overwritten.
    static let supportedVersion = 2

    let version: Int
    let defaultBrowser: String
    /// Profile for `defaultBrowser`; `nil` means the browser's default profile.
    let defaultProfile: String?
    let rules: [Rule]
    /// Bundle ids the user asked to hide from the browser list.
    let hiddenBrowsers: [String]?

    init(
        defaultBrowser: String,
        rules: [Rule],
        defaultProfile: String? = nil,
        hiddenBrowsers: [String]? = nil
    ) {
        version = Self.currentVersion
        self.defaultBrowser = defaultBrowser
        self.defaultProfile = defaultProfile
        self.rules = rules
        self.hiddenBrowsers = hiddenBrowsers
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        // Default to version 1 for configs without version field
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        defaultBrowser = try container.decode(String.self, forKey: .defaultBrowser)
        defaultProfile = try container.decodeIfPresent(String.self, forKey: .defaultProfile)
        rules = try container.decodeIfPresent([Rule].self, forKey: .rules) ?? []
        hiddenBrowsers = try container.decodeIfPresent([String].self, forKey: .hiddenBrowsers)
    }

    var hiddenBrowserIds: Set<String> {
        Set(hiddenBrowsers ?? [])
    }

    /// Versions this build can read. Bug B13: the decoded value used to be
    /// ignored entirely.
    var isSupportedVersion: Bool {
        version >= 1 && version <= Self.supportedVersion
    }
}

struct Rule: Codable {
    let id: String
    let priority: Int
    let source: SourceMatch?
    let domain: DomainMatch?
    let browser: String
    /// Profile id, or `nil` for the browser's default profile.
    let profile: String?
    let `private`: Bool?
    let newWindow: Bool?

    enum CodingKeys: String, CodingKey {
        case id, priority, source, domain, browser, profile
        case `private`
        case newWindow = "new_window"
    }

    init(
        id: String,
        priority: Int,
        source: SourceMatch?,
        domain: DomainMatch?,
        browser: String,
        profile: String? = nil,
        private: Bool? = nil,
        newWindow: Bool? = nil
    ) {
        self.id = id
        self.priority = priority
        self.source = source
        self.domain = domain
        self.browser = browser
        self.profile = profile
        self.private = `private`
        self.newWindow = newWindow
    }

    /// `source`, `domain` and the new optional fields may all be absent. The
    /// synthesized decoder would reject a rule that omits either matcher, so
    /// every optional key is decoded with `decodeIfPresent`.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        priority = try container.decode(Int.self, forKey: .priority)
        source = try container.decodeIfPresent(SourceMatch.self, forKey: .source)
        domain = try container.decodeIfPresent(DomainMatch.self, forKey: .domain)
        browser = try container.decode(String.self, forKey: .browser)
        profile = try container.decodeIfPresent(String.self, forKey: .profile)
        self.private = try container.decodeIfPresent(Bool.self, forKey: .private)
        newWindow = try container.decodeIfPresent(Bool.self, forKey: .newWindow)
    }
}

struct LaunchOptions {
    let browser: String
    let profile: String?
    let `private`: Bool
    let newWindow: Bool

    static func from(rule: Rule) -> LaunchOptions {
        LaunchOptions(
            browser: rule.browser,
            profile: rule.profile,
            private: rule.private ?? false,
            newWindow: rule.newWindow ?? false
        )
    }

    /// Default-browser options. The configured `defaultProfile` only applies
    /// when the rule set produced no match, so it is passed in here.
    static func `default`(browser: String, profile: String? = nil) -> LaunchOptions {
        LaunchOptions(browser: browser, profile: profile, private: false, newWindow: false)
    }
}

struct SourceMatch: Codable, Equatable {
    let name: String?
    let bundleId: String?
    let pattern: String?

    enum CodingKeys: String, CodingKey {
        case name
        case bundleId = "bundle_id"
        case pattern
    }

    init(name: String? = nil, bundleId: String? = nil, pattern: String? = nil) {
        self.name = name
        self.bundleId = bundleId
        self.pattern = pattern
    }

    /// Any subset of the matchers may be present; the synthesized decoder would
    /// reject a `source` object that omits one of them.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decodeIfPresent(String.self, forKey: .name)
        bundleId = try container.decodeIfPresent(String.self, forKey: .bundleId)
        pattern = try container.decodeIfPresent(String.self, forKey: .pattern)
    }

    func matches(appName: String, bundleId appBundleId: String) -> Bool {
        if let name = name, name == appName {
            return true
        }
        if let bundleId = bundleId, bundleId == appBundleId {
            return true
        }
        if let pattern = pattern {
            return matchesPattern(pattern, against: appName)
        }
        return false
    }

    private func matchesPattern(_ pattern: String, against text: String) -> Bool {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return false
        }
        let range = NSRange(text.startIndex ..< text.endIndex, in: text)
        return regex.firstMatch(in: text, options: [], range: range) != nil
    }
}

struct DomainMatch: Codable, Equatable {
    let exact: String?
    let pattern: String?
    let contains: String?

    init(exact: String? = nil, pattern: String? = nil, contains: String? = nil) {
        self.exact = exact
        self.pattern = pattern
        self.contains = contains
    }

    /// Any subset of the matchers may be present; see `SourceMatch.init(from:)`.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        exact = try container.decodeIfPresent(String.self, forKey: .exact)
        pattern = try container.decodeIfPresent(String.self, forKey: .pattern)
        contains = try container.decodeIfPresent(String.self, forKey: .contains)
    }

    func matches(url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }

        if let exact = exact {
            return exact.lowercased() == host
        }

        if let pattern = pattern {
            return matchesWildcard(pattern.lowercased(), against: host)
        }

        if let contains = contains {
            return host.contains(contains.lowercased())
        }

        return false
    }

    private func matchesWildcard(_ pattern: String, against host: String) -> Bool {
        let regexPattern: String
        if pattern.hasPrefix("^") {
            regexPattern = pattern
        } else {
            regexPattern = "^" + pattern
                .replacingOccurrences(of: ".", with: "\\.")
                .replacingOccurrences(of: "*", with: ".*") + "$"
        }

        guard let regex = try? NSRegularExpression(pattern: regexPattern, options: []) else {
            return false
        }
        let range = NSRange(host.startIndex ..< host.endIndex, in: host)
        return regex.firstMatch(in: host, options: [], range: range) != nil
    }
}

/// Editable rule row model.
///
/// Bug B2: `domain` and `source` are kept whole instead of being flattened to
/// `domain.pattern ?? domain.contains` and `source.name`, which used to throw
/// away `exact`/`bundleId`/`pattern` and rewrite `contains` as a glob.
struct RuleItem: Identifiable, Equatable {
    /// Bug: the id used to be a fresh `UUID()` on every reload, which made the
    /// pickers jump between rows.
    var id: String
    var appName: String?
    var source: SourceMatch?
    var domain: DomainMatch?
    var browser: String
    var profile: String?
    var isPrivate: Bool = false
    var newWindow: Bool = false

    init(
        id: String = UUID().uuidString,
        appName: String? = nil,
        source: SourceMatch? = nil,
        domain: DomainMatch? = nil,
        browser: String,
        profile: String? = nil,
        isPrivate: Bool = false,
        newWindow: Bool = false
    ) {
        self.id = id
        self.appName = appName
        self.source = source
        self.domain = domain
        self.browser = browser
        self.profile = profile
        self.isPrivate = isPrivate
        self.newWindow = newWindow
    }

    /// The free-text domain box. Empty means "no domain matcher".
    var urlPattern: String {
        get { domain?.pattern ?? domain?.exact ?? domain?.contains ?? "" }
        set {
            let text = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                domain = nil
                return
            }
            // Keep an existing matcher kind so saving does not silently rewrite
            // an `exact` or `contains` rule into a glob pattern.
            switch domain {
            case let .some(existing) where existing.exact != nil:
                domain = DomainMatch(exact: text)
            case let .some(existing) where existing.contains != nil:
                domain = DomainMatch(contains: text)
            default:
                domain = DomainMatch(pattern: text)
            }
        }
    }

    /// A rule needs at least one matcher. A `source` with any of
    /// `bundle_id`/`pattern`/`name`, a picked app name, or a domain all count.
    var hasMatcher: Bool {
        if let source, source.name != nil || source.bundleId != nil || source.pattern != nil {
            return true
        }
        if let appName, !appName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return domain != nil
    }

    /// The `source` matcher to persist, deriving one from the app picker when
    /// the rule has no explicit `source` object.
    var effectiveSource: SourceMatch? {
        if let source, source.name != nil || source.bundleId != nil || source.pattern != nil {
            return source
        }
        guard let appName, !appName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return SourceMatch(name: appName)
    }
}
