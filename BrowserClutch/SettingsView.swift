import ServiceManagement
import SwiftUI

struct WindowAccessor: NSViewRepresentable {
    let title: String

    func makeNSView(context _: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.title = title
            window.titleVisibility = .visible
            window.titlebarAppearsTransparent = false
            window.styleMask.insert(.titled)
            window.toolbar = nil
        }
        return view
    }

    func updateNSView(_: NSView, context _: Context) {}
}

struct SettingsView: View {
    private static let discoveryQueue = DispatchQueue(label: "com.rockiestar.RockieBrowserSwitch.settings-discovery", qos: .userInitiated)
    @State private var defaultBrowser = ""
    @State private var defaultProfile: String?
    @State private var rules: [RuleItem] = []
    @State private var status = ""
    @State private var hasError = false
    @State private var browsers: [BrowserInfo] = []
    @State private var apps: [AppInfo] = []
    @State private var hiddenBrowsers: Set<String> = []
    @State private var profilesByBrowser: [String: [BrowserProfile]] = [:]
    @State private var browsersWithDeniedProfileAccess: Set<String> = []
    @State private var isDefault = true
    @State private var launchAtLogin = false
    @State private var hideIcon = false
    @State private var isLoading = true

    var body: some View {
        VStack(spacing: 0) {
            warningBanner
            scrollContent
            Divider()
            quitSection
        }
        .background(WindowAccessor(title: "RockieBrowserSwitch"))
        .frame(width: 540, height: 520)
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: .browserInventoryDidChange)) { _ in
            // An app was installed or removed: rescan without touching config.
            reloadDiscovery()
        }
        .onChange(of: defaultBrowser) { _, _ in autosave() }
        .onChange(of: defaultProfile) { _, _ in autosave() }
        .onChange(of: rules) { _, _ in autosave() }
    }

    @ViewBuilder
    private var warningBanner: some View {
        if !isDefault {
            HStack(spacing: 8) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundColor(.orange)
                Text("RockieBrowserSwitch is not set as your default browser")
                    .font(.callout)
                Spacer()
                Button("Set as Default...") {
                    DefaultBrowser.openSettings()
                }
                .buttonStyle(.link)
                Button(action: refresh) {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.orange.opacity(0.1))
        }
    }

    private var scrollContent: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 12) {
                optionsRow
                Divider()
                defaultBrowserSection
                Divider()
                browsersSection
                Divider()
                rulesSection
                Divider()
                ConfigSectionView(status: status, hasError: hasError, onReload: reloadAll)
                Divider()
                StatusSectionView(isDefault: isDefault, onRefresh: refresh)
                Spacer(minLength: 12)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
    }

    private var optionsRow: some View {
        HStack(spacing: 24) {
            Toggle("Open at Login", isOn: $launchAtLogin)
                .toggleStyle(.checkbox)
                .onChange(of: launchAtLogin) { _, value in
                    setLaunchAtLogin(value)
                }

            Toggle("Hide Menu Bar Icon", isOn: $hideIcon)
                .toggleStyle(.checkbox)
                .onChange(of: hideIcon) { _, value in
                    setHideIcon(value)
                }

            Spacer()
        }
    }

    private var defaultBrowserSection: some View {
        SettingsSection(title: "DEFAULT BROWSER") {
            HStack(spacing: 12) {
                Picker("", selection: Binding(
                    get: { defaultBrowser },
                    set: { browser in
                        guard browser != defaultBrowser else { return }
                        defaultProfile = nil
                        defaultBrowser = browser
                    }
                )) {
                    ForEach(browsers) { browser in
                        HStack(spacing: 8) {
                            if let icon = browser.icon {
                                Image(nsImage: icon)
                            }
                            Text(browser.name)
                        }
                        .tag(browser.bundleId)
                    }
                }
                .labelsHidden()
                .fixedSize()

                if !defaultBrowserProfiles.isEmpty {
                    Picker("", selection: Binding(
                        get: { defaultProfile ?? "__default__" },
                        set: { defaultProfile = $0 == "__default__" ? nil : $0 }
                    )) {
                        Text("Default profile").tag("__default__")
                        Divider()
                        ForEach(defaultBrowserProfiles) { profile in
                            Text(profile.displayName).tag(profile.id)
                        }
                        if defaultProfileMissing, let current = defaultProfile {
                            Text("\(current) (unavailable)").tag(current)
                        }
                    }
                    .labelsHidden()
                    .fixedSize()
                }

                Text("URLs that don't match any rule")
                    .font(.callout)
                    .foregroundStyle(.secondary)

                Spacer()
            }

            if defaultProfileMissing, let current = defaultProfile {
                HStack(spacing: 4) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                        .foregroundColor(.orange)
                    Text("Profile '\(current)' not found, the default profile will be used")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }
        }
    }

    private var rulesSection: some View {
        SettingsSection(title: "RULES", subtitle: "First match wins") {
            if rules.isEmpty {
                emptyRulesPlaceholder
            } else {
                rulesList
            }

            Button {
                rules.append(
                    RuleItem(
                        appName: nil,
                        domain: nil,
                        browser: defaultBrowser,
                        profile: defaultProfile
                    )
                )
            } label: {
                Label("Add Rule", systemImage: "plus.circle.fill")
                    .font(.callout)
            }
            .buttonStyle(.plain)
            .foregroundColor(.accentColor)
            .padding(.top, 4)
        }
    }

    private var emptyRulesPlaceholder: some View {
        HStack {
            Text("No rules configured")
                .foregroundStyle(.secondary)
                .font(.callout)
            Spacer()
        }
        .padding(.vertical, 10)
        .padding(.horizontal, 10)
        .overlay(
            RoundedRectangle(cornerRadius: 6)
                .stroke(Color(nsColor: .separatorColor).opacity(0.5), lineWidth: 1)
        )
    }

    private var rulesList: some View {
        VStack(spacing: 6) {
            ForEach(Array(rules.enumerated()), id: \.element.id) { index, _ in
                RuleRow(
                    rule: $rules[index],
                    apps: apps,
                    browsers: browsers,
                    profiles: profilesByBrowser[rules[index].browser] ?? [],
                    profileAccessDenied: browsersWithDeniedProfileAccess.contains(rules[index].browser),
                    profileExists: profilesByBrowser[rules[index].browser]?
                        .contains { $0.id == rules[index].profile } ?? false,
                    canMoveUp: index > 0,
                    canMoveDown: index < rules.count - 1,
                    onMoveUp: { move(index, by: -1) },
                    onMoveDown: { move(index, by: 1) },
                    onDelete: { rules.remove(at: index) }
                )
            }
        }
    }

    private var browsersSection: some View {
        BrowserListSection(
            browsers: browsers,
            hiddenBrowsers: hiddenBrowsers,
            browsersWithDeniedProfileAccess: browsersWithDeniedProfileAccess,
            onRefresh: reloadDiscovery,
            onToggleHidden: setHidden
        )
    }

    private var quitSection: some View {
        HStack {
            Spacer()
            Button("Quit RockieBrowserSwitch") {
                NSApp.terminate(nil)
            }
            .controlSize(.large)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 12)
    }

    private func load() {
        reloadDiscovery()
        reload()
        refresh()
        launchAtLogin = SMAppService.mainApp.status == .enabled
        hideIcon = UserDefaults.standard.bool(forKey: "hideMenuBarIcon")

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            isLoading = false
        }
    }

    /// Rescans browsers on a background queue; profiles are read here too since
    /// the settings window is the only place that needs them (design 4.5).
    ///
    /// Hidden browsers are kept in the full list so the "Hide this app" toggles
    /// stay visible; the UI filters them at render time.
    private func reloadDiscovery() {
        Self.discoveryQueue.async {
            let descriptors = BrowserDiscovery.discover(
                candidateAppURLs: BrowserScan.candidateAppURLs(),
                metadataProvider: LiveBrowserMetadataProvider()
            )
            BrowserLauncher.updateDescriptorCache(descriptors)

            let workspace = NSWorkspace.shared
            let infos = descriptors
                .map { descriptor -> BrowserInfo in
                    let icon = workspace.icon(forFile: descriptor.appURL.path)
                    icon.size = NSSize(width: 16, height: 16)
                    return BrowserInfo(descriptor: descriptor, icon: icon)
                }
                .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }

            var profiles: [String: [BrowserProfile]] = [:]
            var deniedProfileAccess: Set<String> = []
            for descriptor in descriptors where descriptor.supportsProfiles {
                let inventory = ProfileDiscovery.settingsInventory(for: descriptor, dataDir: descriptor.profileDirectoryURL())
                profiles[descriptor.bundleId] = inventory.profiles
                if inventory.accessDenied {
                    deniedProfileAccess.insert(descriptor.bundleId)
                }
            }

            let sourceApps = AppDetector.detect()

            DispatchQueue.main.async {
                browsers = infos
                apps = sourceApps
                profilesByBrowser = profiles
                browsersWithDeniedProfileAccess = deniedProfileAccess
            }
        }
    }

    private var defaultBrowserProfiles: [BrowserProfile] {
        profilesByBrowser[defaultBrowser] ?? []
    }

    private var defaultProfileMissing: Bool {
        guard let current = defaultProfile, !browsersWithDeniedProfileAccess.contains(defaultBrowser) else {
            return false
        }
        return !defaultBrowserProfiles.contains { $0.id == current }
    }

    private func reload() {
        let config = ConfigManager.shared.load()
        defaultBrowser = config.defaultBrowser
        defaultProfile = config.defaultProfile
        hiddenBrowsers = config.hiddenBrowserIds

        rules = config.rules.map { rule in
            RuleItem(
                id: rule.id,
                appName: rule.source?.name,
                source: rule.source,
                domain: rule.domain,
                browser: rule.browser,
                profile: rule.profile,
                isPrivate: rule.private ?? false,
                newWindow: rule.newWindow ?? false
            )
        }

        status = ""
        hasError = false
    }

    private func autosave() {
        guard !isLoading else { return }
        save()
    }

    private func save() {
        for (i, rule) in rules.enumerated() {
            if !rule.hasMatcher {
                status = "Rule \(i + 1): needs app or domain"
                hasError = true
                return
            }
            if rule.browser.isEmpty {
                status = "Rule \(i + 1): needs browser"
                hasError = true
                return
            }
        }

        // Bug B4: duplicate detection used to ignore private and new-window, so
        // two rows that behave differently were reported as duplicates.
        for i in 0 ..< rules.count {
            for j in (i + 1) ..< rules.count where rules[i].source == rules[j].source &&
                rules[i].appName == rules[j].appName &&
                rules[i].domain == rules[j].domain &&
                rules[i].browser == rules[j].browser &&
                rules[i].profile == rules[j].profile &&
                rules[i].isPrivate == rules[j].isPrivate &&
                rules[i].newWindow == rules[j].newWindow {
                status = "Rules \(i + 1) & \(j + 1) are duplicates"
                hasError = true
                return
            }
        }

        let configRules: [Rule] = rules.enumerated().map { i, rule in
            Rule(
                id: rule.id,
                priority: rules.count - i,
                source: rule.effectiveSource,
                domain: rule.domain,
                browser: rule.browser,
                profile: rule.profile,
                private: rule.isPrivate ? true : nil,
                newWindow: rule.newWindow ? true : nil
            )
        }

        let config = RoutingConfig(
            defaultBrowser: defaultBrowser,
            rules: configRules,
            defaultProfile: defaultProfile,
            hiddenBrowsers: hiddenBrowsers.isEmpty ? nil : Array(hiddenBrowsers).sorted()
        )

        do {
            // This is an explicit user save, so it may replace a file that
            // `load()` could not read (the backup happens first).
            try ConfigManager.shared.save(config, allowOverwriteOfUnreadable: true)
            status = "Saved"
            hasError = false
            NotificationCenter.default.post(name: .configDidChange, object: nil)
        } catch {
            status = "Error: \(error.localizedDescription)"
            hasError = true
        }
    }

    /// Hiding a browser persists immediately so the list stays consistent even
    /// if the user never edits a rule.
    private func setHidden(_ bundleId: String, hidden: Bool) {
        if hidden {
            hiddenBrowsers.insert(bundleId)
        } else {
            hiddenBrowsers.remove(bundleId)
        }

        if !isLoading {
            save()
        }
        reloadDiscovery()
    }

    private func move(_ index: Int, by offset: Int) {
        let newIndex = index + offset
        guard newIndex >= 0, newIndex < rules.count else { return }
        rules.swapAt(index, newIndex)
    }

    private func refresh() {
        isDefault = DefaultBrowser.isSet
    }

    /// Full rescan: browsers, profiles, source apps and config file.
    ///
    /// `isLoading` is held across the reload so the state assignments made by
    /// `reload()` never trigger an autosave that would write a half-loaded
    /// config back to disk.
    private func reloadAll() {
        isLoading = true
        reloadDiscovery()
        reload()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            isLoading = false
        }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    private func setHideIcon(_ hidden: Bool) {
        UserDefaults.standard.set(hidden, forKey: "hideMenuBarIcon")
        NotificationCenter.default.post(name: .menuBarIconDidChange, object: nil)
    }
}
