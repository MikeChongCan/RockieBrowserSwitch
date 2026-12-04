import SwiftUI

/// Discovered browsers, each with a "Hide this app" control.
///
/// Split out of `SettingsView` to keep both types within the lint limits.
struct BrowserListSection: View {
    let browsers: [BrowserInfo]
    let hiddenBrowsers: Set<String>
    let browsersWithDeniedProfileAccess: Set<String>
    let onRefresh: () -> Void
    let onToggleHidden: (String, Bool) -> Void
    @State private var profileImportError = ""

    var body: some View {
        SettingsSection(title: "BROWSERS", subtitle: "Discovered apps that can open links") {
            Button("Refresh Browsers", systemImage: "arrow.clockwise", action: onRefresh)
            if browsersWithDeniedProfileAccess.contains(where: ProfileDiscovery.canImportProfiles(for:)) {
                Text("To load or update Chrome profiles, click Load Profiles next to the browser and open its data folder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !otherBlockedProfileBrowserNames.isEmpty {
                Text("macOS blocked profile access for \(otherBlockedProfileBrowserNames). Allow access in System Settings > Privacy & Security > Files & Folders, then click Refresh Browsers.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if browsers.isEmpty {
                HStack {
                    Text("No browsers found")
                        .foregroundStyle(.secondary)
                        .font(.callout)
                    Spacer()
                }
                .padding(.vertical, 6)
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(browsers) { browser in
                        row(for: browser)
                    }
                }
            }
        }
        .alert("Couldn’t Load Profiles", isPresented: Binding(
            get: { !profileImportError.isEmpty },
            set: { if !$0 { profileImportError = "" } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(profileImportError)
        }
    }

    private var otherBlockedProfileBrowserNames: String {
        browsers.filter {
            browsersWithDeniedProfileAccess.contains($0.bundleId) && !ProfileDiscovery.canImportProfiles(for: $0.bundleId)
        }.map(\.name).joined(separator: ", ")
    }

    private func row(for browser: BrowserInfo) -> some View {
        HStack(spacing: 8) {
            if let icon = browser.icon {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: 16, height: 16)
            }

            Text(browser.name)
                .font(.callout)

            Text(browser.channel.isEmpty ? browser.family.displayName : browser.channel)
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()

            if ProfileDiscovery.canImportProfiles(for: browser.bundleId) {
                Button("Load Profiles…") {
                    loadProfiles(for: browser)
                }
                .accessibilityLabel("Load \(browser.name) Profiles")
                .controlSize(.small)
            }

            Toggle("Hide this app", isOn: Binding(
                get: { hiddenBrowsers.contains(browser.bundleId) },
                set: { onToggleHidden(browser.bundleId, $0) }
            ))
            .toggleStyle(.checkbox)
            .font(.caption)
        }
    }

    private func loadProfiles(for browser: BrowserInfo) {
        guard let descriptor = BrowserLauncher.descriptor(for: browser.bundleId),
              let folder = descriptor.profileDirectoryURL() else { return }
        let panel = NSOpenPanel()
        panel.title = "Load \(browser.name) Profiles"
        panel.message = "Open the \(folder.lastPathComponent) data folder to load profile names."
        panel.directoryURL = folder
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        guard panel.runModal() == .OK, let selectedFolder = panel.url else { return }

        do {
            try ProfileDiscovery.importProfiles(from: selectedFolder, for: descriptor, expectedFolder: folder)
            onRefresh()
        } catch {
            profileImportError = error.localizedDescription
        }
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    var subtitle: String?
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption)
                    .fontWeight(.medium)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)

                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            content()
        }
    }
}

/// CONFIG row: open the config folder, show save status, reload.
struct ConfigSectionView: View {
    let status: String
    let hasError: Bool
    let onReload: () -> Void
    @State private var copiedPrompt = false

    var body: some View {
        SettingsSection(title: "CONFIG") {
            HStack(spacing: 12) {
                Button {
                    NSWorkspace.shared.open(ConfigManager.shared.configDirectoryURL)
                } label: {
                    Label("Open Config Folder", systemImage: "folder")
                }

                Button {
                    let clipboard = NSPasteboard.general
                    clipboard.clearContents()
                    copiedPrompt = clipboard.setString(Self.rulesPrompt, forType: .string)
                } label: {
                    Label(copiedPrompt ? "Prompt Copied" : "Copy AI Prompt", systemImage: "doc.on.doc")
                }
                .help("Copy instructions for editing routing rules with an AI coding assistant")

                Spacer()

                if !status.isEmpty {
                    HStack(spacing: 4) {
                        if status == "Saved" {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 10))
                                .foregroundColor(.green)
                        }
                        Text(status)
                            .font(.caption)
                            .foregroundColor(hasError ? .red : (status == "Saved" ? .green : .secondary))
                            .lineLimit(1)
                    }
                }

                Button("Reload", action: onReload)
            }
        }
    }

    private static let rulesPrompt = """
    Edit my RockieBrowserSwitch routing rules in ~/.config/browserclutch/config.json.
    Read the existing JSON first. If you cannot access the file, ask me to paste it.
    Apply only the changes I ask for. Preserve unrelated rules, existing IDs, top-level settings and the schema version.
    Use unique string IDs for new rules. Higher integer priority wins; ties follow file order.
    Each rule requires a browser bundle ID and at least one matcher: source, domain, or both.
    Match both when both are set. Source accepts bundle_id, name, or a regular expression in pattern.
    Domain matches the URL host and accepts exact, a glob in pattern, or contains. Use one of these per rule.
    Optional keys: profile (profile ID), private (boolean), and new_window (boolean).
    Chrome uses com.google.Chrome. Chrome Beta uses com.google.Chrome.beta. Use the chosen channel’s profile
    directory name (for example, Default or Profile 1). Ask for the ID if it is unknown.
    Validate the result as JSON and summarize the changes. If you cannot edit the file, return the complete revised JSON.
    After saving, ask me to click Reload in RockieBrowserSwitch Settings.

    Changes I want:
    """
}

/// STATUS row: whether RockieBrowserSwitch is the system default browser.
struct StatusSectionView: View {
    let isDefault: Bool
    let onRefresh: () -> Void

    var body: some View {
        SettingsSection(title: "STATUS") {
            HStack(spacing: 8) {
                if isDefault {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text("RockieBrowserSwitch is your default browser")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(.orange)
                    Text("Not set as default browser")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Open Settings...") {
                        DefaultBrowser.openSettings()
                    }
                    Button(action: onRefresh) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                }
                Spacer()
            }
        }
    }
}
