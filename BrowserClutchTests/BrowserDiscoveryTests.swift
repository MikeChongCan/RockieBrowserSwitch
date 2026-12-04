@testable import BrowserClutch
import XCTest

final class BrowserDiscoveryTests: XCTestCase {
    // MARK: - Fixtures

    private struct StubMetadataProvider: BrowserMetadataProviding {
        var metadataByPath: [String: AppMetadata]
        var existingPaths: Set<String>

        func metadata(atAppURL appURL: URL) -> AppMetadata? {
            metadataByPath[appURL.path]
        }

        func fileExists(at url: URL) -> Bool {
            existingPaths.contains(url.path)
        }
    }

    private func app(
        _ name: String,
        bundleId: String,
        schemes: Set<String> = ["http", "https"],
        documentTypes: [String] = []
    ) -> (URL, AppMetadata) {
        let url = URL(fileURLWithPath: "/Applications/\(name).app")
        return (url, AppMetadata(
            bundleId: bundleId,
            displayName: name,
            urlSchemes: schemes,
            documentTypes: documentTypes
        ))
    }

    private func discover(
        _ entries: [(URL, AppMetadata)],
        existingPaths: Set<String> = [],
        selfBundleId: String? = "com.rockiestar.RockieBrowserSwitch"
    ) -> [BrowserDescriptor] {
        var metadata: [String: AppMetadata] = [:]
        var urls: [URL] = []
        for (url, meta) in entries {
            metadata[url.path] = meta
            urls.append(url)
        }
        return BrowserDiscovery.discover(
            candidateAppURLs: urls,
            metadataProvider: StubMetadataProvider(metadataByPath: metadata, existingPaths: existingPaths),
            selfBundleId: selfBundleId
        )
    }

    /// Single-app resolution used when a launch misses the cached scan.
    private func resolve(
        _ entry: (URL, AppMetadata),
        existingPaths: Set<String> = [],
        selfBundleId: String? = "com.rockiestar.RockieBrowserSwitch"
    ) -> BrowserDescriptor? {
        BrowserDiscovery.descriptor(
            for: entry.1,
            appURL: entry.0,
            metadataProvider: StubMetadataProvider(
                metadataByPath: [entry.0.path: entry.1],
                existingPaths: existingPaths
            ),
            selfBundleId: selfBundleId
        )
    }

    // MARK: - Self and exclusion

    func testExcludesBrowserClutchItself() {
        let selfApp = app("RockieBrowserSwitch", bundleId: "com.rockiestar.RockieBrowserSwitch")
        let chrome = app("Google Chrome", bundleId: "com.google.Chrome")

        let result = discover([selfApp, chrome])

        XCTAssertEqual(result.map(\.bundleId), ["com.google.Chrome"])
    }

    func testExcludesAnyBundleIdWithSelfPrefix() {
        let helper = app("RockieBrowserSwitch Helper", bundleId: "com.rockiestar.RockieBrowserSwitch.helper")
        let result = discover([helper])
        XCTAssertTrue(result.isEmpty)
    }

    func testExcludesMeetingAndChatApps() {
        let zoom = app("zoom.us", bundleId: "us.zoom.xos")
        let teams = app("Teams", bundleId: "com.microsoft.teams2")
        let slack = app("Slack", bundleId: "com.tinyspeck.slackmacgap")
        let discord = app("Discord", bundleId: "com.hnc.Discord")
        let mail = app("Mail", bundleId: "com.apple.mail")
        let outlook = app("Outlook", bundleId: "com.microsoft.Outlook")
        let readdle = app("Spark", bundleId: "com.readdle.smartemail-Mac")

        let result = discover([zoom, teams, slack, discord, mail, outlook, readdle])

        XCTAssertTrue(result.isEmpty, "Expected all excluded, got \(result.map(\.bundleId))")
    }

    func testExclusionWinsOverCatalogEntry() {
        // Exclusion is checked before the catalog.
        XCTAssertTrue(BrowserCatalog.isExcluded(bundleId: "us.zoom.xos"))
    }

    // MARK: - Qualification

    func testRequiresHTTPAndHTTPS() {
        let onlyHTTPS = app("Odd", bundleId: "com.example.odd", schemes: ["https"], documentTypes: ["public.html"])
        XCTAssertTrue(discover([onlyHTTPS]).isEmpty)
    }

    func testHTMLDocumentTypeQualifiesWithoutEngine() {
        let browser = app("Html", bundleId: "com.example.html", documentTypes: ["public.html"])
        XCTAssertEqual(discover([browser]).map(\.bundleId), ["com.example.html"])
    }

