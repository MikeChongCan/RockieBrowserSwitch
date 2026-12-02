import SwiftUI

@main
struct BrowserClutchApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage("hideMenuBarIcon") private var hideMenuBarIcon = false
    @Environment(\.openWindow) private var openWindow
    @StateObject private var updaterViewModel = UpdaterViewModel()

    var body: some Scene {
        MenuBarExtra("RockieBrowserSwitch", image: "MenuBarIcon", isInserted: Binding(
            get: { !hideMenuBarIcon },
            set: { hideMenuBarIcon = !$0 }
        )) {
            MenuBarView(updaterViewModel: updaterViewModel)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView()
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About RockieBrowserSwitch") {
                    openWindow(id: "about")
                }
            }
        }

        Window("About RockieBrowserSwitch", id: "about") {
            AboutView()
        }
        .windowResizability(.contentSize)
        .windowStyle(.hiddenTitleBar)
    }
}
