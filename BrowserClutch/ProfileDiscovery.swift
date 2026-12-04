import Foundation

/// A launchable browser profile.
///
/// `id` is the value handed to the browser on the command line: the profile
/// directory name for Chromium browsers, the INI `Name` for Gecko browsers.
struct BrowserProfile: Identifiable, Equatable, Codable {
    let id: String
    let displayName: String
}

enum ProfileDiscovery {
    private static let chromeChannels: Set<String> = ["com.google.Chrome", "com.google.Chrome.beta"]

    enum ImportError: LocalizedError {
        case wrongFolder
        case noProfiles

        var errorDescription: String? {
            switch self {
            case .wrongFolder: return "Select the data folder shown for this browser."
            case .noProfiles: return "No profiles were found. Open this browser and create a profile, then try again."
            }
        }
    }

    static func canImportProfiles(for bundleId: String) -> Bool {
        chromeChannels.contains(bundleId)
    }

    // MARK: - Chromium

    /// Parses `Local State` (`profile.info_cache`).
    ///
    /// Only the directory key and `name` are read. Account fields such as
    /// `user_name` and `gaia_name` are explicitly ignored (design 4.1).
    static func chromium(localStateData: Data) -> [BrowserProfile] {
        guard let root = try? JSONSerialization.jsonObject(with: localStateData) as? [String: Any],
              let profile = root["profile"] as? [String: Any],
              let infoCache = profile["info_cache"] as? [String: Any]
        else {
            return []
        }

        return infoCache
            .compactMap { directory, value -> BrowserProfile? in
                guard let entry = value as? [String: Any] else { return nil }
                let name = (entry["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let displayName = (name?.isEmpty == false) ? name! : directory
                return BrowserProfile(id: directory, displayName: displayName)
            }
            .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }

    /// Reads a Chromium browser's `Local State` from its profile data directory.
    static func chromiumProfiles(dataDir: URL) -> [BrowserProfile] {
        (try? readChromiumProfiles(dataDir: dataDir)) ?? []
    }

    private static func readChromiumProfiles(dataDir: URL) throws -> [BrowserProfile] {
        let data = try Data(contentsOf: dataDir.appendingPathComponent("Local State"))
        return chromium(localStateData: data)
    }

    /// Stores only the names and directory IDs read after the user selects the channel's folder.
    @discardableResult
    static func importProfiles(
        from selectedFolder: URL,
        for descriptor: BrowserDescriptor,
        expectedFolder: URL,
        defaults: UserDefaults = .standard
    ) throws -> Int {
        guard canImportProfiles(for: descriptor.bundleId),
              selectedFolder.resolvingSymlinksInPath().path == expectedFolder.resolvingSymlinksInPath().path else {
            throw ImportError.wrongFolder
        }

        let imported = try readChromiumProfiles(dataDir: selectedFolder)
            .filter { profileDirectoryExists($0.id, in: selectedFolder) }
        guard !imported.isEmpty else { throw ImportError.noProfiles }
        defaults.set(try JSONEncoder().encode(imported), forKey: importedProfileKey(for: descriptor))
        return imported.count
    }

    static func settingsInventory(
        for descriptor: BrowserDescriptor,
        dataDir: URL?,
        defaults: UserDefaults = .standard
    ) -> (profiles: [BrowserProfile], accessDenied: Bool) {
        guard let dataDir else { return ([], false) }
        guard descriptor.family == .chromium else {
            return (descriptor.family == .gecko ? firefoxProfiles(dataDir: dataDir) : [], false)
        }
        do {
            return (try readChromiumProfiles(dataDir: dataDir), false)
        } catch let error as NSError {
            let denied = error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoPermissionError
            guard denied, canImportProfiles(for: descriptor.bundleId),
                  let data = defaults.data(forKey: importedProfileKey(for: descriptor)),
                  let imported = try? JSONDecoder().decode([BrowserProfile].self, from: data) else {
                return ([], denied)
            }
            return (imported.filter { profileDirectoryExists($0.id, in: dataDir) }, true)
        }
    }

    private static func importedProfileKey(for descriptor: BrowserDescriptor) -> String {
        "importedBrowserProfiles.\(descriptor.bundleId)"
    }

    private static func profileDirectoryExists(_ id: String, in dataDir: URL) -> Bool {
        guard !id.isEmpty, id != ".", id != "..", !id.contains("/") else { return false }
        var isDirectory: ObjCBool = false
        let path = dataDir.appendingPathComponent(id, isDirectory: true).path
        return FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    // MARK: - Gecko

    /// Parses a Firefox-style `profiles.ini`.
    ///
    /// The profile id is the INI `Name`; `Path` and `IsRelative` exist only so
    /// malformed sections can be skipped.
    static func firefox(iniText: String) -> [BrowserProfile] {
        var profiles: [BrowserProfile] = []

        for section in sections(in: iniText) {
            guard let name = section.values["name"], !name.isEmpty, let path = section.values["path"], !path.isEmpty else { continue }

            let displayName = section.values["displayname"] ?? name
            profiles.append(BrowserProfile(id: name, displayName: displayName))
        }

        return profiles
    }

    /// Reads a Gecko browser's `profiles.ini` from its profile data directory.
    static func firefoxProfiles(dataDir: URL) -> [BrowserProfile] {
        let ini = dataDir.appendingPathComponent("profiles.ini")
        guard let text = try? String(contentsOf: ini, encoding: .utf8) else { return [] }
        return firefox(iniText: text)
    }

    // MARK: - Dispatch

    /// Profiles for a descriptor, or an empty list when unsupported/unreadable.
    static func profiles(
        for descriptor: BrowserDescriptor,
        applicationSupport: URL = FileManager.default
            .homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
    ) -> [BrowserProfile] {
        let dataDir = descriptor.profileDirectoryURL(applicationSupport: applicationSupport)
        return settingsInventory(for: descriptor, dataDir: dataDir).profiles
    }

    /// Verifies a configured profile still exists; a deleted or renamed profile
    /// falls back to the browser default (design 6).
    static func profile(
        named identifier: String,
        existsFor descriptor: BrowserDescriptor,
        applicationSupport: URL = FileManager.default
            .homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support")
    ) -> Bool {
        guard descriptor.supportsProfiles else { return false }
        let available = profiles(for: descriptor, applicationSupport: applicationSupport)
        guard !available.isEmpty else { return false }
        return available.contains { $0.id == identifier }
    }

    // MARK: - INI parsing

    private struct INISection {
        let name: String
        var values: [String: String] = [:]
    }

    /// Minimal INI reader: `[Section]` headers and `Key=Value` pairs, ignoring
    /// comments and blank lines. Good enough for `profiles.ini`.
    private static func sections(in text: String) -> [INISection] {
        var sections: [INISection] = []
        var current: INISection?

        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix(";") {
                continue
            }

            if line.hasPrefix("["), line.hasSuffix("]") {
                if let current {
                    sections.append(current)
                }
                current = INISection(name: String(line.dropFirst().dropLast()))
                continue
            }

            guard let separator = line.firstIndex(of: "="), current != nil else { continue }
            let key = line[line.startIndex ..< separator].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: separator)...].trimmingCharacters(in: .whitespaces)
            current?.values[key] = value
        }

        if let current {
            sections.append(current)
        }
        return sections
    }
}
