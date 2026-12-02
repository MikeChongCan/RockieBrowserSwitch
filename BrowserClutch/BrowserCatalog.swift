import Foundation

/// Which browser engine a discovered app is based on.
///
/// The family decides how launch arguments are built and whether profiles are
/// supported at all. See `LaunchArgumentBuilder` and `ProfileDiscovery`.
enum BrowserFamily: String {
    case chromium
    case gecko
    case webkitSafari
    case webkitOther

    /// Chromium and Firefox variants expose their profiles through a data
    /// directory or an INI file; WebKit browsers do not.
    var supportsProfiles: Bool {
        self == .chromium || self == .gecko
    }

    var displayName: String {
        switch self {
        case .chromium: return "Chromium"
        case .gecko: return "Gecko"
        case .webkitSafari: return "Safari"
        case .webkitOther: return "WebKit"
        }
    }
}

/// Curated metadata for a browser that the Info.plist heuristics cannot
/// describe well enough on their own.
///
/// Catalog entries only *supplement* metadata: an entry never makes an app a
/// browser by itself, except that apps which already qualify as browsers are
/// always kept. Entries that name a `family` also always qualify, because the
/// curated list is a stronger signal than a thin `Info.plist`.
struct BrowserCatalogEntry {
    let bundleIdPrefix: String
    let displayName: String
    let family: BrowserFamily
    let privateFlag: String?
    let newWindowFlag: String?
    let profileDataDir: String?
    let excluded: Bool

    init(
        bundleIdPrefix: String,
        displayName: String,
        family: BrowserFamily,
        privateFlag: String? = nil,
        newWindowFlag: String? = nil,
        profileDataDir: String? = nil,
        excluded: Bool = false
    ) {
        self.bundleIdPrefix = bundleIdPrefix
        self.displayName = displayName
        self.family = family
        self.privateFlag = privateFlag
        self.newWindowFlag = newWindowFlag
        self.profileDataDir = profileDataDir
        self.excluded = excluded
    }
}

/// The curated browser table and the hard exclusion list.
enum BrowserCatalog {
    /// Apps that handle `https` but are not browsers. Checked before anything
    /// else, so a meeting or chat app can never reach the user's browser list.
    static let excludedBundleIds: Set<String> = [
        "us.zoom.xos",
        "com.microsoft.teams",
        "com.microsoft.teams2",
        "com.tinyspeck.slackmacgap",
        "com.hnc.Discord",
        "com.apple.mail",
        "com.microsoft.Outlook",
        "com.readdle.smartemail-Mac"
    ]

    /// BrowserClutch itself. Bundle ids with this prefix would route a URL back
    /// into this app and loop forever (bug B1).
    static let selfBundleIdPrefix = "com.rockiestar.RockieBrowserSwitch"

