import Foundation

/// Builds the argv passed to a browser via `NSWorkspace.OpenConfiguration`.
///
/// Pure: it only looks at the descriptor, the launch options and the URL, so it
/// can be tested without launching anything.
enum LaunchArgumentBuilder {
    static func arguments(
        descriptor: BrowserDescriptor,
        options: LaunchOptions,
        url: URL
    ) -> [String] {
        var args: [String] = []
        let log = Logger.shared

        switch descriptor.family {
        case .chromium:
            if let profile = options.profile, descriptor.profileDataDir != nil {
                args.append("--profile-directory=\(profile)")
            } else if options.profile != nil {
                log.warn("\(descriptor.displayName) does not support profiles, ignoring '\(options.profile ?? "")'")
            }

            if options.private {
                if let flag = descriptor.privateFlag {
                    args.append(flag)
                } else {
                    log.warn("\(descriptor.displayName) does not support private mode")
                }
            }

            if options.newWindow {
                if let flag = descriptor.newWindowFlag {
                    args.append(flag)
                } else {
                    log.warn("\(descriptor.displayName) does not support new windows")
                }
            }

        case .gecko:
            if let profile = options.profile, descriptor.profileDataDir != nil {
                // Without -no-remote an already-running Firefox ignores -P.
                args.append(contentsOf: ["-P", profile, "-no-remote"])
            } else if options.profile != nil {
                log.warn("\(descriptor.displayName) does not support profiles, ignoring '\(options.profile ?? "")'")
            }

            if options.private {
                if let flag = descriptor.privateFlag {
                    args.append(flag)
                } else {
                    log.warn("\(descriptor.displayName) does not support private mode")
                }
            }

            if options.newWindow {
                if let flag = descriptor.newWindowFlag {
                    args.append(flag)
                } else {
                    log.warn("\(descriptor.displayName) does not support new windows")
                }
            }

        case .webkitSafari, .webkitOther:
            // Safari private windows use AppleScript; everything else falls back
            // to a plain open with no arguments.
            return []
        }

        args.append(url.absoluteString)
        return args
    }
}
