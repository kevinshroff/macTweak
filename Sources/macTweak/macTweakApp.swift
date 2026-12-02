import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        _ = TweakManager.shared
        MainStatusItemController.shared.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainStatusItemController.shared.showSettingsWindow()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        TweakManager.shared.shutdownAll()
    }
}

@main
enum MacTweakMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