    /// Prefixes should not match a *different* app that merely starts with the
    /// same characters, so matching is done on dot-aligned boundaries.
    static let entries: [BrowserCatalogEntry] = [
        // MARK: Chromium — Chrome channels

        BrowserCatalogEntry(
            bundleIdPrefix: "com.google.Chrome.beta",
            displayName: "Chrome Beta",
            family: .chromium,
            privateFlag: "--incognito",
            newWindowFlag: "--new-window",
            profileDataDir: "Google/Chrome Beta"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "com.google.Chrome.dev",
            displayName: "Chrome Dev",
            family: .chromium,
            privateFlag: "--incognito",
            newWindowFlag: "--new-window",
            profileDataDir: "Google/Chrome Dev"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "com.google.Chrome.canary",
            displayName: "Chrome Canary",
            family: .chromium,
            privateFlag: "--incognito",
            newWindowFlag: "--new-window",
            profileDataDir: "Google/Chrome Canary"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "com.google.Chrome",
            displayName: "Chrome",
            family: .chromium,
            privateFlag: "--incognito",
            newWindowFlag: "--new-window",
            profileDataDir: "Google/Chrome"
        ),

        // MARK: Chromium — Edge channels

        BrowserCatalogEntry(
            bundleIdPrefix: "com.microsoft.edgemac.Beta",
            displayName: "Edge Beta",
            family: .chromium,
            privateFlag: "--inprivate",
            newWindowFlag: "--new-window",
            profileDataDir: "Microsoft Edge Beta"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "com.microsoft.edgemac.Dev",
            displayName: "Edge Dev",
            family: .chromium,
            privateFlag: "--inprivate",
            newWindowFlag: "--new-window",
            profileDataDir: "Microsoft Edge Dev"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "com.microsoft.edgemac.Canary",
            displayName: "Edge Canary",
            family: .chromium,
            privateFlag: "--inprivate",
            newWindowFlag: "--new-window",
            profileDataDir: "Microsoft Edge Canary"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "com.microsoft.edgemac",
            displayName: "Edge",
            family: .chromium,
            privateFlag: "--inprivate",
            newWindowFlag: "--new-window",
            profileDataDir: "Microsoft Edge"
        ),

        // MARK: Chromium — Brave channels

        BrowserCatalogEntry(
            bundleIdPrefix: "com.brave.Browser.beta",
            displayName: "Brave Beta",
            family: .chromium,
            privateFlag: "--incognito",
            newWindowFlag: "--new-window",
            profileDataDir: "BraveSoftware/Brave-Browser-Beta"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "com.brave.Browser.nightly",
            displayName: "Brave Nightly",
            family: .chromium,
            privateFlag: "--incognito",
            newWindowFlag: "--new-window",
            profileDataDir: "BraveSoftware/Brave-Browser-Nightly"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "com.brave.Browser",
            displayName: "Brave",
            family: .chromium,
            privateFlag: "--incognito",
            newWindowFlag: "--new-window",
            profileDataDir: "BraveSoftware/Brave-Browser"
        ),

        // MARK: Chromium — others

        BrowserCatalogEntry(
            bundleIdPrefix: "com.vivaldi.Vivaldi",
            displayName: "Vivaldi",
            family: .chromium,
            privateFlag: "--incognito",
            newWindowFlag: "--new-window",
            profileDataDir: "Vivaldi"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "com.operasoftware.Opera",
            displayName: "Opera",
            family: .chromium,
            privateFlag: "--private",
            newWindowFlag: "--new-window",
            profileDataDir: nil
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "org.chromium.Chromium",
            displayName: "Chromium",
            family: .chromium,
            privateFlag: "--incognito",
            newWindowFlag: "--new-window",
            profileDataDir: "Chromium"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "company.thebrowser.Browser",
            displayName: "Arc",
            family: .chromium,
            privateFlag: nil,
            newWindowFlag: nil,
            profileDataDir: nil
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "ai.perplexity.comet",
            displayName: "Comet",
            family: .chromium,
            privateFlag: "--incognito",
            newWindowFlag: "--new-window",
            profileDataDir: "Comet"
        ),

        // MARK: Gecko

        BrowserCatalogEntry(
            bundleIdPrefix: "org.mozilla.firefoxdeveloperedition",
            displayName: "Firefox Developer Edition",
            family: .gecko,
            privateFlag: "-private-window",
            newWindowFlag: "-new-window",
            profileDataDir: "Firefox"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "org.mozilla.nightly",
            displayName: "Firefox Nightly",
            family: .gecko,
            privateFlag: "-private-window",
            newWindowFlag: "-new-window",
            profileDataDir: "Firefox"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "org.mozilla.firefox",
            displayName: "Firefox",
            family: .gecko,
            privateFlag: "-private-window",
            newWindowFlag: "-new-window",
            profileDataDir: "Firefox"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "app.zen-browser.zen",
            displayName: "Zen",
            family: .gecko,
            privateFlag: "-private-window",
            newWindowFlag: "-new-window",
            profileDataDir: "zen"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "one.ablaze.floorp",
            displayName: "Floorp",
            family: .gecko,
            privateFlag: "-private-window",
            newWindowFlag: "-new-window",
            profileDataDir: "Floorp"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "io.gitlab.librewolf-community",
            displayName: "LibreWolf",
            family: .gecko,
            privateFlag: "-private-window",
            newWindowFlag: "-new-window",
            profileDataDir: "librewolf"
        ),
        BrowserCatalogEntry(
            bundleIdPrefix: "net.waterfox.waterfox",
            displayName: "Waterfox",
            family: .gecko,
            privateFlag: "-private-window",
            newWindowFlag: "-new-window",
            profileDataDir: "Waterfox"
        ),

        // MARK: WebKit

        BrowserCatalogEntry(
            bundleIdPrefix: "com.apple.Safari",
            displayName: "Safari",
            family: .webkitSafari,
            privateFlag: nil,
            newWindowFlag: nil,
            profileDataDir: nil
        )
    ]

    /// The longest prefix wins, so `com.google.Chrome.beta` beats
    /// `com.google.Chrome`.
    static func entry(forBundleId bundleId: String) -> BrowserCatalogEntry? {
        entries
            .filter { matches(bundleId: bundleId, prefix: $0.bundleIdPrefix) }
            .max { $0.bundleIdPrefix.count < $1.bundleIdPrefix.count }
    }

    static func isExcluded(bundleId: String) -> Bool {
        if excludedBundleIds.contains(bundleId) {
            return true
        }
        return isSelf(bundleId: bundleId)
    }

    static func isSelf(bundleId: String) -> Bool {
        bundleId.hasPrefix(selfBundleIdPrefix)
    }

    /// A prefix matches either the whole bundle id or a dot-delimited component
    /// run, so `com.google.Chrome` does not match `com.google.Chromium`.
    private static func matches(bundleId: String, prefix: String) -> Bool {
        guard bundleId.hasPrefix(prefix) else { return false }
        guard bundleId.count > prefix.count else { return true }
        let boundary = bundleId.index(bundleId.startIndex, offsetBy: prefix.count)
        return bundleId[boundary] == "."
    }
}

/// Metadata read from an app bundle's `Contents/Info.plist`.
struct AppMetadata {
    let bundleId: String
    let displayName: String
    let urlSchemes: Set<String>
    let documentTypes: [String]
    let category: String?

    init(
        bundleId: String,
        displayName: String,
        urlSchemes: Set<String> = [],
        documentTypes: [String] = [],
        category: String? = nil
    ) {
        self.bundleId = bundleId
        self.displayName = displayName
        self.urlSchemes = urlSchemes
        self.documentTypes = documentTypes
        self.category = category
    }

    var handlesHTTPAndHTTPS: Bool {
        urlSchemes.contains("http") && urlSchemes.contains("https")
    }

    var handlesWebDocuments: Bool {
        documentTypes.contains("public.html") || documentTypes.contains("public.xhtml")
    }
}
