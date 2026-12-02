@testable import BrowserClutch
import XCTest

final class LaunchArgumentBuilderTests: XCTestCase {
    private let url = URL(string: "https://example.com/path?q=1")!

    private func descriptor(
        family: BrowserFamily,
        privateFlag: String? = nil,
        newWindowFlag: String? = nil,
        profileDataDir: String? = nil,
        name: String = "Example"
    ) -> BrowserDescriptor {
        BrowserDescriptor(
            bundleId: "com.example.browser",
            displayName: name,
            family: family,
            privateFlag: privateFlag,
            newWindowFlag: newWindowFlag,
            profileDataDir: profileDataDir,
            appURL: URL(fileURLWithPath: "/Applications/\(name).app"),
            channel: ""
        )
    }

    private func chrome(
        privateFlag: String? = "--incognito",
        newWindowFlag: String? = "--new-window"
    ) -> BrowserDescriptor {
        descriptor(
            family: .chromium,
            privateFlag: privateFlag,
            newWindowFlag: newWindowFlag,
            profileDataDir: "Google/Chrome",
            name: "Chrome"
        )
    }

    private func firefox() -> BrowserDescriptor {
        descriptor(
            family: .gecko,
            privateFlag: "-private-window",
            newWindowFlag: "-new-window",
            profileDataDir: "Firefox",
            name: "Firefox"
        )
    }

    private func options(profile: String? = nil, private: Bool = false, newWindow: Bool = false) -> LaunchOptions {
        LaunchOptions(browser: "com.example.browser", profile: profile, private: `private`, newWindow: newWindow)
    }

    // MARK: - Chromium

    func testChromiumPlainOpenOnlyCarriesURL() {
        let args = LaunchArgumentBuilder.arguments(descriptor: chrome(), options: options(), url: url)
        XCTAssertEqual(args, [url.absoluteString])
    }

    func testChromiumProfileArgument() {
        let args = LaunchArgumentBuilder.arguments(
            descriptor: chrome(),
            options: options(profile: "Profile 1"),
            url: url
        )

        // One argv element, no shell quoting.
        XCTAssertEqual(args, ["--profile-directory=Profile 1", url.absoluteString])
    }

    func testChromiumPrivateArgument() {
        let args = LaunchArgumentBuilder.arguments(descriptor: chrome(), options: options(private: true), url: url)
        XCTAssertEqual(args, ["--incognito", url.absoluteString])
    }

    func testChromiumNewWindowArgument() {
        let args = LaunchArgumentBuilder.arguments(descriptor: chrome(), options: options(newWindow: true), url: url)
        XCTAssertEqual(args, ["--new-window", url.absoluteString])
    }

    func testChromiumCombinesProfilePrivateAndNewWindow() {
        let args = LaunchArgumentBuilder.arguments(
            descriptor: chrome(),
            options: options(profile: "Default", private: true, newWindow: true),
            url: url
        )

        XCTAssertEqual(
            args,
            ["--profile-directory=Default", "--incognito", "--new-window", url.absoluteString]
        )
    }

    func testChromiumProfileArgumentOmittedWhenBrowserHasNoProfileSupport() {
        let arc = descriptor(family: .chromium, privateFlag: nil, newWindowFlag: nil, profileDataDir: nil, name: "Arc")
        let args = LaunchArgumentBuilder.arguments(descriptor: arc, options: options(profile: "Default"), url: url)

        XCTAssertEqual(args, [url.absoluteString])
    }

    func testChromiumDegradesWhenPrivateUnsupported() {
        let noFlags = descriptor(family: .chromium, profileDataDir: "X", name: "NoFlags")
        let args = LaunchArgumentBuilder.arguments(descriptor: noFlags, options: options(private: true), url: url)

        XCTAssertEqual(args, [url.absoluteString])
    }

    func testChromiumDegradesWhenNewWindowUnsupported() {
        let noFlags = descriptor(family: .chromium, profileDataDir: "X", name: "NoFlags")
        let args = LaunchArgumentBuilder.arguments(descriptor: noFlags, options: options(newWindow: true), url: url)

        XCTAssertEqual(args, [url.absoluteString])
    }

    func testChromiumUsesEdgePrivateFlag() {
        let edge = descriptor(
            family: .chromium,
            privateFlag: "--inprivate",
            newWindowFlag: "--new-window",
            profileDataDir: "Microsoft Edge",
            name: "Edge"
        )
        let args = LaunchArgumentBuilder.arguments(descriptor: edge, options: options(private: true), url: url)

        XCTAssertEqual(args, ["--inprivate", url.absoluteString])
    }

