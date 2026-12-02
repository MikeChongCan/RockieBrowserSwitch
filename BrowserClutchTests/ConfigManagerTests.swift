@testable import BrowserClutch
import XCTest

final class ConfigManagerTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        try super.setUpWithError()
        directory = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("bc-config-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let directory {
            try? FileManager.default.removeItem(at: directory)
        }
        try super.tearDownWithError()
    }

    private func makeManager() -> ConfigManager {
        ConfigManager(configDirectory: directory)
    }

    private var configURL: URL {
        directory.appendingPathComponent("config.json")
    }

    private func write(_ text: String, to url: URL? = nil) throws {
        try Data(text.utf8).write(to: url ?? configURL)
    }

    /// The single timestamped backup whose name starts with `prefix`.
    private func firstBackup(matching prefix: String) throws -> URL {
        let matches = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix(prefix) && $0.hasSuffix(".bak") }
        let name = try XCTUnwrap(matches.first, "No backup matching '\(prefix)' in \(directory.path)")
        return directory.appendingPathComponent(name)
    }

    // MARK: - Directory injection

    func testInjectedDirectoryIsUsed() {
        let manager = makeManager()
        XCTAssertEqual(manager.configDirectoryURL.path, directory.path)
        XCTAssertEqual(manager.configFileURL.path, directory.appendingPathComponent("config.json").path)
    }

    // MARK: - Loading

    func testMissingFileReturnsDefaultConfig() {
        let config = makeManager().load()

        XCTAssertEqual(config.version, RoutingConfig.currentVersion)
        XCTAssertTrue(config.rules.isEmpty)
        XCTAssertEqual(makeManager().lastLoadStatus, .ok)
    }

    func testLoadsV1FileWithoutProfiles() throws {
        try write("""
        {
          "version": 1,
          "defaultBrowser": "com.google.Chrome",
          "rules": []
        }
        """)

        let manager = makeManager()
        let config = manager.load()

        XCTAssertEqual(config.version, 1)
        XCTAssertEqual(config.defaultBrowser, "com.google.Chrome")
        XCTAssertNil(config.defaultProfile)
        XCTAssertEqual(manager.lastLoadStatus, .ok)
    }

    func testLoadsV2FileWithProfilesAndHiddenBrowsers() throws {
        try write("""
        {
          "version": 2,
          "defaultBrowser": "com.google.Chrome.beta",
          "defaultProfile": "Profile 1",
          "hiddenBrowsers": ["ai.perplexity.comet"],
          "rules": [
            {
              "id": "rule-1",
              "priority": 10,
              "browser": "com.google.Chrome.beta",
              "profile": "Profile 1",
              "new_window": true
            }
          ]
        }
        """)

        let config = makeManager().load()

        XCTAssertEqual(config.version, 2)
        XCTAssertEqual(config.defaultProfile, "Profile 1")
        XCTAssertEqual(config.rules.first?.profile, "Profile 1")
        XCTAssertEqual(config.hiddenBrowserIds, ["ai.perplexity.comet"])
    }

    // MARK: - Saving

    func testSaveWritesV2() throws {
        let manager = makeManager()
        _ = manager.load()

        let config = RoutingConfig(
            defaultBrowser: "com.google.Chrome",
            rules: [],
            defaultProfile: "Profile 1"
        )
        try manager.save(config)

        let text = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertTrue(text.contains("\"version\" : 2"))
        XCTAssertTrue(text.contains("\"defaultProfile\" : \"Profile 1\""))
    }

    func testSaveCreatesDirectoryWhenMissing() throws {
        let nested = directory.appendingPathComponent("deep/nested")
        let manager = ConfigManager(configDirectory: nested)

        try manager.save(RoutingConfig(defaultBrowser: "com.apple.Safari", rules: []))

        XCTAssertTrue(FileManager.default.fileExists(atPath: nested.appendingPathComponent("config.json").path))
    }

    func testSaveRoundTripsProfilesAndHiddenBrowsers() throws {
        let manager = makeManager()
        _ = manager.load()

        let rule = Rule(
            id: "rule-1",
            priority: 1,
            source: nil,
            domain: DomainMatch(pattern: "*.example.com"),
            browser: "org.mozilla.firefox",
            profile: "work",
            private: true,
            newWindow: true
        )
        try manager.save(RoutingConfig(
            defaultBrowser: "org.mozilla.firefox",
            rules: [rule],
            defaultProfile: "work",
            hiddenBrowsers: ["ai.perplexity.comet"]
        ))

        let reloaded = makeManager().load()

        XCTAssertEqual(reloaded.defaultProfile, "work")
        XCTAssertEqual(reloaded.rules.first?.profile, "work")
        XCTAssertEqual(reloaded.hiddenBrowserIds, ["ai.perplexity.comet"])
    }

    // MARK: - v1 backup

    func testFirstV2SaveBacksUpV1File() throws {
        try write("""
        {
          "version": 1,
          "defaultBrowser": "com.google.Chrome",
          "rules": []
        }
        """)

        let manager = makeManager()
        _ = manager.load()
        try manager.save(RoutingConfig(defaultBrowser: "com.google.Chrome", rules: []))

        let backup = directory.appendingPathComponent("config.json.v1.bak")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))

        // The backup keeps the original file's exact bytes.
        let backupText = try String(contentsOf: backup, encoding: .utf8)
        XCTAssertTrue(backupText.contains("\"version\": 1"))
        XCTAssertTrue(backupText.contains("com.google.Chrome"))
    }

    func testV1BackupIsNotOverwrittenOnLaterSaves() throws {
        try write("""
        { "version": 1, "defaultBrowser": "first", "rules": [] }
        """)

        let manager = makeManager()
        _ = manager.load()
        try manager.save(RoutingConfig(defaultBrowser: "second", rules: []))

        let backup = directory.appendingPathComponent("config.json.v1.bak")
        let firstBackup = try String(contentsOf: backup, encoding: .utf8)

        // A later save must not clobber the original v1 snapshot.
        try manager.save(RoutingConfig(defaultBrowser: "third", rules: []))
        let secondBackup = try String(contentsOf: backup, encoding: .utf8)

        XCTAssertEqual(firstBackup, secondBackup)
        XCTAssertTrue(secondBackup.contains("first"))
    }

    func testNoV1BackupWhenFileIsAlreadyV2() throws {
        try write("""
        { "version": 2, "defaultBrowser": "com.google.Chrome", "rules": [] }
        """)

        let manager = makeManager()
        _ = manager.load()
        try manager.save(RoutingConfig(defaultBrowser: "com.google.Chrome", rules: []))

        XCTAssertFalse(FileManager.default.fileExists(
            atPath: directory.appendingPathComponent("config.json.v1.bak").path
        ))
    }

    // MARK: - Corrupt file

    func testDecodeFailureReturnsEmptyConfigAndDoesNotOverwrite() throws {
        let original = "{ this is not json"
        try write(original)

        let manager = makeManager()
        let config = manager.load()

        XCTAssertTrue(config.rules.isEmpty)
        XCTAssertEqual(manager.lastLoadStatus, .corrupt)

        // The original file must be untouched.
        let text = try String(contentsOf: configURL, encoding: .utf8)
        XCTAssertEqual(text, original)
    }

    func testLoadDoesNotWriteABackup() throws {
        try write("{ broken")

        let manager = makeManager()
        _ = manager.load()

        // Backups are made on save, not on read.
        let contents = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(contents, ["config.json"])
    }

    func testSaveRefusesToOverwriteCorruptFile() throws {
        let original = "{ broken"
        try write(original)

        let manager = makeManager()
        _ = manager.load()

        XCTAssertThrowsError(try manager.save(RoutingConfig(defaultBrowser: "com.apple.Safari", rules: []))) { error in
            guard case ConfigManager.SaveError.unreadableConfig(.corrupt) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        // Neither the file nor a backup was touched.
        XCTAssertEqual(try String(contentsOf: configURL, encoding: .utf8), original)
        let contents = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(contents, ["config.json"])
    }

    func testExplicitSaveOverCorruptFileBacksUpFirst() throws {
        try write("{ broken")

        let manager = makeManager()
        _ = manager.load()
        try manager.save(
            RoutingConfig(defaultBrowser: "com.apple.Safari", rules: []),
            allowOverwriteOfUnreadable: true
        )

        let backup = try firstBackup(matching: "config.json.corrupt-")
        XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), "{ broken")

        let reloaded = makeManager().load()
        XCTAssertEqual(reloaded.defaultBrowser, "com.apple.Safari")
    }

    func testBackupUsesTimestampedNameAndNeverClobbers() throws {
        try write("{ broken")

        let manager = makeManager()
        _ = manager.load()
        try manager.save(
            RoutingConfig(defaultBrowser: "first", rules: []),
            allowOverwriteOfUnreadable: true
        )
        let firstBackupURL = try firstBackup(matching: "config.json.corrupt-")

        // A second unreadable save must not replace the first backup.
        try write("{ broken again")
        let second = makeManager()
        _ = second.load()
        try second.save(
            RoutingConfig(defaultBrowser: "second", rules: []),
            allowOverwriteOfUnreadable: true
        )

        let backups = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("config.json.corrupt-") && $0.hasSuffix(".bak") }
        XCTAssertEqual(backups.count, 2, "Expected two distinct backups, got \(backups)")

        XCTAssertEqual(try String(contentsOf: firstBackupURL, encoding: .utf8), "{ broken")
    }

    func testBackupNameMatchesTimestampPattern() throws {
        try write("{ broken")

        let manager = makeManager()
        _ = manager.load()
        try manager.save(
            RoutingConfig(defaultBrowser: "x", rules: []),
            allowOverwriteOfUnreadable: true
        )

        let backups = try FileManager.default.contentsOfDirectory(atPath: directory.path)
            .filter { $0.hasPrefix("config.json.corrupt-") && $0.hasSuffix(".bak") }
        XCTAssertEqual(backups.count, 1)
        // config.json.corrupt-yyyyMMdd-HHmmss.bak
        let name = try XCTUnwrap(backups.first)
        let stamp = name
            .replacingOccurrences(of: "config.json.corrupt-", with: "")
            .replacingOccurrences(of: ".bak", with: "")
        XCTAssertEqual(stamp.count, 15, "Unexpected timestamp '\(stamp)'")
        XCTAssertEqual(stamp.filter { $0 == "-" }.count, 1)
        XCTAssertTrue(stamp.allSatisfy { $0.isNumber || $0 == "-" })
    }

    // MARK: - Unknown version

    func testUnknownVersionDoesNotOverwriteFile() throws {
        let original = """
        { "version": 99, "defaultBrowser": "future", "rules": [] }
        """
        try write(original)

        let manager = makeManager()
        let config = manager.load()

        XCTAssertEqual(manager.lastLoadStatus, .unsupportedVersion)
        XCTAssertNotEqual(config.defaultBrowser, "future")

        // Nothing may be written while running with the fallback config.
        XCTAssertEqual(try String(contentsOf: configURL, encoding: .utf8), original)
        let contents = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        XCTAssertEqual(contents, ["config.json"])
    }

    func testSaveRefusesToOverwriteUnknownVersion() throws {
        let original = """
        { "version": 99, "defaultBrowser": "future", "rules": [] }
        """
        try write(original)

        let manager = makeManager()
        _ = manager.load()

        XCTAssertThrowsError(try manager.save(RoutingConfig(defaultBrowser: "com.apple.Safari", rules: []))) { error in
            guard case ConfigManager.SaveError.unreadableConfig(.unsupportedVersion) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        XCTAssertEqual(try String(contentsOf: configURL, encoding: .utf8), original)
    }

    func testExplicitSaveOverUnknownVersionBacksUpFirst() throws {
        let original = """
        { "version": 99, "defaultBrowser": "future", "rules": [] }
        """
        try write(original)

        let manager = makeManager()
        _ = manager.load()
        try manager.save(
            RoutingConfig(defaultBrowser: "com.apple.Safari", rules: []),
            allowOverwriteOfUnreadable: true
        )

        let backup = try firstBackup(matching: "config.json.corrupt-")
        XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), original)
    }

    func testSaveSucceedsNormallyWithoutTheOverrideFlag() throws {
        let manager = makeManager()
        _ = manager.load()

        // A readable (or absent) file needs no override.
        try manager.save(RoutingConfig(defaultBrowser: "com.apple.Safari", rules: []))

        XCTAssertEqual(makeManager().load().defaultBrowser, "com.apple.Safari")
    }

    // MARK: - Version decoding (B13)

    func testVersionOneIsSupported() {
        let config = RoutingConfig(defaultBrowser: "x", rules: [])
        XCTAssertTrue(config.isSupportedVersion)
    }

    func testFutureVersionIsNotSupported() throws {
        let json = #"{ "version": 3, "defaultBrowser": "x", "rules": [] }"#
        let config = try JSONDecoder().decode(RoutingConfig.self, from: Data(json.utf8))
        XCTAssertFalse(config.isSupportedVersion)
    }

    func testZeroVersionIsNotSupported() throws {
        let json = #"{ "version": 0, "defaultBrowser": "x", "rules": [] }"#
        let config = try JSONDecoder().decode(RoutingConfig.self, from: Data(json.utf8))
        XCTAssertFalse(config.isSupportedVersion)
    }

    // MARK: - Thread safety

    func testLastLoadStatusIsThreadSafe() throws {
        try write(#"{ "version": 1, "defaultBrowser": "x", "rules": [] }"#)

        let manager = makeManager()
        let group = DispatchGroup()
        let iterations = 200

        for _ in 0 ..< iterations {
            group.enter()
            DispatchQueue.global().async {
                _ = manager.load()
                _ = manager.lastLoadStatus
                group.leave()
            }
        }

        let result = group.wait(timeout: .now() + 30)
        XCTAssertEqual(result, .success)
        // Every concurrent load of a valid v1 file reports the same status.
        XCTAssertEqual(manager.lastLoadStatus, .ok)
    }

    func testConcurrentLoadAndSaveDoesNotCorruptTheFile() {
        let manager = makeManager()
        _ = manager.load()

        let group = DispatchGroup()
        for index in 0 ..< 20 {
            group.enter()
            DispatchQueue.global().async {
                let config = RoutingConfig(defaultBrowser: "browser-\(index)", rules: [])
                try? manager.save(config)
                group.leave()
            }
        }

        XCTAssertEqual(group.wait(timeout: .now() + 30), .success)

        // Whatever won, the file must still be readable.
        let reloaded = makeManager().load()
        XCTAssertTrue(reloaded.defaultBrowser.hasPrefix("browser-"))
    }
}
