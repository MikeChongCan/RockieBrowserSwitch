import SwiftUI

struct RuleRow: View {
    @Binding var rule: RuleItem
    let apps: [AppInfo]
    let browsers: [BrowserInfo]
    /// Profiles for the currently selected browser; empty when unsupported.
    let profiles: [BrowserProfile]
    let profileAccessDenied: Bool
    let profileExists: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onDelete: () -> Void

    private var selectedBrowser: BrowserInfo? {
        browsers.first { $0.bundleId == rule.browser }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                reorderButtons
                appPicker
                patternField
                arrow
                browserPicker
                if showsProfilePicker {
                    profilePicker
                }
                optionButtons
                Spacer()
                deleteButton
            }

            if let message = warningMessage {
                Text(message)
                    .font(.caption)
                    .foregroundColor(.orange)
                    .padding(.leading, 22)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(nsColor: .separatorColor), lineWidth: 1)
        )
    }

    private var showsProfilePicker: Bool {
        selectedBrowser?.supportsProfiles == true && !profiles.isEmpty
    }

    private var warningMessage: String? {
        guard selectedBrowser?.supportsProfiles == true, rule.profile != nil, !profileExists, !profileAccessDenied else {
            return nil
        }
        return "Profile not found, the default profile will be used"
    }

    private var optionButtons: some View {
        HStack(spacing: 4) {
            Button {
                rule.isPrivate.toggle()
            } label: {
                Image(systemName: rule.isPrivate ? "eye.slash.fill" : "eye.slash")
                    .font(.system(size: 11))
                    .foregroundColor(privateColor)
            }
            .buttonStyle(.plain)
            .disabled(!supportsPrivate)
            .help(supportsPrivate ? "Private/Incognito mode" : "This browser does not support private mode")

            Button {
                rule.newWindow.toggle()
            } label: {
                Image(systemName: rule.newWindow ? "macwindow.badge.plus" : "macwindow")
                    .font(.system(size: 11))
                    .foregroundColor(newWindowColor)
            }
            .buttonStyle(.plain)
            .disabled(!supportsNewWindow)
            .help(supportsNewWindow ? "Open in new window" : "This browser does not support new windows")
        }
    }

    private var supportsPrivate: Bool {
        selectedBrowser?.supportsPrivate ?? false
    }

    private var supportsNewWindow: Bool {
        selectedBrowser?.supportsNewWindow ?? false
    }

    private var privateColor: Color {
        guard supportsPrivate else { return .secondary.opacity(0.2) }
        return rule.isPrivate ? .purple : .secondary.opacity(0.4)
    }

    private var newWindowColor: Color {
        guard supportsNewWindow else { return .secondary.opacity(0.2) }
        return rule.newWindow ? .blue : .secondary.opacity(0.4)
    }

    private var reorderButtons: some View {
        VStack(spacing: 2) {
            Button(action: onMoveUp) {
                Image(systemName: "chevron.up")
                    .font(.system(size: 9, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundColor(canMoveUp ? .secondary : .secondary.opacity(0.3))
            .disabled(!canMoveUp)

            Button(action: onMoveDown) {
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .medium))
            }
            .buttonStyle(.plain)
            .foregroundColor(canMoveDown ? .secondary : .secondary.opacity(0.3))
            .disabled(!canMoveDown)
        }
    }

    private var appPicker: some View {
        Picker("", selection: Binding(
            get: { rule.appName ?? "__any__" },
            set: { rule.appName = $0 == "__any__" ? nil : $0 }
        )) {
            Text("Any app").tag("__any__")
            Divider()
            ForEach(apps) { app in
                HStack(spacing: 6) {
                    if let icon = app.icon {
                        Image(nsImage: icon)
                    }
                    Text(app.name)
                }
                .tag(app.name)
            }
        }
        .labelsHidden()
        .frame(width: 110)
    }

    private var patternField: some View {
        TextField("*", text: Binding(
            get: { rule.urlPattern },
            set: { rule.urlPattern = $0 }
        ))
        .textFieldStyle(.roundedBorder)
        .frame(width: 100)
    }

    private var arrow: some View {
        Image(systemName: "arrow.right")
            .font(.system(size: 10, weight: .medium))
            .foregroundColor(.secondary.opacity(0.4))
    }

    private var browserPicker: some View {
        Picker("", selection: Binding(
            get: { rule.browser },
            set: { browser in
                guard browser != rule.browser else { return }
                var updatedRule = rule
                updatedRule.browser = browser
                updatedRule.profile = nil
                rule = updatedRule
            }
        )) {
            ForEach(browsers) { browser in
                HStack(spacing: 6) {
                    if let icon = browser.icon {
                        Image(nsImage: icon)
                    }
                    Text(browser.name)
                }
                .tag(browser.bundleId)
            }
        }
        .labelsHidden()
        .frame(width: 100)
    }

    private var profilePicker: some View {
        Picker("", selection: Binding(
            get: { rule.profile ?? "__default__" },
            set: { rule.profile = $0 == "__default__" ? nil : $0 }
        )) {
            Text("Default").tag("__default__")
            Divider()
            ForEach(profiles) { profile in
                Text(profile.displayName).tag(profile.id)
            }
            if !profileExists, let current = rule.profile {
                Text("\(current) (unavailable)").tag(current)
            }
        }
        .labelsHidden()
        .frame(width: 100)
        .help("Browser profile")
    }

    private var deleteButton: some View {
        Button(action: onDelete) {
            Image(systemName: "xmark")
                .font(.system(size: 9, weight: .medium))
                .foregroundColor(.secondary)
        }
        .buttonStyle(.plain)
        .opacity(0.5)
    }
}
