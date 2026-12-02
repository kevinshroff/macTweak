import SwiftUI

@main
struct MacTweakApp: App {
    @StateObject private var manager = TweakManager.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "slider.horizontal.3")
                if !manager.menuBarReadout.isEmpty {
                    Text(manager.menuBarReadout)
                        .monospacedDigit()
                }
            }
        }
        .menuBarExtraStyle(.window)

        Window("macTweak Settings", id: "settings") {
            SettingsView()
        }
        .defaultSize(width: 760, height: 540)

        Window("macTweak Thermal & Fan Dashboard", id: "breeze-dashboard") {
            DashboardView(openSettings: {
                openWindow(id: "settings")
                NSApp.activate(ignoringOtherApps: true)
            })
            .environment(manager.breezeModel)
            .frame(minWidth: 720, minHeight: 620)
            .onAppear {
                manager.breezeModel.isUIVisible = true
            }
            .onDisappear {
                manager.breezeModel.isUIVisible = false
            }
        }
    }
}
