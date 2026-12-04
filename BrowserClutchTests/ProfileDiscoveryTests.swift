@testable import BrowserClutch
import XCTest

final class ProfileDiscoveryTests: XCTestCase {
    // MARK: - Chromium: Local State

    private let localState = """
    {
      "profile": {
        "info_cache": {
          "Default": { "name": "Personal", "user_name": "me@example.com" },
          "Profile 1": { "name": "Work" },
          "Profile 2": { "name": "" }
        }
      }
    }
    """

    func testChromiumParsesProfileDirectoryAndName() {
        let profiles = ProfileDiscovery.chromium(localStateData: Data(localState.utf8))

        XCTAssertEqual(profiles.map(\.id), ["Default", "Profile 1", "Profile 2"])
        XCTAssertEqual(profiles.first { $0.id == "Default" }?.displayName, "Personal")
        XCTAssertEqual(profiles.first { $0.id == "Profile 1" }?.displayName, "Work")
    }

    func testChromiumFallsBackToDirectoryNameWhenNameMissing() {
        let profiles = ProfileDiscovery.chromium(localStateData: Data(localState.utf8))
        XCTAssertEqual(profiles.first { $0.id == "Profile 2" }?.displayName, "Profile 2")
    }

    func testChromiumIgnoresAccountFields() {
        let profiles = ProfileDiscovery.chromium(localStateData: Data(localState.utf8))
        // Only the directory key and `name` are exposed; nothing account-shaped.
        for profile in profiles {
            XCTAssertFalse(profile.displayName.contains("@"))
            XCTAssertFalse(profile.id.contains("@"))
        }
    }

    func testChromiumHandlesMissingInfoCache() {
        let json = #"{ "profile": { } }"#
        XCTAssertTrue(ProfileDiscovery.chromium(localStateData: Data(json.utf8)).isEmpty)
    }

    func testChromiumHandlesMissingProfileKey() {
        let json = #"{ "other": 1 }"#
        XCTAssertTrue(ProfileDiscovery.chromium(localStateData: Data(json.utf8)).isEmpty)
    }

    func testChromiumHandlesEmptyObject() {
        XCTAssertTrue(ProfileDiscovery.chromium(localStateData: Data("{}".utf8)).isEmpty)
    }

    func testChromiumHandlesCorruptJSON() {
        XCTAssertTrue(ProfileDiscovery.chromium(localStateData: Data("{ not json".utf8)).isEmpty)
    }

    func testChromiumHandlesEmptyData() {
        XCTAssertTrue(ProfileDiscovery.chromium(localStateData: Data()).isEmpty)
    }

    func testChromiumHandlesNonDictionaryEntry() {
        let json = #"{ "profile": { "info_cache": { "Default": "oops" } } }"#
        XCTAssertTrue(ProfileDiscovery.chromium(localStateData: Data(json.utf8)).isEmpty)
    }

    func testChromiumSortsProfileDirectoriesNumerically() {
        let json = """
        {
          "profile": {
            "info_cache": {
              "Profile 10": { "name": "Ten" },
              "Profile 2": { "name": "Two" },
              "Default": { "name": "Default" }
            }
          }
        }
        """
        let profiles = ProfileDiscovery.chromium(localStateData: Data(json.utf8))
        XCTAssertEqual(profiles.map(\.id), ["Default", "Profile 2", "Profile 10"])
    }

    func testChromiumReadsFromDataDirectory() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        try Data(localState.utf8).write(to: dir.appendingPathComponent("Local State"))

        let profiles = ProfileDiscovery.chromiumProfiles(dataDir: dir)

