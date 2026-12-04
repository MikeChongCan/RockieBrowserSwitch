import AppKit

/// A browser discovered on this machine.
struct BrowserDescriptor: Identifiable {
    let bundleId: String
    let displayName: String
    let family: BrowserFamily
    let privateFlag: String?
    let newWindowFlag: String?
    let profileDataDir: String?
    let appURL: URL
    /// Human readable channel, e.g. `Beta`. Empty for the stable channel.
    let channel: String

    var id: String {
        bundleId
    }

    var supportsProfiles: Bool {
        family.supportsProfiles && profileDataDir != nil
    }

    var supportsPrivate: Bool {
        privateFlag != nil
    }

    var supportsNewWindow: Bool {
        newWindowFlag != nil
    }

    var supportsLaunchArguments: Bool {
        family == .chromium || family == .gecko
    }

    /// Absolute URL of the directory holding this browser's `Local State` or
    /// `profiles.ini`, or `nil` when the browser has no profile support.
    func profileDirectoryURL(
        applicationSupport: URL = FileManager.default
            .homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
    ) -> URL? {
        guard let profileDataDir else { return nil }
        return applicationSupport.appendingPathComponent(profileDataDir)
    }
}

/// Reads application metadata and checks for engine fingerprints on disk.
///
/// Both are injected so `BrowserDiscovery` can be exercised without touching
/// the real `/Applications` or `~/Library`.
protocol BrowserMetadataProviding {
    func metadata(atAppURL appURL: URL) -> AppMetadata?
    func fileExists(at url: URL) -> Bool
}

struct LiveBrowserMetadataProvider: BrowserMetadataProviding {
    func metadata(atAppURL appURL: URL) -> AppMetadata? {
        guard let bundle = Bundle(url: appURL), let bundleId = bundle.bundleIdentifier else { return nil }

        let info = bundle.infoDictionary ?? [:]
        let name = info["CFBundleDisplayName"] as? String
            ?? info["CFBundleName"] as? String
            ?? appURL.deletingPathExtension().lastPathComponent

        var schemes = Set<String>()
        for case let urlType as [String: Any] in (info["CFBundleURLTypes"] as? [Any]) ?? [] {
            for case let scheme as String in (urlType["CFBundleURLSchemes"] as? [Any]) ?? [] {
                schemes.insert(scheme.lowercased())
            }
        }

        var documentTypes: [String] = []
        for case let docType as [String: Any] in (info["CFBundleDocumentTypes"] as? [Any]) ?? [] {
            for case let type as String in (docType["LSItemContentTypes"] as? [Any]) ?? [] {
                documentTypes.append(type)
            }
        }

        return AppMetadata(
            bundleId: bundleId,
            displayName: name,
            urlSchemes: schemes,
            documentTypes: documentTypes,
            category: info["LSApplicationCategoryType"] as? String
        )
    }

    func fileExists(at url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }
}

enum BrowserDiscovery {
    /// Names of Chromium framework bundles, as found under `Contents/Frameworks`.
    private static let chromiumFrameworkMarkers = ["Chromium Framework.framework", "Chrome Framework.framework"]

    /// Returns every installed browser, deduplicated by bundle id.
    ///
    /// Candidates are scanned in order, so the caller controls which copy of a
    /// duplicated bundle id survives (live callers pass `/Applications` first).
    ///
    /// Hiding is deliberately *not* applied here: it belongs to the UI lists.
    /// Callers that need it filter the result with `RoutingConfig.hiddenBrowserIds`.
    static func discover(
        candidateAppURLs: [URL],
        metadataProvider: BrowserMetadataProviding,
        selfBundleId: String? = Bundle.main.bundleIdentifier
    ) -> [BrowserDescriptor] {
        var descriptors: [BrowserDescriptor] = []
        var seenBundleIds = Set<String>()

        for appURL in candidateAppURLs {
            guard let metadata = metadataProvider.metadata(atAppURL: appURL) else { continue }
            let bundleId = metadata.bundleId

            if let selfBundleId, bundleId == selfBundleId {
                continue
            }
            if BrowserCatalog.isExcluded(bundleId: bundleId) {
                continue
            }
            let entry = BrowserCatalog.entry(forBundleId: bundleId)
            guard qualifies(metadata: metadata, entry: entry, appURL: appURL, provider: metadataProvider) else {
                continue
            }
            guard seenBundleIds.insert(bundleId).inserted else { continue }

            descriptors.append(
                descriptor(
                    metadata: metadata,
                    entry: entry,
                    appURL: appURL,
                    provider: metadataProvider
                )
            )
        }

        return disambiguatingDuplicateNames(descriptors)
    }

    /// Builds a descriptor for a single already-resolved app.
    ///
    /// Used when a launch targets a bundle id that was not part of the last
    /// full scan, so a single click does not trigger a `/Applications` sweep.
    /// Returns `nil` for excluded apps; it does not apply the hidden list.
    static func descriptor(
        for metadata: AppMetadata,
        appURL: URL,
        metadataProvider: BrowserMetadataProviding,
        selfBundleId: String? = Bundle.main.bundleIdentifier
    ) -> BrowserDescriptor? {
        let bundleId = metadata.bundleId
        if let selfBundleId, bundleId == selfBundleId {
            return nil
        }
        if BrowserCatalog.isExcluded(bundleId: bundleId) {
            return nil
        }

        let entry = BrowserCatalog.entry(forBundleId: bundleId)
        guard qualifies(metadata: metadata, entry: entry, appURL: appURL, provider: metadataProvider) else {
            return nil
        }

        return descriptor(metadata: metadata, entry: entry, appURL: appURL, provider: metadataProvider)
    }

