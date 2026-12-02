import SwiftUI

@main
struct MacTweakApp: App {
    @StateObject private var manager = TweakManager.shared

    var body: some Scene {
        MenuBarExtra("macTweak", systemImage: "slider.horizontal.3") {
            MenuBarView()
        }
        .menuBarExtraStyle(.window)

        Window("macTweak Settings", id: "settings") {
            SettingsView()
        }
        .windowResizability(.contentSize)
    }
}