    func testXHTMLDocumentTypeQualifies() {
        let browser = app("Xhtml", bundleId: "com.example.xhtml", documentTypes: ["public.xhtml"])
        XCTAssertEqual(discover([browser]).map(\.bundleId), ["com.example.xhtml"])
    }

    func testKnownEngineQualifiesWithoutHTMLDocumentType() {
        let gecko = app("MysteryFox", bundleId: "com.example.mysteryfox")
        let appINI = "/Applications/MysteryFox.app/Contents/Resources/application.ini"

        let result = discover([gecko], existingPaths: [appINI])

        XCTAssertEqual(result.map(\.bundleId), ["com.example.mysteryfox"])
        XCTAssertEqual(result.first?.family, .gecko)
    }

    func testChromiumEngineDetection() {
        let chromium = app("MysteryChrome", bundleId: "com.example.mysterychrome")
        let framework = "/Applications/MysteryChrome.app/Contents/Frameworks/Chromium Framework.framework"

        let result = discover([chromium], existingPaths: [framework])

        XCTAssertEqual(result.first?.family, .chromium)
    }

    func testXULFrameworkDetection() {
        let gecko = app("Xul", bundleId: "com.example.xul")
        let framework = "/Applications/Xul.app/Contents/Frameworks/XUL.framework"

        let result = discover([gecko], existingPaths: [framework])

        XCTAssertEqual(result.first?.family, .gecko)
    }

    func testNonBrowserWithOnlyURLSchemesIsExcluded() {
        // https + http but no html document type and no known engine.
        let notABrowser = app("Meeting", bundleId: "com.example.meeting")
        XCTAssertTrue(discover([notABrowser]).isEmpty)
    }

    func testCatalogEntryAlwaysQualifiesEvenWithWeakMetadata() {
        // Opera has no profile dir; give it metadata that would fail rule 3.
        let opera = app("Opera", bundleId: "com.operasoftware.Opera", schemes: [], documentTypes: [])
        let result = discover([opera])

        XCTAssertEqual(result.map(\.bundleId), ["com.operasoftware.Opera"])
        XCTAssertEqual(result.first?.family, .chromium)
    }

    // MARK: - Catalog prefix matching