        XCTAssertEqual(profiles.count, 3)
    }

    func testChromiumMissingLocalStateReturnsEmpty() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(ProfileDiscovery.chromiumProfiles(dataDir: dir).isEmpty)
    }

    // MARK: - Gecko: profiles.ini

    func testFirefoxParsesRelativeProfiles() {
        let ini = """
        [General]
        StartWithLastProfile=1
        Version=2

        [Profile0]
        Name=default-release
        IsRelative=1
        Path=Profiles/abc.default-release

        [Profile1]
        Name=default
        IsRelative=1
        Path=Profiles/def.default
        Default=1
        """

        let profiles = ProfileDiscovery.firefox(iniText: ini)

        XCTAssertEqual(profiles.map(\.id), ["default-release", "default"])
        XCTAssertEqual(profiles.first?.displayName, "default-release")
    }

    func testFirefoxParsesAbsolutePaths() {
        let ini = """
        [Profile0]
        Name=Absolute
        IsRelative=0
        Path=/Users/x/Library/Application Support/Firefox/Profiles/zzz.absolute
        """

        let profiles = ProfileDiscovery.firefox(iniText: ini)

        XCTAssertEqual(profiles.map(\.id), ["Absolute"])
    }

    func testFirefoxUsesDisplayNameWhenPresent() {
        let ini = """
        [Profile0]
        Name=abc.default
        IsRelative=1
        Path=Profiles/abc.default
        DisplayName=My Work Profile
        """
        XCTAssertEqual(ProfileDiscovery.firefox(iniText: ini).first?.displayName, "My Work Profile")
    }

    func testFirefoxSkipsSectionsWithoutNameOrPath() {
        let ini = """
        [Profile0]
        IsRelative=1
        Path=Profiles/no-name

        [Profile1]
        Name=no-path

        [Profile2]
        Name=good
        Path=Profiles/good
        """

        let profiles = ProfileDiscovery.firefox(iniText: ini)

        XCTAssertEqual(profiles.map(\.id), ["good"])
    }

    func testFirefoxIgnoresInstallSections() {
        let ini = """
        [General]
        Version=2

        [Install2656FF1E876E9973]
        Default=Profiles/abc.default-release
        Locked=1

        [Profile0]
        Name=default-release
        Path=Profiles/abc.default-release
        """

        // `Install...` sections have no `Name`, so they are skipped.
        XCTAssertEqual(ProfileDiscovery.firefox(iniText: ini).map(\.id), ["default-release"])
    }

    func testFirefoxHandlesEmptyText() {
        XCTAssertTrue(ProfileDiscovery.firefox(iniText: "").isEmpty)
    }

    func testFirefoxHandlesCommentsAndBlankLines() {
        let ini = """
        # a comment
        ; another comment

        [Profile0]
        Name=commented
        Path=Profiles/commented
        """

        XCTAssertEqual(ProfileDiscovery.firefox(iniText: ini).map(\.id), ["commented"])
    }

    func testFirefoxHandlesValuesContainingEquals() {
        let ini = """
        [Profile0]
        Name=with=equals
        Path=Profiles/with=equals
        """

        XCTAssertEqual(ProfileDiscovery.firefox(iniText: ini).map(\.id), ["with=equals"])
    }

    func testFirefoxHandlesCRLF() {
        let ini = "[Profile0]\r\nName=windows\r\nPath=Profiles/win\r\n"
        XCTAssertEqual(ProfileDiscovery.firefox(iniText: ini).map(\.id), ["windows"])
    }

    func testFirefoxHandlesGarbageText() {
        XCTAssertTrue(ProfileDiscovery.firefox(iniText: "not an ini at all").isEmpty)
    }

    func testFirefoxReadsFromDataDirectory() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        let ini = "[Profile0]\nName=live\nPath=Profiles/live\n"
        try ini.write(to: dir.appendingPathComponent("profiles.ini"), atomically: true, encoding: .utf8)

        XCTAssertEqual(ProfileDiscovery.firefoxProfiles(dataDir: dir).map(\.id), ["live"])
    }

    func testFirefoxMissingINIReturnsEmpty() throws {
        let dir = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }
        XCTAssertTrue(ProfileDiscovery.firefoxProfiles(dataDir: dir).isEmpty)
    }

    // MARK: - Dispatch by family

    private func descriptor(
        family: BrowserFamily,
        profileDataDir: String?,
        bundleId: String = "com.example.browser"
    ) -> BrowserDescriptor {
        BrowserDescriptor(
            bundleId: bundleId,
            displayName: "Example",
            family: family,
            privateFlag: nil,
            newWindowFlag: nil,
            profileDataDir: profileDataDir,
            appURL: URL(fileURLWithPath: "/Applications/Example.app"),
            channel: ""
        )
    }

    func testImportedChromeProfilesSurviveDeniedAccessAndExcludeDeletedProfiles() throws {
        let folder = try makeTempDir()
        let suite = "BrowserClutchTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let stateFile = folder.appendingPathComponent("Local State")
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: stateFile.path)
            try? FileManager.default.removeItem(at: folder)
        }

        let chrome = descriptor(family: .chromium, profileDataDir: "Google/Chrome", bundleId: "com.google.Chrome")
        let beta = descriptor(family: .chromium, profileDataDir: "Google/Chrome Beta", bundleId: "com.google.Chrome.beta")
        let defaultProfile = folder.appendingPathComponent("Default", isDirectory: true)
        let otherProfile = folder.appendingPathComponent("Profile 1", isDirectory: true)
        try FileManager.default.createDirectory(at: defaultProfile, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: otherProfile, withIntermediateDirectories: true)
        try Data(localState.utf8).write(to: stateFile)

        XCTAssertThrowsError(try ProfileDiscovery.importProfiles(
            from: folder, for: chrome, expectedFolder: folder.appendingPathComponent("Other"), defaults: defaults
        ))
        XCTAssertEqual(try ProfileDiscovery.importProfiles(
            from: folder, for: chrome, expectedFolder: folder, defaults: defaults
        ), 2)

        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: stateFile.path)
        try FileManager.default.removeItem(at: otherProfile)
        let chromeInventory = ProfileDiscovery.settingsInventory(for: chrome, dataDir: folder, defaults: defaults)
        let betaInventory = ProfileDiscovery.settingsInventory(for: beta, dataDir: folder, defaults: defaults)

        XCTAssertTrue(chromeInventory.accessDenied)
        XCTAssertEqual(chromeInventory.profiles.map(\.id), ["Default"])
        XCTAssertTrue(betaInventory.accessDenied)
        XCTAssertTrue(betaInventory.profiles.isEmpty)
    }

    func testProfilesForChromiumUsesLocalState() throws {
        let support = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: support) }
        let dataDir = support.appendingPathComponent("Google/Chrome")
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try Data(localState.utf8).write(to: dataDir.appendingPathComponent("Local State"))

        let profiles = ProfileDiscovery.profiles(
            for: descriptor(family: .chromium, profileDataDir: "Google/Chrome"),
            applicationSupport: support
        )

        XCTAssertEqual(profiles.count, 3)
    }

    func testProfilesForGeckoUsesProfilesINI() throws {
        let support = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: support) }
        let dataDir = support.appendingPathComponent("Firefox")
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try "[Profile0]\nName=gecko\nPath=Profiles/gecko\n"
            .write(to: dataDir.appendingPathComponent("profiles.ini"), atomically: true, encoding: .utf8)

        let profiles = ProfileDiscovery.profiles(
            for: descriptor(family: .gecko, profileDataDir: "Firefox"),
            applicationSupport: support
        )

        XCTAssertEqual(profiles.map(\.id), ["gecko"])
    }

    func testProfilesForWebKitIsAlwaysEmpty() throws {
        let support = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: support) }

        XCTAssertTrue(ProfileDiscovery.profiles(
            for: descriptor(family: .webkitSafari, profileDataDir: nil),
            applicationSupport: support
        ).isEmpty)
        XCTAssertTrue(ProfileDiscovery.profiles(
            for: descriptor(family: .webkitOther, profileDataDir: "Something"),
            applicationSupport: support
        ).isEmpty)
    }

    func testProfilesWithoutDataDirectoryIsEmpty() throws {
        let support = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: support) }

        XCTAssertTrue(ProfileDiscovery.profiles(
            for: descriptor(family: .chromium, profileDataDir: nil),
            applicationSupport: support
        ).isEmpty)
    }

    // MARK: - Existence check (deleted / renamed profile)

    func testExistingProfileIsReportedPresent() throws {
        let support = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: support) }
        let dataDir = support.appendingPathComponent("Google/Chrome")
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try Data(localState.utf8).write(to: dataDir.appendingPathComponent("Local State"))

        let result = ProfileDiscovery.profile(
            named: "Profile 1",
            existsFor: descriptor(family: .chromium, profileDataDir: "Google/Chrome"),
            applicationSupport: support
        )

        XCTAssertTrue(result)
    }

    func testDeletedProfileIsReportedMissing() throws {
        let support = try makeTempDir()
        defer { try? FileManager.default.removeItem(at: support) }
        let dataDir = support.appendingPathComponent("Google/Chrome")
        try FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        try Data(localState.utf8).write(to: dataDir.appendingPathComponent("Local State"))

        let result = ProfileDiscovery.profile(
            named: "Profile 99",
            existsFor: descriptor(family: .chromium, profileDataDir: "Google/Chrome"),
            applicationSupport: support
        )

        XCTAssertFalse(result)
    }

    func testMissingProfileWhenBrowserHasNoProfileSupport() {
        let result = ProfileDiscovery.profile(
            named: "Default",
            existsFor: descriptor(family: .webkitSafari, profileDataDir: nil),
            applicationSupport: URL(fileURLWithPath: "/tmp")
        )
        XCTAssertFalse(result)
    }

    // MARK: - Helpers

    private func makeTempDir() throws -> URL {
        let url = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("bc-profiles-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
