@testable import BrowserClutch
import XCTest

/// `BrowserLauncher` keeps the last full scan so a click does not rescan
/// `/Applications`, and hiding never affects launching.
final class BrowserLauncherCacheTests: XCTestCase {
    override func setUp() {
        super.setUp()
        BrowserLauncher.updateDescriptorCache([])
    }

    override func tearDown() {
        BrowserLauncher.updateDescriptorCache([])
        super.tearDown()
    }

    private func descriptor(_ bundleId: String, name: String = "Browser") -> BrowserDescriptor {
        BrowserDescriptor(
            bundleId: bundleId,
            displayName: name,
            family: .chromium,
            privateFlag: "--incognito",
            newWindowFlag: "--new-window",
            profileDataDir: "Some/Dir",
            appURL: URL(fileURLWithPath: "/Applications/\(name).app"),
            channel: ""
        )
    }

    func testCacheStartsEmpty() {
        XCTAssertTrue(BrowserLauncher.cachedDescriptors().isEmpty)
    }

    func testUpdateReplacesTheCache() {
        let first = descriptor("com.example.one", name: "One")
        BrowserLauncher.updateDescriptorCache([first])

        XCTAssertEqual(BrowserLauncher.cachedDescriptors().map(\.bundleId), ["com.example.one"])

        let second = descriptor("com.example.two", name: "Two")
        BrowserLauncher.updateDescriptorCache([second])

        XCTAssertEqual(BrowserLauncher.cachedDescriptors().map(\.bundleId), ["com.example.two"])
    }

    func testCachedLookupFindsAKnownBundleId() {
        let chrome = descriptor("com.google.Chrome", name: "Chrome")
        BrowserLauncher.updateDescriptorCache([chrome])

        let found = BrowserLauncher.cachedDescriptors().first { $0.bundleId == "com.google.Chrome" }

        XCTAssertEqual(found?.displayName, "Chrome")
        XCTAssertEqual(found?.appURL.path, "/Applications/Chrome.app")
    }

    func testHiddenBrowsersStayInTheCacheAndRemainLaunchable() {
        // Hiding is UI-only: the scan keeps the descriptor, so a rule that
        // targets a hidden browser still resolves.
        let chrome = descriptor("com.google.Chrome", name: "Chrome")
        BrowserLauncher.updateDescriptorCache([chrome])

        // The UI filter would drop it...
        let visible = BrowserDetector.detect(hiddenBundleIds: ["com.google.Chrome"])
        XCTAssertFalse(visible.contains { $0.bundleId == "com.google.Chrome" })

        // ...but the launch cache still has it.
        XCTAssertTrue(BrowserLauncher.cachedDescriptors().contains { $0.bundleId == "com.google.Chrome" })
    }

    func testConcurrentCacheAccessIsSafe() {
        let group = DispatchGroup()
        for index in 0 ..< 200 {
            group.enter()
            DispatchQueue.global().async {
                BrowserLauncher.updateDescriptorCache([self.descriptor("com.example.\(index)")])
                _ = BrowserLauncher.cachedDescriptors()
                group.leave()
            }
        }

        XCTAssertEqual(group.wait(timeout: .now() + 30), .success)
    }
}
