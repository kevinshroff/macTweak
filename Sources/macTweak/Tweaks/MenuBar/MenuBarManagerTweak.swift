import AppKit
import ApplicationServices
import SwiftUI

/// Represents a discovered menu bar status item (including items clipped behind the MacBook notch).
struct DiscoveredMenuBarItem: Identifiable {
    let id: String
    let appName: String
    let bundleID: String
    let label: String
    let icon: NSImage?
    let xPosition: CGFloat
    let isClippedByNotch: Bool
    let axElement: AXUIElement
}

/// Better Hidden Bar:
/// 1. Classic collapsible menu bar divider (`‹` / `›` + `|` that expands to hide items to its left).
/// 2. Notch-aware, horizontally scrollable Overflow Bar right below the menu bar that discovers
///    ALL menu bar items (including ones macOS clips behind the notch) via `AXExtrasMenuBar`
///    and lets you click any of them directly.
@MainActor
final class MenuBarManagerTweak: ObservableObject, TweakModule {
    let id = "menu-bar-manager"
    let name = "Menu Bar Manager"
    let summary = "Collapsible menu bar divider with a horizontally scrollable notch-aware overflow bar."

    private(set) var isRunning = false
    @Published private(set) var isExpanded = false
    @Published private(set) var isOverflowBarVisible = false
    @Published private(set) var discoveredItems: [DiscoveredMenuBarItem] = []

    private var toggleItem: NSStatusItem?
    private var separatorItem: NSStatusItem?
    private var autoCollapseTask: Task<Void, Never>?
    private var overflowPanel: NSPanel?
    private var outsideClickMonitor: Any?

    private static let hiddenSeparatorLength: CGFloat = 10_000
    private static let visibleSeparatorLength: CGFloat = 14

    func start() {
        guard !isRunning else { return }
        isRunning = true

        // Create toggle item (right side) and separator item (left side; Command-drag items to its left to hide them).
        let sep = NSStatusBar.system.statusItem(withLength: Self.hiddenSeparatorLength)
        sep.autosaveName = "macTweak.menuBar.separator"
        if let btn = sep.button {
            btn.title = "|"
            btn.font = NSFont.systemFont(ofSize: 13, weight: .light)
            btn.appearsDisabled = true
            btn.toolTip = "macTweak Divider — Command-drag menu bar icons to the left of this line to hide them"
        }
        separatorItem = sep

        let toggle = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        toggle.autosaveName = "macTweak.menuBar.toggle"
        if let btn = toggle.button {
            btn.target = self
            btn.action = #selector(handleToggleClick(_:))
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
            btn.toolTip = "Click to expand/collapse hidden menu bar items (Right-click for scrollable overflow bar)"
        }
        toggleItem = toggle

        isExpanded = false
        applyCollapseState()

        ActivityLog.shared.record(module: "Menu Bar", "Started (Command-drag icons left of '|' to hide)")
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false

        autoCollapseTask?.cancel()
        autoCollapseTask = nil
        hideOverflowBar()

        if let toggleItem {
            NSStatusBar.system.removeStatusItem(toggleItem)
            self.toggleItem = nil
        }
        if let separatorItem {
            NSStatusBar.system.removeStatusItem(separatorItem)
            self.separatorItem = nil
        }

        ActivityLog.shared.record(module: "Menu Bar", "Stopped")
    }

    @objc private func handleToggleClick(_ sender: Any?) {
        guard let event = NSApp.currentEvent else {
            toggleExpanded()
            return
        }

        if event.type == .rightMouseUp {
            toggleOverflowBar()
        } else {
            toggleExpanded()
        }
    }

    func toggleExpanded() {
        isExpanded.toggle()
        applyCollapseState()

        if isExpanded {
            if SettingsStore.shared.menuBarShowOverflowOnExpand {
                showOverflowBar()
            }
            scheduleAutoCollapseIfNeeded()
        } else {
            autoCollapseTask?.cancel()
            autoCollapseTask = nil
            hideOverflowBar()
        }
    }

    func toggleOverflowBar() {
        if isOverflowBarVisible {
            hideOverflowBar()
        } else {
            showOverflowBar()
        }
    }

