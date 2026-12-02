import Foundation

final class ConfigManager {
    static let shared = ConfigManager()

    /// Why the last `load()` did not return the file's true contents.
    enum LoadStatus: Equatable {
        /// The file was read (or does not exist yet).
        case ok
        /// Decoding failed; the original was backed up to a `corrupt` backup.
        case corrupt
        /// `version` is newer than this build understands. Nothing was touched.
        case unsupportedVersion
    }

    /// Thrown when a save would clobber a file this build could not read.
    enum SaveError: Error, LocalizedError {
        case unreadableConfig(LoadStatus)

        var errorDescription: String? {
            switch self {
            case .unreadableConfig(.unsupportedVersion):
                return "The config file was written by a newer version and was not overwritten."
            case .unreadableConfig:
                return "The config file could not be read and was not overwritten."
            case .unreadableConfig(.ok):
                return "The config file could not be read and was not overwritten."
            }
        }
    }

    private let stateLock = NSLock()
    private var _lastLoadStatus: LoadStatus = .ok

    /// Serialises whole `load()`/`save()` operations. The lock alone only
    /// protects `lastLoadStatus`, but a `save()` reads that status and then
    /// writes the file, so two concurrent saves could interleave the status
    /// check with the file write.
    private let ioQueue = DispatchQueue(label: "com.rockiestar.RockieBrowserSwitch.config-io")

    /// Status of the most recent `load()`, safe to read from any thread.
    var lastLoadStatus: LoadStatus {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _lastLoadStatus
    }

    private func setLastLoadStatus(_ status: LoadStatus) {
        stateLock.lock()
        _lastLoadStatus = status
        stateLock.unlock()
    }

    private let configFileName = "config.json"
    private let log = Logger.shared
    private let directoryURL: URL

    /// Live configuration lives in `~/.config/browserclutch`; tests inject a
    /// temporary directory.
    init(configDirectory: URL? = nil) {
        if let configDirectory {
            directoryURL = configDirectory
        } else {
            directoryURL = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent(".config")
                .appendingPathComponent("browserclutch")
        }
    }

    var configDirectoryURL: URL {
        directoryURL
    }

    var configFileURL: URL {
        configDirectoryURL.appendingPathComponent(configFileName)
    }

    private var v1BackupURL: URL {
        configDirectoryURL.appendingPathComponent("\(configFileName).v1.bak")
    }

    func ensureConfigDirectoryExists() {
        try? FileManager.default.createDirectory(at: configDirectoryURL, withIntermediateDirectories: true)
    }

    func load() -> RoutingConfig {
        ioQueue.sync { loadLocked() }
    }

    private func loadLocked() -> RoutingConfig {
        setLastLoadStatus(.ok)

        guard FileManager.default.fileExists(atPath: configFileURL.path) else {
            log.debug("No config, using defaults")
            return defaultConfig()
        }

        let data: Data
        do {
            data = try Data(contentsOf: configFileURL)
        } catch {
            log.error("Config read failed: \(error.localizedDescription)")
            setLastLoadStatus(.corrupt)
            return defaultConfig()
        }

        let config: RoutingConfig
        do {
            config = try JSONDecoder().decode(RoutingConfig.self, from: data)
        } catch {
            // Bug B3: never overwrite a file we could not understand. Preserve
            // a copy so the user can recover it by hand.
            log.error("Config decode failed: \(error.localizedDescription)")
            setLastLoadStatus(.corrupt)
            return defaultConfig()
        }

        guard config.isSupportedVersion else {
            log.error("Config version \(config.version) is newer than supported, ignoring file")
            setLastLoadStatus(.unsupportedVersion)
            return defaultConfig()
        }

        return config
    }

    /// Persists `config`.
    ///
    /// Refuses to replace a file that `load()` could not read unless the caller
    /// passes `allowOverwriteOfUnreadable: true`, which only an explicit user
    /// save in Settings does. A required backup that fails aborts the save, so
    /// the original is never lost.
    func save(_ config: RoutingConfig, allowOverwriteOfUnreadable: Bool = false) throws {
        try ioQueue.sync {
            try saveLocked(config, allowOverwriteOfUnreadable: allowOverwriteOfUnreadable)
        }
    }

    private func saveLocked(_ config: RoutingConfig, allowOverwriteOfUnreadable: Bool) throws {
        let status = lastLoadStatus

        switch status {
        case .ok:
            break
        case .corrupt, .unsupportedVersion:
            guard allowOverwriteOfUnreadable else {
                log.error("Refusing to overwrite unreadable config (status: \(String(describing: status)))")
                throw SaveError.unreadableConfig(status)
            }
        }

        ensureConfigDirectoryExists()

        switch status {
        case .ok:
            try backUpV1FileIfNeeded()
        case .corrupt, .unsupportedVersion:
            // Must succeed, otherwise the save is aborted: the unreadable file
            // is the only copy of the user's configuration.
            try backUpPreservingExisting(at: configFileURL)
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        try data.write(to: configFileURL)
        setLastLoadStatus(.ok)
    }

    /// Copies `source` to a backup path, never replacing an existing backup.
    ///
    /// Prefers `config.json.corrupt-<yyyyMMdd-HHmmss>.bak`; falls back to a
    /// numeric suffix if two saves land in the same second.
    private func backUpPreservingExisting(at source: URL) throws {
        guard FileManager.default.fileExists(atPath: source.path) else { return }

        let timestamp = Self.backupTimestampFormatter.string(from: Date())

        for attempt in 0 ..< 100 {
            let suffix = attempt == 0 ? "" : "-\(attempt)"
            let candidate = configDirectoryURL.appendingPathComponent(
                "\(configFileName).corrupt-\(timestamp)\(suffix).bak"
            )
            guard !FileManager.default.fileExists(atPath: candidate.path) else { continue }

            let data = try Data(contentsOf: source)
            try data.write(to: candidate)
            log.info("Backed up unreadable config to \(candidate.lastPathComponent)")
            return
        }

        throw CocoaError(.fileWriteFileExists)
    }

    /// Copies a v1 file aside before the first v2 write, once.
    private func backUpV1FileIfNeeded() throws {
        guard FileManager.default.fileExists(atPath: configFileURL.path), !FileManager.default.fileExists(atPath: v1BackupURL.path) else { return }

        let data = try Data(contentsOf: configFileURL)
        if let version = decodedVersion(in: data), version >= RoutingConfig.currentVersion {
            return
        }
        try data.write(to: v1BackupURL)
        log.info("Backed up previous config to \(v1BackupURL.lastPathComponent)")
    }

    private func decodedVersion(in data: Data) -> Int? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return object["version"] as? Int
    }

    private func defaultConfig() -> RoutingConfig {
        let browser = BrowserDetector.detect().first?.bundleId ?? ""
        return RoutingConfig(defaultBrowser: browser, rules: [])
    }

    private static let backupTimestampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        return formatter
    }()
}