    func testChromiumUsesOperaPrivateFlag() {
        let opera = descriptor(
            family: .chromium,
            privateFlag: "--private",
            newWindowFlag: "--new-window",
            name: "Opera"
        )
        let args = LaunchArgumentBuilder.arguments(descriptor: opera, options: options(private: true), url: url)

        XCTAssertEqual(args, ["--private", url.absoluteString])
    }

    func testChromiumURLIsAlwaysLast() {
        let args = LaunchArgumentBuilder.arguments(
            descriptor: chrome(),
            options: options(profile: "Default", private: true, newWindow: true),
            url: url
        )
        XCTAssertEqual(args.last, url.absoluteString)
    }

    // MARK: - Gecko

    func testGeckoPlainOpenOnlyCarriesURL() {
        let args = LaunchArgumentBuilder.arguments(descriptor: firefox(), options: options(), url: url)
        XCTAssertEqual(args, [url.absoluteString])
    }

    func testGeckoProfileAddsNameAndNoRemote() {
        let args = LaunchArgumentBuilder.arguments(
            descriptor: firefox(),
            options: options(profile: "default-release"),
            url: url
        )

        XCTAssertEqual(args, ["-P", "default-release", "-no-remote", url.absoluteString])
    }

    func testGeckoProfileNameIsASeparateArgument() {
        // The profile name must not be quoted or merged into one argv element.
        let args = LaunchArgumentBuilder.arguments(
            descriptor: firefox(),
            options: options(profile: "My Profile"),
            url: url
        )

        XCTAssertEqual(args[0], "-P")
        XCTAssertEqual(args[1], "My Profile")
        XCTAssertFalse(args.contains { $0.contains("\"") })
    }

    func testGeckoPrivateArgument() {
        let args = LaunchArgumentBuilder.arguments(descriptor: firefox(), options: options(private: true), url: url)
        XCTAssertEqual(args, ["-private-window", url.absoluteString])
    }

    func testGeckoNewWindowArgument() {
        let args = LaunchArgumentBuilder.arguments(descriptor: firefox(), options: options(newWindow: true), url: url)
        XCTAssertEqual(args, ["-new-window", url.absoluteString])
    }

    func testGeckoCombinesAll() {
        let args = LaunchArgumentBuilder.arguments(
            descriptor: firefox(),
            options: options(profile: "work", private: true, newWindow: true),
            url: url
        )

        XCTAssertEqual(args, ["-P", "work", "-no-remote", "-private-window", "-new-window", url.absoluteString])
    }

    func testGeckoOmitsNoRemoteWithoutProfile() {
        let args = LaunchArgumentBuilder.arguments(descriptor: firefox(), options: options(private: true), url: url)
        XCTAssertFalse(args.contains("-no-remote"))
    }

    func testGeckoProfileWithoutProfileSupportIsIgnored() {
        let zen = descriptor(
            family: .gecko,
            privateFlag: "-private-window",
            newWindowFlag: "-new-window",
            profileDataDir: nil,
            name: "Zen"
        )
        let args = LaunchArgumentBuilder.arguments(descriptor: zen, options: options(profile: "Default"), url: url)

        XCTAssertEqual(args, [url.absoluteString])
    }

    // MARK: - WebKit

    func testSafariHasNoArguments() {
        let safari = descriptor(family: .webkitSafari, name: "Safari")
        let args = LaunchArgumentBuilder.arguments(
            descriptor: safari,
            options: options(profile: "Default", private: true, newWindow: true),
            url: url
        )

        XCTAssertTrue(args.isEmpty)
    }

    func testOtherWebKitHasNoArguments() {
        let orion = descriptor(family: .webkitOther, name: "Orion")
        let args = LaunchArgumentBuilder.arguments(descriptor: orion, options: options(newWindow: true), url: url)

        XCTAssertTrue(args.isEmpty)
    }

    // MARK: - URL handling

    func testURLWithQueryAndFragmentIsPreservedVerbatim() throws {
        let complex = try XCTUnwrap(URL(string: "https://example.com/a/b?x=1&y=%20#frag"))
        let args = LaunchArgumentBuilder.arguments(descriptor: chrome(), options: options(), url: complex)

        XCTAssertEqual(args, [complex.absoluteString])
    }
}
