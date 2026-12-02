import AppKit

/// UI-facing browser row, built from a `BrowserDescriptor`.
struct BrowserInfo: Identifiable {
    let id: String
    let bundleId: String
    let name: String
    let icon: NSImage?
    let family: BrowserFamily
    let channel: String
    let supportsProfiles: Bool
    let supportsPrivate: Bool
    let supportsNewWindow: Bool

    init(descriptor: BrowserDescriptor, icon: NSImage?) {
        id = descriptor.bundleId
        bundleId = descriptor.bundleId
        name = descriptor.displayName
        self.icon = icon
        family = descriptor.family
        channel = descriptor.channel
        supportsProfiles = descriptor.supportsProfiles
        supportsPrivate = descriptor.supportsPrivate
        supportsNewWindow = descriptor.supportsNewWindow
    }

    init(bundleId: String, name: String, icon: NSImage? = nil) {
        self.init(
            descriptor: BrowserDescriptor(
                bundleId: bundleId,
                displayName: name,
                family: .chromium,
                privateFlag: nil,
                newWindowFlag: nil,
                profileDataDir: nil,
                appURL: URL(fileURLWithPath: "/Applications/\(name).app"),
                channel: ""
            ),
            icon: icon
        )
    }
}

struct AppInfo: Identifiable {
    let id: String
    let bundleId: String
    let name: String
    let icon: NSImage?
}

enum BrowserDetector {
    /// Full scan of the installation directories.
    ///
    /// This is the expensive path and deliberately reads no configuration:
    /// callers pass the hidden ids in, so `BrowserDiscovery` never touches
    /// `ConfigManager`. The result is also published to `BrowserLauncher` so a
    /// launch does not have to rescan.
    @discardableResult
    static func refreshDescriptors() -> [BrowserDescriptor] {
        let descriptors = BrowserDiscovery.discover(
            candidateAppURLs: BrowserScan.candidateAppURLs(),
            metadataProvider: LiveBrowserMetadataProvider()
        )
        BrowserLauncher.updateDescriptorCache(descriptors)
        return descriptors
    }

    /// Last scan, or a fresh one when nothing has been scanned yet.
    static func descriptors() -> [BrowserDescriptor] {
        let cached = BrowserLauncher.cachedDescriptors()
        return cached.isEmpty ? refreshDescriptors() : cached
    }

    /// UI rows, with hidden browsers removed. Hidden filtering happens here and
    /// only here, so a hidden browser is still launchable by a rule.
    static func detect(hiddenBundleIds: Set<String> = []) -> [BrowserInfo] {
        let workspace = NSWorkspace.shared
        return descriptors()
            .filter { !hiddenBundleIds.contains($0.bundleId) }
            .map { descriptor in
                let icon = workspace.icon(forFile: descriptor.appURL.path)
                icon.size = NSSize(width: 16, height: 16)
                return BrowserInfo(descriptor: descriptor, icon: icon)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// Bundle ids of every installed browser, including hidden ones. Used to
    /// keep the source-app picker free of browsers.
    static var bundleIds: Set<String> {
        Set(descriptors().map(\.bundleId))
    }
}

enum AppDetector {
    private static let directories = [
        "/Applications",
        "/System/Applications",
        "/System/Applications/Utilities",
        NSHomeDirectory() + "/Applications"
    ]

    /// Source-app candidates: everything that is not a browser and not this app.
    static func detect() -> [AppInfo] {
        var apps: [AppInfo] = []
        let fileManager = FileManager.default
        let workspace = NSWorkspace.shared
        let browserIds = BrowserDetector.bundleIds
        let selfBundleId = Bundle.main.bundleIdentifier

        for directory in directories {
            guard let contents = try? fileManager.contentsOfDirectory(atPath: directory) else { continue }

            for item in contents where item.hasSuffix(".app") {
                let path = (directory as NSString).appendingPathComponent(item)
                guard let bundle = Bundle(url: URL(fileURLWithPath: path)),
                      let bundleId = bundle.bundleIdentifier else { continue }

                // Bug B6/B7: exclude this app and every browser, not just Apple
                // apps whose *name* also started with "com.apple.".
                guard bundleId != selfBundleId, !BrowserCatalog.isExcluded(bundleId: bundleId), !browserIds.contains(bundleId) else { continue }

                let name = bundle.infoDictionary?["CFBundleName"] as? String
                    ?? bundle.infoDictionary?["CFBundleDisplayName"] as? String
                    ?? (item as NSString).deletingPathExtension

                let icon = workspace.icon(forFile: path)
                icon.size = NSSize(width: 16, height: 16)
                apps.append(AppInfo(id: bundleId, bundleId: bundleId, name: name, icon: icon))
            }
        }

        var seen = Set<String>()
        return apps
            .filter { seen.insert($0.bundleId).inserted }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }
}

enum DefaultBrowser {
    static var isSet: Bool {
        guard let testURL = URL(string: "https://example.com"),
              let browserURL = NSWorkspace.shared.urlForApplication(toOpen: testURL),
              let bundle = Bundle(url: browserURL),
              let bundleId = bundle.bundleIdentifier
        else {
            return false
        }
        return bundleId == Bundle.main.bundleIdentifier
    }

    static func openSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") else { return }
        NSWorkspace.shared.open(url)
    }
}

/// Watches `/Applications` and `~/Applications` and republishes the browser
/// list after a debounce (design 3.6, decision D8).
/// Watches `/Applications` and `~/Applications` and posts
/// `.browserInventoryDidChange` after a single 2 s debounce (decision D8).
final class BrowserDirectoryWatcher {
    private let debounceInterval: TimeInterval
    private let log = Logger.shared
    private var stream: FSEventStreamRef?
    private var debounceWorkItem: DispatchWorkItem?

    init(debounceInterval: TimeInterval = 2.0) {
        self.debounceInterval = debounceInterval
    }

    deinit {
        stop()
    }

    func start(paths: [URL] = BrowserScan.applicationDirectories) {
        guard stream == nil else { return }

        let existing = paths.filter { FileManager.default.fileExists(atPath: $0.path) }
        guard !existing.isEmpty else { return }

        var context = FSEventStreamContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        let callback: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<BrowserDirectoryWatcher>.fromOpaque(info).takeUnretainedValue().scheduleRescan()
        }

        guard let stream = FSEventStreamCreate(
            kCFAllocatorDefault,
            callback,
            &context,
            existing.map(\.path) as CFArray,
            FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
            // Latency 0: the debounce below is the only delay, otherwise
            // FSEvents coalescing and the work item would stack up to ~4 s.
            0,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)
        ) else {
            log.warn("Could not create FSEvents stream")
            return
        }

        FSEventStreamSetDispatchQueue(stream, DispatchQueue.main)
        FSEventStreamStart(stream)
        self.stream = stream
    }

    func stop() {
        debounceWorkItem?.cancel()
        debounceWorkItem = nil

        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
        self.stream = nil
    }

    private func scheduleRescan() {
        debounceWorkItem?.cancel()
        let workItem = DispatchWorkItem {
            NotificationCenter.default.post(name: .browserInventoryDidChange, object: nil)
        }
        debounceWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + debounceInterval, execute: workItem)
    }
}
