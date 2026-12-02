import AppKit
import ApplicationServices
import SwiftUI

/// Represents a menu bar status item that is NOT visible even when expanded (clipped by the MacBook notch or off-screen).
struct DiscoveredMenuBarItem: Identifiable {
    let id: String
    let appName: String
    let bundleID: String
    let label: String
    let icon: NSImage?
    let xPosition: CGFloat
    let axElement: AXUIElement
}

/// Better Hidden Bar:
/// 1. Classic collapsible menu bar divider (`‹`/`›` toggle on the right + `|` separator to its left).
///    Includes a strict position-order safety guard so the separator can NEVER push the toggle or macTweak off-screen.
/// 2. Notch-aware, horizontally scrollable Overflow Bar that shows ONLY items that remain clipped
///    behind the MacBook notch / off-screen even after expansion.
@MainActor
final class MenuBarManagerTweak: ObservableObject, TweakModule {
    let id = "menu-bar-manager"
    let name = "Menu Bar Manager"
    let summary = "Collapsible menu bar divider with a horizontally scrollable notch-only overflow bar."

    private(set) var isRunning = false
    @Published private(set) var isExpanded = true
    @Published private(set) var isOverflowBarVisible = false
    @Published private(set) var clippedItems: [DiscoveredMenuBarItem] = []

    private var toggleItem: NSStatusItem?
    private var separatorItem: NSStatusItem?
    private var autoCollapseTask: Task<Void, Never>?
    private var overflowPanel: NSPanel?
    private var outsideClickMonitor: Any?

    private static let hiddenSeparatorLength: CGFloat = 10_000
    private static let visibleSeparatorLength: CGFloat = 14
    private static let toggleAutosaveName = "macTweak.menuBar.toggle.v3"
    private static let separatorAutosaveName = "macTweak.menuBar.separator.v3"

