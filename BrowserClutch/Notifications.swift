import Foundation

extension Notification.Name {
    static let configDidChange = Notification.Name("configDidChange")
    static let menuBarIconDidChange = Notification.Name("menuBarIconDidChange")
    /// Posted by `BrowserDirectoryWatcher` after an app is installed or removed
    /// in `/Applications` or `~/Applications`. Observers should rescan.
    static let browserInventoryDidChange = Notification.Name("browserInventoryDidChange")
}
