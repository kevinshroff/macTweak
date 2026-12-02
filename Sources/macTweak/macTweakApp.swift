import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    var openSettingsAction: (() -> Void)?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettingsAction?()
        NSApp.activate(ignoringOtherApps: true)
        return true
    }
}

@main
struct MacTweakApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var manager = TweakManager.shared
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .onAppear {
                    appDelegate.openSettingsAction = {
                        openWindow(id: "settings")
                    }
                }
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