    private func applyCollapseState() {
        separatorItem?.length = isExpanded ? Self.visibleSeparatorLength : Self.hiddenSeparatorLength
        if let btn = toggleItem?.button {
            let symbolName = isExpanded ? "chevron.right" : "chevron.left"
            btn.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: isExpanded ? "Collapse menu bar" : "Expand menu bar")
            btn.image?.isTemplate = true
        }
    }

    private func scheduleAutoCollapseIfNeeded() {
        autoCollapseTask?.cancel()
        let seconds = SettingsStore.shared.menuBarAutoCollapseSeconds
        guard seconds > 0 else { return }

        autoCollapseTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.isExpanded else { return }
                self.isExpanded = false
                self.applyCollapseState()
                self.hideOverflowBar()
            }
        }
    }

    // MARK: - Notch-Aware Horizontally Scrollable Overflow Bar

    func showOverflowBar() {
        refreshDiscoveredItems()

        if overflowPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 48),
                styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
                backing: .buffered,
                defer: false
            )
            panel.isFloatingPanel = true
            panel.level = .statusBar
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hasShadow = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
            panel.contentView = NSHostingView(rootView: MenuBarOverflowBarView(manager: self))
            overflowPanel = panel
        }

        positionOverflowPanel()
        overflowPanel?.orderFrontRegardless()
        isOverflowBarVisible = true

        installOutsideClickMonitor()
    }

    func hideOverflowBar() {
        overflowPanel?.orderOut(nil)
        isOverflowBarVisible = false
        removeOutsideClickMonitor()
    }

    func triggerItem(_ item: DiscoveredMenuBarItem) {
        hideOverflowBar()
        // Activate via Accessibility AXPress — works even for items clipped behind the notch!
        if !item.axElement.performPress() {
            // Fallback: try AXShowMenu
            _ = AXUIElementPerformAction(item.axElement, kAXShowMenuAction as CFString)
        }
        ActivityLog.shared.record(module: "Menu Bar", "Triggered \(item.appName)\(item.label.isEmpty ? "" : " (\(item.label))")")
    }

    func refreshDiscoveredItems() {
        guard AccessibilityHelper.isTrusted(prompt: false) else {
            discoveredItems = []
            return
        }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenWidth = screen?.frame.width ?? 1440
        // Approximate notch horizontal band on MacBook Pro/Air (~center 220pt)
        let notchRightX = (screenWidth / 2.0) + 110.0

        var items: [DiscoveredMenuBarItem] = []
        let myPID = ProcessInfo.processInfo.processIdentifier

        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            if pid == myPID { continue }

            let appElement = AXUIElementCreateApplication(pid)
            var extrasRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(appElement, "AXExtrasMenuBar" as CFString, &extrasRef)
            guard err == .success, let extrasRef else { continue }
            let extrasBar = extrasRef as! AXUIElement

            let children = extrasBar.children
            guard !children.isEmpty else { continue }

            let appName = app.localizedName ?? (app.bundleIdentifier ?? "App")
            let bundleID = app.bundleIdentifier ?? ""
            let icon = app.icon

            for (index, child) in children.enumerated() {
                var posValue: CFTypeRef?
                var pt = CGPoint.zero
                if AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posValue) == .success,
                   let axVal = posValue {
                    AXValueGetValue(axVal as! AXValue, .cgPoint, &pt)
                }

                let title = (child.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let desc: String = (child.copyAttribute(kAXDescriptionAttribute) as String? ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let label = !title.isEmpty ? title : (desc != appName ? desc : "")

                let isClipped = (pt.x <= notchRightX && pt.x >= 0) || pt.x < 0

                let item = DiscoveredMenuBarItem(
                    id: "\(pid)-\(index)-\(label)",
                    appName: appName,
                    bundleID: bundleID,
                    label: label,
                    icon: icon,
                    xPosition: pt.x,
                    isClippedByNotch: isClipped,
                    axElement: child
                )
                items.append(item)
            }
        }

        // Sort clipped/hidden items first so notch-blocked icons are immediately front-and-center.
        items.sort { lhs, rhs in
            if lhs.isClippedByNotch != rhs.isClippedByNotch {
                return lhs.isClippedByNotch
            }
            return lhs.xPosition < rhs.xPosition
        }

        discoveredItems = items
    }

    private func positionOverflowPanel() {
        guard let panel = overflowPanel, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visibleFrame = screen.visibleFrame
        let barWidth = min(640, screen.frame.width - 40)
        let barHeight: CGFloat = 52
        let x = visibleFrame.maxX - barWidth - 12
        let y = visibleFrame.maxY - barHeight - 6
        panel.setFrame(NSRect(x: x, y: y, width: barWidth, height: barHeight), display: true)
    }

    private func installOutsideClickMonitor() {
        removeOutsideClickMonitor()
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let panel = self.overflowPanel else { return }
                let mouseLoc = NSEvent.mouseLocation
                if !panel.frame.contains(mouseLoc) {
                    self.hideOverflowBar()
                }
            }
        }
    }

    private func removeOutsideClickMonitor() {
        if let monitor = outsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            outsideClickMonitor = nil
        }
    }
}

// MARK: - Horizontally Scrollable Overflow Bar UI

private struct MenuBarOverflowBarView: View {
    @ObservedObject var manager: MenuBarManagerTweak

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "menubar.rectangle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            if manager.discoveredItems.isEmpty {
                Text("No menu bar extras found (check Accessibility permission)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(spacing: 6) {
                        ForEach(manager.discoveredItems) { item in
                            Button {
                                manager.triggerItem(item)
                            } label: {
                                HStack(spacing: 5) {
                                    if let icon = item.icon {
                                        Image(nsImage: icon)
                                            .resizable()
                                            .frame(width: 16, height: 16)
                                    }
                                    Text(item.label.isEmpty ? item.appName : item.label)
                                        .font(.caption)
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(
                                    item.isClippedByNotch
                                        ? Color.accentColor.opacity(0.16)
                                        : Color.primary.opacity(0.07),
                                    in: Capsule()
                                )
                            }
                            .buttonStyle(.plain)
                            .help("\(item.appName)\(item.isClippedByNotch ? " (clipped by notch)" : "") — click to open")
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Button {
                manager.refreshDiscoveredItems()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help("Refresh menu bar items")

            Button {
                manager.hideOverflowBar()
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
            .help("Close overflow bar")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(.white.opacity(0.18), lineWidth: 1)
        )
    }
}
