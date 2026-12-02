import AppKit

enum BrowserLauncher {
    private static let log = Logger.shared

    // MARK: - Descriptor cache

    private static let cacheLock = NSLock()
    private static var cachedScan: [BrowserDescriptor]?

    /// Browsers found by the last full scan. Hidden browsers are included:
    /// hiding only affects the UI lists, never launching (a rule that points at
    /// a hidden browser must still work).
    static func cachedDescriptors() -> [BrowserDescriptor] {
        cacheLock.lock()
        defer { cacheLock.unlock() }
        return cachedScan ?? []
    }

    /// Replaces the cached scan. Callers pass a fresh `BrowserDiscovery` result.
    static func updateDescriptorCache(_ descriptors: [BrowserDescriptor]) {
        cacheLock.lock()
        cachedScan = descriptors
        cacheLock.unlock()
    }

    /// Resolves one bundle id without a full `/Applications` scan: the cache is
    /// consulted first, and a miss falls back to a single-app lookup.
    static func descriptor(for bundleId: String) -> BrowserDescriptor? {
        if let cached = cachedDescriptors().first(where: { $0.bundleId == bundleId }) {
            return cached
        }
        return resolveDescriptor(for: bundleId)
    }

    /// Single-app resolution for a bundle id that was not in the last scan.
    private static func resolveDescriptor(for bundleId: String) -> BrowserDescriptor? {
        guard let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleId),
              let metadata = LiveBrowserMetadataProvider().metadata(atAppURL: appURL)
        else {
            return nil
        }
        return BrowserDiscovery.descriptor(
            for: metadata,
            appURL: appURL,
            metadataProvider: LiveBrowserMetadataProvider()
        )
    }

    // MARK: - Launching

    static func launch(url: URL, options: LaunchOptions) {
        let workspace = NSWorkspace.shared

        // Bug B1: when the browser is gone we must NOT hand the URL back to the
        // system default. If BrowserClutch is the default browser that would
        // route the URL straight back here and loop forever.
        guard let descriptor = descriptor(for: options.browser) else {
            log.error("Browser '\(options.browser)' not found, dropping \(url)")
            return
        }

        let options = resolvingProfile(in: options, descriptor: descriptor)

        if descriptor.family == .webkitSafari, options.private {
            launchSafariPrivate(url: url)
            return
        }

        let args = LaunchArgumentBuilder.arguments(descriptor: descriptor, options: options, url: url)

        // No flags for this browser: a plain open is more reliable than passing
        // a bare URL through `NSWorkspace.OpenConfiguration`.
        guard args.count > 1 else {
            let config = NSWorkspace.OpenConfiguration()
            workspace.open([url], withApplicationAt: descriptor.appURL, configuration: config) { _, error in
                if let error = error {
                    // Bug B1: log instead of falling back to `workspace.open(url)`.
                    log.error("Launch failed: \(error.localizedDescription)")
                }
            }
            return
        }

        launchWithArgs(appURL: descriptor.appURL, args: args)
    }

    /// A rule may point at a profile that has since been deleted or renamed.
    /// Fall back to the default profile and record it (design 4.5 / section 6).
    private static func resolvingProfile(
        in options: LaunchOptions,
        descriptor: BrowserDescriptor
    ) -> LaunchOptions {
        guard let profile = options.profile else { return options }

        guard descriptor.supportsProfiles else {
            log.warn("\(descriptor.displayName) has no profile support, ignoring '\(profile)'")
            return LaunchOptions(
                browser: options.browser,
                profile: nil,
                private: options.private,
                newWindow: options.newWindow
            )
        }

        guard ProfileDiscovery.profile(named: profile, existsFor: descriptor) else {
            log.warn("Profile '\(profile)' not found for \(descriptor.displayName), using default profile")
            return LaunchOptions(
                browser: options.browser,
                profile: nil,
                private: options.private,
                newWindow: options.newWindow
            )
        }

        return options
    }

    private static func launchWithArgs(appURL: URL, args: [String]) {
        let config = NSWorkspace.OpenConfiguration()
        config.arguments = args
        // `openApplication(at:configuration:)` silently drops `arguments` when
        // the target is already running and the call is routed to the existing
        // instance. Forcing a new instance hands the argv to a fresh process:
        // Chromium re-uses the running browser and forwards the flags to it,
        // while Gecko relies on `-no-remote` to start a separate one.
        config.createsNewApplicationInstance = true

        NSWorkspace.shared.openApplication(at: appURL, configuration: config) { _, error in
            if let error = error {
                log.error("Launch with args failed: \(error.localizedDescription)")
            }
        }
    }

    /// Bug B8: a URL containing `"` or `\` used to break out of the AppleScript
    /// string literal.
    static func escapedForAppleScript(_ string: String) -> String {
        string
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func launchSafariPrivate(url: URL) {
        let escapedURL = escapedForAppleScript(url.absoluteString)
        let script = """
        tell application "Safari"
            activate
            tell application "System Events"
                keystroke "n" using {command down, shift down}
            end tell
            delay 0.5
            set URL of front document to "\(escapedURL)"
        end tell
        """

        if let appleScript = NSAppleScript(source: script) {
            var error: NSDictionary?
            appleScript.executeAndReturnError(&error)
            if let error = error {
                log.error("Safari private mode failed: \(error)")
                NSWorkspace.shared.open(url)
            }
        }
    }
}
