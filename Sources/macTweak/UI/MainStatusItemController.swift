import AppKit
import Combine
import SwiftUI

/// Manages macTweak's primary menu bar icon (`slider.horizontal.3` + optional temp/angle readout),
/// its popover, and the Settings & Thermal Dashboard windows.
/// Using AppKit `NSStatusItem` directly gives us a guaranteed `autosaveName` right of the notch
/// and reliable Spotlight reopen handling.
@MainActor
final class MainStatusItemController: NSObject {
    static let shared = MainStatusItemController()

    private var statusItem: NSStatusItem?
    private let popover = NSPopover()
    private var settingsWindow: NSWindow?
    private var dashboardWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []

    private static let mainAutosaveName = "macTweak.mainStatusItem"

    private override init() {
        super.init()
    }

    func start() {
        guard statusItem == nil else { return }

        let defaults = UserDefaults.standard
        let posKey = "NSStatusItem Preferred Position \(Self.mainAutosaveName)"
        if defaults.object(forKey: posKey) == nil {
            // Place cleanly to the right of the '<' toggle (536) and well inside the visible right side of the notch.
            defaults.set(500.0, forKey: posKey)
        }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = Self.mainAutosaveName
        if let btn = item.button {
            btn.target = self
            btn.action = #selector(togglePopover(_:))
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
            btn.imagePosition = .imageLeading
            btn.toolTip = "macTweak"
        }
        statusItem = item

        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(
            rootView: MenuBarView(
                openSettings: { [weak self] in self?.showSettingsWindow() },
                openDashboard: { [weak self] in self?.showDashboardWindow() }
            )
        )

        updateButtonAppearance(readout: TweakManager.shared.menuBarReadout)

        TweakManager.shared.$menuBarReadout
            .sink { [weak self] readout in
                Task { @MainActor [weak self] in
                    self?.updateButtonAppearance(readout: readout)
                }
            }
            .store(in: &cancellables)
    }

    private func updateButtonAppearance(readout: String) {
        guard let btn = statusItem?.button else { return }
        let img = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: "macTweak")
        img?.isTemplate = true
        btn.image = img
        if readout.isEmpty {
            btn.title = ""
        } else {
            btn.title = " " + readout
            btn.font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        }
    }

    @objc private func togglePopover(_ sender: Any?) {
        guard let btn = statusItem?.button else { return }
        if popover.isShown {
            popover.performClose(sender)
        } else {
            TweakManager.shared.refreshSystemStatus()
            popover.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func showSettingsWindow() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 760, height: 540),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "macTweak Settings"
            window.minSize = NSSize(width: 720, height: 480)
            window.isReleasedWhenClosed = false
            window.center()
            window.contentView = NSHostingView(
                rootView: SettingsView(
                    openDashboard: { [weak self] in self?.showDashboardWindow() }
                )
            )
            settingsWindow = window
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func showDashboardWindow() {
        popover.performClose(nil)
        if dashboardWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 880, height: 640),
                styleMask: [.titled, .closable, .miniaturizable, .resizable],
                backing: .buffered,
                defer: false
            )
            window.title = "macTweak Thermal & Fan Dashboard"
            window.minSize = NSSize(width: 720, height: 600)
            window.isReleasedWhenClosed = false
            window.center()
            window.contentView = NSHostingView(
                rootView: DashboardView(openSettings: { [weak self] in
                    self?.showSettingsWindow()
                })
                .environment(TweakManager.shared.breezeModel)
                .onAppear {
                    TweakManager.shared.breezeModel.isUIVisible = true
                }
                .onDisappear {
                    TweakManager.shared.breezeModel.isUIVisible = false
                }
            )
            dashboardWindow = window
        }
        TweakManager.shared.breezeModel.isUIVisible = true
        dashboardWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