    func testCatalogLongestPrefixWins() {
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "com.google.Chrome.beta")?.displayName, "Chrome Beta")
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "com.google.Chrome")?.displayName, "Chrome")
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "com.google.Chrome.canary")?.displayName, "Chrome Canary")
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "com.google.Chrome.dev")?.displayName, "Chrome Dev")
    }

    func testChromiumCatalogPrefixIsNamespaced() {
        // The real bundle id is namespaced; a bare "Chromium" prefix would match
        // unrelated apps and would never match the real one.
        let entry = BrowserCatalog.entry(forBundleId: "org.chromium.Chromium")

        XCTAssertEqual(entry?.displayName, "Chromium")
        XCTAssertEqual(entry?.family, .chromium)
        XCTAssertEqual(entry?.profileDataDir, "Chromium")
    }

    func testBareChromiumBundleIdIsNotCatalogued() {
        XCTAssertNil(BrowserCatalog.entry(forBundleId: "Chromium"))
    }

    func testChromiumAppResolvesThroughEngineDetection() {
        // Without a catalog entry it is still a browser via the framework check.
        let chromium = app("Chromium", bundleId: "org.chromium.Chromium")
        let framework = "/Applications/Chromium.app/Contents/Frameworks/Chromium Framework.framework"

        let result = discover([chromium], existingPaths: [framework])

        XCTAssertEqual(result.map(\.bundleId), ["org.chromium.Chromium"])
        XCTAssertEqual(result.first?.family, .chromium)
        XCTAssertEqual(result.first?.profileDataDir, "Chromium")
    }

    func testCatalogPrefixRequiresDotBoundary() {
        // "com.google.Chrome" must not swallow an unrelated lookalike.
        XCTAssertNil(BrowserCatalog.entry(forBundleId: "com.google.ChromiumFake"))
    }

    func testCatalogChannelNamesAndDataDirs() {
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "com.microsoft.edgemac.Beta")?.displayName, "Edge Beta")
        XCTAssertEqual(
            BrowserCatalog.entry(forBundleId: "com.microsoft.edgemac.Beta")?.profileDataDir,
            "Microsoft Edge Beta"
        )
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "com.brave.Browser.nightly")?.displayName, "Brave Nightly")
        XCTAssertEqual(
            BrowserCatalog.entry(forBundleId: "com.brave.Browser.nightly")?.profileDataDir,
            "BraveSoftware/Brave-Browser-Nightly"
        )
    }

    func testOperaHasNoProfileDirectory() {
        XCTAssertNil(BrowserCatalog.entry(forBundleId: "com.operasoftware.Opera")?.profileDataDir)
    }

    func testArcHasNoFlagsAndNoProfileDirectory() {
        let entry = BrowserCatalog.entry(forBundleId: "company.thebrowser.Browser")
        XCTAssertEqual(entry?.family, .chromium)
        XCTAssertNil(entry?.privateFlag)
        XCTAssertNil(entry?.newWindowFlag)
        XCTAssertNil(entry?.profileDataDir)
    }

    func testCometFlagsFromCatalog() {
        let entry = BrowserCatalog.entry(forBundleId: "ai.perplexity.comet")
        XCTAssertEqual(entry?.family, .chromium)
        XCTAssertEqual(entry?.privateFlag, "--incognito")
        XCTAssertEqual(entry?.newWindowFlag, "--new-window")
        XCTAssertEqual(entry?.profileDataDir, "Comet")
    }

    func testSafariHasNoFlags() {
        let entry = BrowserCatalog.entry(forBundleId: "com.apple.Safari")
        XCTAssertEqual(entry?.family, .webkitSafari)
        XCTAssertNil(entry?.privateFlag)
        XCTAssertNil(entry?.newWindowFlag)
        XCTAssertNil(entry?.profileDataDir)
    }

    // MARK: - Gecko variants

    func testGeckoVariantsAreCatalogued() {
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "app.zen-browser.zen")?.family, .gecko)
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "one.ablaze.floorp")?.family, .gecko)
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "io.gitlab.librewolf-community")?.family, .gecko)
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "net.waterfox.waterfox")?.family, .gecko)
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "org.mozilla.firefoxdeveloperedition")?.displayName,
                       "Firefox Developer Edition")
        XCTAssertEqual(BrowserCatalog.entry(forBundleId: "org.mozilla.nightly")?.displayName, "Firefox Nightly")
    }

    // MARK: - Deduplication and ordering

    func testDuplicateBundleIdKeepsFirstOccurrence() {
        let global = app("Google Chrome", bundleId: "com.google.Chrome")
        let localURL = URL(fileURLWithPath: "/Users/x/Applications/Google Chrome.app")
        let local = (localURL, AppMetadata(bundleId: "com.google.Chrome", displayName: "Google Chrome"))

        let result = discover([global, local])

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result.first?.appURL.path, "/Applications/Google Chrome.app")
    }

    func testChannelsRemainSeparate() {
        let stable = app("Google Chrome", bundleId: "com.google.Chrome")
        let beta = app("Google Chrome Beta", bundleId: "com.google.Chrome.beta")

        let result = discover([stable, beta])

        XCTAssertEqual(Set(result.map(\.bundleId)), ["com.google.Chrome", "com.google.Chrome.beta"])
        XCTAssertEqual(result.first { $0.bundleId == "com.google.Chrome.beta" }?.displayName, "Chrome Beta")
    }

    func testDuplicateDisplayNamesGetPathSuffix() {
        let stableURL = URL(fileURLWithPath: "/Applications/Zen.app")
        let devURL = URL(fileURLWithPath: "/Applications/Zen Dev.app")
        let stable = (stableURL, AppMetadata(bundleId: "app.zen-browser.zen", displayName: "Zen"))
        let dev = (devURL, AppMetadata(bundleId: "app.zen-browser.zen.dev", displayName: "Zen"))

        let result = discover([stable, dev])

        XCTAssertEqual(result.count, 2)
        // "Zen" keeps the catalog name only when unique; duplicates get suffixes.
        let names = Set(result.map(\.displayName))
        XCTAssertEqual(names.count, 2)
        XCTAssertTrue(names.contains { $0.contains("Zen Dev") })
    }

    // MARK: - Hidden browsers are a UI concern only

    func testDiscoveryDoesNotApplyTheHiddenList() {
        // Hiding is filtered by the UI lists, never by discovery, so a rule
        // pointing at a hidden browser still resolves and launches.
        let chrome = app("Google Chrome", bundleId: "com.google.Chrome")
        let result = discover([chrome])

        XCTAssertEqual(result.map(\.bundleId), ["com.google.Chrome"])
    }

    // MARK: - Single-app resolution (cache miss on launch)

    func testResolveSingleAppUsesCatalogMetadata() {
        let resolved = resolve(app("Google Chrome", bundleId: "com.google.Chrome"))

        XCTAssertEqual(resolved?.bundleId, "com.google.Chrome")
        XCTAssertEqual(resolved?.family, .chromium)
        XCTAssertEqual(resolved?.profileDataDir, "Google/Chrome")
        XCTAssertEqual(resolved?.privateFlag, "--incognito")
    }

    func testResolveSingleAppRejectsExcludedApp() {
        XCTAssertNil(resolve(app("zoom.us", bundleId: "us.zoom.xos")))
    }

    func testResolveSingleAppRejectsSelf() {
        XCTAssertNil(resolve(app("RockieBrowserSwitch", bundleId: "com.rockiestar.RockieBrowserSwitch")))
    }

    func testResolveSingleAppRejectsNonBrowser() {
        XCTAssertNil(resolve(app("Meeting", bundleId: "com.example.meeting")))
    }

    func testResolveSingleAppDetectsEngine() {
        let fox = app("Fox", bundleId: "com.example.fox")
        let resolved = resolve(fox, existingPaths: ["/Applications/Fox.app/Contents/Resources/application.ini"])

        XCTAssertEqual(resolved?.family, .gecko)
    }

    func testResolveSingleAppAppliesDocumentTypeRule() {
        let html = app("Html", bundleId: "com.example.html", documentTypes: ["public.html"])
        XCTAssertEqual(resolve(html)?.bundleId, "com.example.html")
    }

    // MARK: - Descriptor capabilities

    func testDescriptorCapabilitiesFollowCatalog() {
        let chrome = discover([app("Google Chrome", bundleId: "com.google.Chrome")]).first
        XCTAssertEqual(chrome?.supportsProfiles, true)
        XCTAssertEqual(chrome?.supportsPrivate, true)
        XCTAssertEqual(chrome?.supportsNewWindow, true)

        let arc = discover([app("Arc", bundleId: "company.thebrowser.Browser")]).first
        XCTAssertEqual(arc?.supportsProfiles, false)
        XCTAssertEqual(arc?.supportsPrivate, false)
        XCTAssertEqual(arc?.supportsNewWindow, false)

        let safari = discover([app("Safari", bundleId: "com.apple.Safari")]).first
        XCTAssertEqual(safari?.supportsProfiles, false)
        XCTAssertEqual(safari?.supportsPrivate, false)
        XCTAssertEqual(safari?.supportsNewWindow, false)
    }

    func testProfileDirectoryURLUsesInjectedApplicationSupport() {
        let chrome = discover([app("Google Chrome", bundleId: "com.google.Chrome")]).first
        let base = URL(fileURLWithPath: "/tmp/appsupport")

        let url = chrome?.profileDirectoryURL(applicationSupport: base)

        XCTAssertEqual(url?.path, "/tmp/appsupport/Google/Chrome")
    }

    func testProfileDirectoryURLIsNilWithoutProfileSupport() {
        let arc = discover([app("Arc", bundleId: "company.thebrowser.Browser")]).first
        XCTAssertNil(arc?.profileDirectoryURL(applicationSupport: URL(fileURLWithPath: "/tmp")))
    }

    // MARK: - Scan ordering

    func testCandidateAppURLsPrefersApplicationsOverUserApplications() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("bc-scan-\(UUID().uuidString)")
        let systemDir = root.appendingPathComponent("Applications")
        let userDir = root.appendingPathComponent("UserApplications")
        try FileManager.default.createDirectory(at: systemDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: userDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        try FileManager.default.createDirectory(
            at: systemDir.appendingPathComponent("Chrome.app"),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: userDir.appendingPathComponent("Chrome.app"),
            withIntermediateDirectories: true
        )

        let registeredApp = root.appendingPathComponent("Other/Search.app")
        let urls = BrowserScan.candidateAppURLs(
            in: [systemDir, userDir],
            registeredAppURLs: [registeredApp]
        )

        XCTAssertEqual(urls.count, 3)
        XCTAssertEqual(urls.last, registeredApp)
        // `NSTemporaryDirectory()` is a symlink target; compare resolved paths.
        XCTAssertEqual(
            urls.first?.resolvingSymlinksInPath().path,
            systemDir.appendingPathComponent("Chrome.app").resolvingSymlinksInPath().path
        )
    }
}
