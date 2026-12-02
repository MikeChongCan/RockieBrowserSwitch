import SwiftUI

/// Discovered browsers, each with a "Hide this app" control.
///
/// Split out of `SettingsView` to keep both types within the lint limits.
struct BrowserListSection: View {
    let browsers: [BrowserInfo]
    let hiddenBrowsers: Set<String>
    let onToggleHidden: (String, Bool) -> Void

    var body: some View {
        SettingsSection(title: "BROWSERS", subtitle: "Discovered apps that can open links") {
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

            Toggle("Hide this app", isOn: Binding(
                get: { hiddenBrowsers.contains(browser.bundleId) },
                set: { onToggleHidden(browser.bundleId, $0) }
            ))
            .toggleStyle(.checkbox)
            .font(.caption)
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

    var body: some View {
        SettingsSection(title: "CONFIG") {
            HStack(spacing: 12) {
                Button {
                    NSWorkspace.shared.open(ConfigManager.shared.configDirectoryURL)
                } label: {
                    Label("Open Config Folder", systemImage: "folder")
                }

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