    /// Rule order per the plan: exclusion → catalog → `Info.plist` → engine.
    private static func qualifies(
        metadata: AppMetadata,
        entry: BrowserCatalogEntry?,
        appURL: URL,
        provider: BrowserMetadataProviding
    ) -> Bool {
        // Curated entries always count, even when metadata is thin.
        if let entry, !entry.excluded {
            return true
        }
        guard metadata.handlesHTTPAndHTTPS else { return false }
        if metadata.handlesWebDocuments {
            return true
        }
        return detectFamily(appURL: appURL, provider: provider) != nil
    }

    private static func descriptor(
        metadata: AppMetadata,
        entry: BrowserCatalogEntry?,
        appURL: URL,
        provider: BrowserMetadataProviding
    ) -> BrowserDescriptor {
        let family = entry?.family ?? detectFamily(appURL: appURL, provider: provider) ?? .webkitOther
        return BrowserDescriptor(
            bundleId: metadata.bundleId,
            displayName: entry?.displayName ?? metadata.displayName,
            family: family,
            privateFlag: entry?.privateFlag ?? defaultPrivateFlag(for: family),
            newWindowFlag: entry?.newWindowFlag ?? defaultNewWindowFlag(for: family),
            profileDataDir: entry?.profileDataDir,
            appURL: appURL,
            channel: channel(for: metadata.bundleId, entry: entry)
        )
    }

    /// `-private-window` / `-new-window` also work for unbranded Gecko builds.
    private static func defaultPrivateFlag(for family: BrowserFamily) -> String? {
        family == .gecko ? "-private-window" : nil
    }

    private static func defaultNewWindowFlag(for family: BrowserFamily) -> String? {
        family == .gecko ? "-new-window" : nil
    }

    private static func detectFamily(appURL: URL, provider: BrowserMetadataProviding) -> BrowserFamily? {
        // Gecko: Application Services style builds ship application.ini, older
        // XUL builds ship XUL.framework.
        let resources = appURL.appendingPathComponent("Contents/Resources")
        if provider.fileExists(at: resources.appendingPathComponent("application.ini")) {
            return .gecko
        }
        let frameworks = appURL.appendingPathComponent("Contents/Frameworks")
        if provider.fileExists(at: frameworks.appendingPathComponent("XUL.framework")) {
            return .gecko
        }

        for marker in chromiumFrameworkMarkers where provider.fileExists(at: frameworks.appendingPathComponent(marker)) {
            return .chromium
        }

        return nil
    }

    private static func channel(for _: String, entry: BrowserCatalogEntry?) -> String {
        guard let name = entry?.displayName else { return "" }
        let suffixes = ["Beta", "Dev", "Canary", "Nightly", "Developer Edition"]
        for suffix in suffixes where name.hasSuffix(" \(suffix)") {
            return suffix
        }
        return ""
    }

    /// Two different apps can share a display name (Zen ships both a stable and
    /// a `Dev` bundle). Append the last path component to tell them apart.
    private static func disambiguatingDuplicateNames(_ descriptors: [BrowserDescriptor]) -> [BrowserDescriptor] {
        var counts: [String: Int] = [:]
        for descriptor in descriptors {
            counts[descriptor.displayName, default: 0] += 1
        }

        return descriptors.map { descriptor in
            guard counts[descriptor.displayName, default: 0] > 1 else { return descriptor }
            let suffix = descriptor.appURL.deletingPathExtension().lastPathComponent
            return BrowserDescriptor(
                bundleId: descriptor.bundleId,
                displayName: "\(descriptor.displayName) (\(suffix))",
                family: descriptor.family,
                privateFlag: descriptor.privateFlag,
                newWindowFlag: descriptor.newWindowFlag,
                profileDataDir: descriptor.profileDataDir,
                appURL: descriptor.appURL,
                channel: descriptor.channel
            )
        }
    }
}

/// Filesystem watching for the app installation directories.
enum BrowserScan {
    /// `/Applications` before `~/Applications`, so the system-wide copy wins
    /// when a bundle id appears in both (design 3.3).
    static let applicationDirectories: [URL] = {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true)
        ]
    }()

    /// Installed apps first, followed by other browsers registered with macOS.
    static func candidateAppURLs() -> [URL] {
        let webURL = URL(string: "https://example.com")!
        return candidateAppURLs(registeredAppURLs: NSWorkspace.shared.urlsForApplications(toOpen: webURL))
    }

    static func candidateAppURLs(
        in directories: [URL] = applicationDirectories,
        registeredAppURLs: [URL],
        fileManager: FileManager = .default
    ) -> [URL] {
        let installed = directories.flatMap { directory -> [URL] in
            guard let contents = try? fileManager.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: nil
            ) else {
                return []
            }
            return contents
                .filter { $0.pathExtension == "app" }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        }
        return installed + registeredAppURLs.filter { $0.pathExtension == "app" }
    }
}