    func start() {
        guard !isRunning else { return }
        isRunning = true

        createToggleItem()

        // Wait briefly so macOS assigns `toggleItem` its real screen position,
        // then place `separatorItem` immediately to the left of `toggleItem` (just like Hidden Bar)
        // and collapse safely.
        isExpanded = true
        applyExpandedVisuals()

        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 200_000_000)
            guard let self, self.isRunning else { return }
            self.createSeparatorItemAdjacentToToggleIfNeeded()
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard self.isRunning else { return }
            self.ensureValidOrderAndCollapse()
        }

        ActivityLog.shared.record(module: "Menu Bar", "Started (Command-drag icons left of '|' to hide)")
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false

        autoCollapseTask?.cancel()
        autoCollapseTask = nil
        hideOverflowBar()
        removeStatusItems()

        ActivityLog.shared.record(module: "Menu Bar", "Stopped")
    }

    /// Resets the `|` divider so it sits immediately to the left of the `‹`/`›` toggle.
    func resetDividerAdjacentToToggle() {
        guard isRunning else { return }
        isExpanded = true
        applyExpandedVisuals()
        if let separatorItem {
            NSStatusBar.system.removeStatusItem(separatorItem)
            self.separatorItem = nil
        }
        UserDefaults.standard.removeObject(forKey: "NSStatusItem Preferred Position \(Self.separatorAutosaveName)")
        createSeparatorItemAdjacentToToggleIfNeeded(forceAdjacent: true)
        ActivityLog.shared.record(module: "Menu Bar", "Reset '|' divider immediately left of toggle")
    }

    private func createToggleItem() {
        removeStatusItems()

        let defaults = UserDefaults.standard
        let toggleKey = "NSStatusItem Preferred Position \(Self.toggleAutosaveName)"
        // If toggle has no saved position yet, place it safely inside the visible right side of the notch (~530pt from right).
        if defaults.object(forKey: toggleKey) == nil {
            defaults.set(530.0, forKey: toggleKey)
        }

        let toggle = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        toggle.autosaveName = Self.toggleAutosaveName
        if let btn = toggle.button {
            btn.target = self
            btn.action = #selector(handleToggleClick(_:))
            btn.sendAction(on: [.leftMouseUp, .rightMouseUp])
            btn.toolTip = "Click to expand/collapse hidden menu bar items (Right-click for notch overflow bar)"
        }
        toggleItem = toggle
    }

    private func createSeparatorItemAdjacentToToggleIfNeeded(forceAdjacent: Bool = false) {
        if let existing = separatorItem {
            NSStatusBar.system.removeStatusItem(existing)
            separatorItem = nil
        }

        let defaults = UserDefaults.standard
        let sepKey = "NSStatusItem Preferred Position \(Self.separatorAutosaveName)"
        let toggleKey = "NSStatusItem Preferred Position \(Self.toggleAutosaveName)"

        // If separator has no saved position yet (or was reset), seed it immediately to the left of toggle.
        if forceAdjacent || defaults.object(forKey: sepKey) == nil {
            let togglePos: Double
            if let savedToggle = defaults.object(forKey: toggleKey) as? NSNumber {
                togglePos = savedToggle.doubleValue
            } else if let toggleFrame = toggleItem?.button?.window?.frame,
                      let screen = NSScreen.main ?? NSScreen.screens.first {
                togglePos = Double(screen.frame.maxX - toggleFrame.origin.x)
            } else {
                togglePos = 540
            }
            // Larger preferred position = further left from the right edge of the menu bar.
            defaults.set(togglePos + 24.0, forKey: sepKey)
        }

        let sep = NSStatusBar.system.statusItem(withLength: Self.visibleSeparatorLength)
        sep.autosaveName = Self.separatorAutosaveName
        if let btn = sep.button {
            btn.title = "|"
            btn.font = NSFont.systemFont(ofSize: 13, weight: .light)
            btn.appearsDisabled = true
            btn.toolTip = "macTweak Divider — Command-drag menu bar icons to the left of this line to hide them"
        }
        separatorItem = sep
    }

    private func removeStatusItems() {
        if let separatorItem {
            NSStatusBar.system.removeStatusItem(separatorItem)
            self.separatorItem = nil
        }
        if let toggleItem {
            NSStatusBar.system.removeStatusItem(toggleItem)
            self.toggleItem = nil
        }
    }

    /// Verifies that the separator (`|`) is strictly to the LEFT of the toggle (`‹`/`›`).
    /// If inverted, resets saved positions so collapsing can NEVER push macTweak or the toggle off-screen!
    private func isSeparatorLeftOfToggle() -> Bool {
        guard let sepX = separatorItem?.button?.window?.frame.origin.x,
              let toggleX = toggleItem?.button?.window?.frame.origin.x else {
            return false
        }
        return sepX < toggleX
    }

    private func resetInvertedOrderIfNeeded() -> Bool {
        if isSeparatorLeftOfToggle() {
            return true
        }
        createSeparatorItemAdjacentToToggleIfNeeded(forceAdjacent: true)
        ActivityLog.shared.record(module: "Menu Bar", "Corrected inverted divider order (placed '|' left of '‹')")
        return isSeparatorLeftOfToggle()
    }

    private func ensureValidOrderAndCollapse() {
        if !isSeparatorLeftOfToggle() {
            _ = resetInvertedOrderIfNeeded()
        }
        if isSeparatorLeftOfToggle() {
            isExpanded = false
            applyCollapseState()
        } else {
            // Stay safely expanded if order still cannot be verified.
            isExpanded = true
            applyExpandedVisuals()
        }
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
        if isExpanded {
            // Attempting to collapse: enforce safety guard so we never hide ourselves!
            guard isSeparatorLeftOfToggle() || resetInvertedOrderIfNeeded() else {
                ActivityLog.shared.record(module: "Menu Bar", "Skipped collapse because '|' is to the right of '‹' — Command-drag '|' left of '‹'")
                return
            }
            isExpanded = false
            autoCollapseTask?.cancel()
            autoCollapseTask = nil
            hideOverflowBar()
            applyCollapseState()
        } else {
            isExpanded = true
            applyCollapseState()

            if SettingsStore.shared.menuBarShowOverflowOnExpand {
                // Wait briefly for macOS to lay out the newly expanded menu bar items before checking which ones are STILL clipped by the notch.
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 140_000_000)
                    guard let self, self.isRunning, self.isExpanded else { return }
                    self.refreshClippedItems()
                    if !self.clippedItems.isEmpty {
                        self.showOverflowBar(refresh: false)
                    }
                }
            }
            scheduleAutoCollapseIfNeeded()
        }
    }

    func toggleOverflowBar() {
        if isOverflowBarVisible {
            hideOverflowBar()
        } else {
            showOverflowBar(refresh: true)
        }
    }

    private func applyExpandedVisuals() {
        separatorItem?.length = Self.visibleSeparatorLength
        if let btn = toggleItem?.button {
            btn.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Collapse menu bar")
            btn.image?.isTemplate = true
        }
    }

    private func applyCollapseState() {
        if isExpanded {
            applyExpandedVisuals()
        } else {
            separatorItem?.length = Self.hiddenSeparatorLength
            if let btn = toggleItem?.button {
                btn.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Expand menu bar")
                btn.image?.isTemplate = true
            }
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
                guard let self, self.isExpanded, self.isSeparatorLeftOfToggle() else { return }
                self.isExpanded = false
                self.applyCollapseState()
                self.hideOverflowBar()
            }
        }
    }

    // MARK: - Notch-Only Horizontally Scrollable Overflow Bar

    func showOverflowBar(refresh: Bool = true) {
        if refresh {
            refreshClippedItems()
        }

        if overflowPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 520, height: 50),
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
        if !item.axElement.performPress() {
            _ = AXUIElementPerformAction(item.axElement, kAXShowMenuAction as CFString)
        }
        ActivityLog.shared.record(module: "Menu Bar", "Triggered clipped item: \(item.appName)\(item.label.isEmpty ? "" : " (\(item.label))")")
    }

    /// Discovers ONLY menu bar items that are NOT visible in the usable top-right menu bar area
    /// (i.e. clipped behind the MacBook notch or pushed off-screen even when expanded).
    func refreshClippedItems() {
        guard AccessibilityHelper.isTrusted(prompt: false) else {
            clippedItems = []
            return
        }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenWidth = screen?.frame.width ?? 1440

        // Exact right edge of the hardware notch on notched MacBooks (public macOS 12+ API).
        // On non-notched displays, auxiliaryTopRightArea is nil; fall back to left half of screen.
        let visibleAreaMinX: CGFloat
        if let rightArea = screen?.auxiliaryTopRightArea, rightArea.width > 0 {
            visibleAreaMinX = rightArea.minX
        } else {
            visibleAreaMinX = screenWidth * 0.45
        }

        let alwaysVisibleSystemBundles: Set<String> = [
            "com.apple.controlcenter",
            "com.apple.Spotlight",
            "com.apple.Siri",
            "com.apple.SystemUIServer"
        ]

        var items: [DiscoveredMenuBarItem] = []
        let myPID = ProcessInfo.processInfo.processIdentifier

        for app in NSWorkspace.shared.runningApplications {
            let pid = app.processIdentifier
            if pid == myPID { continue }

            let bundleID = app.bundleIdentifier ?? ""
            if alwaysVisibleSystemBundles.contains(bundleID) { continue }

            let appElement = AXUIElementCreateApplication(pid)
            var extrasRef: CFTypeRef?
            let err = AXUIElementCopyAttributeValue(appElement, "AXExtrasMenuBar" as CFString, &extrasRef)
            guard err == .success, let extrasRef else { continue }
            let extrasBar = extrasRef as! AXUIElement

            let children = extrasBar.children
            guard !children.isEmpty else { continue }

            let appName = app.localizedName ?? (bundleID.isEmpty ? "App" : bundleID)
            let icon = app.icon

            for (index, child) in children.enumerated() {
                var posValue: CFTypeRef?
                var pt = CGPoint(x: -1, y: 0)
                let hasPos = AXUIElementCopyAttributeValue(child, kAXPositionAttribute as CFString, &posValue) == .success
                if hasPos, let axVal = posValue {
                    AXValueGetValue(axVal as! AXValue, .cgPoint, &pt)
                }

                let size = child.size ?? .zero

                // An item is ALREADY visible if it has a valid position strictly inside the top-right visible area
                // AND has a non-zero width. Skip it!
                let isVisibleInMenuBar = hasPos
                    && size.width > 1
                    && pt.x >= (visibleAreaMinX - 2)
                    && pt.x < screenWidth

                if isVisibleInMenuBar {
                    continue
                }

                let title = (child.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let desc: String = (child.copyAttribute(kAXDescriptionAttribute) as String? ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let label = !title.isEmpty ? title : (desc != appName ? desc : "")

                items.append(
                    DiscoveredMenuBarItem(
                        id: "\(pid)-\(index)-\(label)",
                        appName: appName,
                        bundleID: bundleID,
                        label: label,
                        icon: icon,
                        xPosition: pt.x,
                        axElement: child
                    )
                )
            }
        }

        // Order right-to-left (closest to the notch first).
        items.sort { $0.xPosition > $1.xPosition }
        clippedItems = items
    }

    private func positionOverflowPanel() {
        guard let panel = overflowPanel, let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let visibleFrame = screen.visibleFrame
        let barWidth = min(560, screen.frame.width - 40)
        let barHeight: CGFloat = 50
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

// MARK: - Horizontally Scrollable Notch-Only Overflow Bar UI

private struct MenuBarOverflowBarView: View {
    @ObservedObject var manager: MenuBarManagerTweak

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "menubar.rectangle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.leading, 4)

            if manager.clippedItems.isEmpty {
                Text("No hidden / notch-clipped menu bar items right now")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    HStack(spacing: 6) {
                        ForEach(manager.clippedItems) { item in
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
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                            }
                            .buttonStyle(.plain)
                            .help("\(item.appName) (clipped behind notch) — click to open")
                        }
                    }
                    .padding(.vertical, 4)
                }
            }

            Button {
                manager.refreshClippedItems()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .help("Refresh clipped items")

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
