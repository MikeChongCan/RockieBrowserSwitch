import SwiftUI

struct MenuBarView: View {
    @ObservedObject var updaterViewModel: UpdaterViewModel
    @Environment(\.openSettings) private var openSettings
    @State private var currentDefault = ConfigManager.shared.load().defaultBrowser
    @State private var browsers: [BrowserInfo] = []

    private let log = Logger.shared

    var body: some View {
        content
            .onAppear(perform: refresh)
            .onReceive(NotificationCenter.default.publisher(for: .browserInventoryDidChange)) { _ in
                refresh()
            }
    }

    @ViewBuilder
    private var content: some View {
        if !DefaultBrowser.isSet {
            Button("Set as Default Browser...") {
                DefaultBrowser.openSettings()
            }
            Divider()
        }

        Text("Default Browser")
            .font(.caption)
            .foregroundColor(.secondary)

        ForEach(browsers) { browser in
            let selected = browser.bundleId == currentDefault
            if let icon = browser.icon {
                Button(
                    action: { select(browser.bundleId) },
                    label: {
                        Image(nsImage: icon)
                        Text(browser.name + (selected ? "  ✓" : ""))
                    }
                )
            } else {
                Button(browser.name + (selected ? "  ✓" : "")) {
                    select(browser.bundleId)
                }
            }
        }

        Divider()

        Button("Settings...") {
            openSettings()
            NSApp.activate(ignoringOtherApps: true)
        }
        .keyboardShortcut(",", modifiers: .command)

        Button("Check for Updates...") {
            updaterViewModel.checkForUpdates()
        }
        .disabled(!updaterViewModel.canCheckForUpdates)

        Divider()

        Button("Quit") {
            NSApp.terminate(nil)
        }
        .keyboardShortcut("q", modifiers: .command)
    }

    /// Rescan whenever the menu opens so a freshly installed browser appears
    /// without restarting (design 3.6).
    private func refresh() {
        let config = ConfigManager.shared.load()
        currentDefault = config.defaultBrowser
        let hidden = config.hiddenBrowserIds

        DispatchQueue.global(qos: .userInitiated).async {
            BrowserDetector.refreshDescriptors()
            let detected = BrowserDetector.detect(hiddenBundleIds: hidden)
            DispatchQueue.main.async {
                browsers = detected
            }
        }
    }

    /// Quick switch clears `defaultProfile`, because that profile belonged to
    /// the previous default browser. Bug B3: this also goes through
    /// `ConfigManager.save` instead of writing the file directly.
    ///
    /// A failed save is logged and skipped: the menu keeps showing the previous
    /// default rather than pretending the switch succeeded.
    private func select(_ bundleId: String) {
        let config = ConfigManager.shared.load()
        let updated = RoutingConfig(
            defaultBrowser: bundleId,
            rules: config.rules,
            defaultProfile: nil,
            hiddenBrowsers: config.hiddenBrowsers
        )

        do {
            try ConfigManager.shared.save(updated)
        } catch {
            log.error("Could not switch default browser to '\(bundleId)': \(error.localizedDescription)")
            return
        }

        currentDefault = bundleId
        NotificationCenter.default.post(name: .configDidChange, object: nil)
    }
}
