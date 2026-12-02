import AppKit
import ApplicationServices

@MainActor
final class DockNewWindowTweak: TweakModule {
    let id = "dock-new-window"
    let name = "Dock Click Opens New Window in Current Space"
    let summary = "When clicking a running app in the Dock that has no window in the current Space, opens a new window here instead of switching Spaces."

    private(set) var isRunning = false

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var pendingTask: Task<Void, Never>?

    func start() {
        guard !isRunning else { return }
        guard AccessibilityHelper.isTrusted(prompt: false) else { return }

        let mask = CGEventMask(1 << CGEventType.leftMouseUp.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let tweak = Unmanaged<DockNewWindowTweak>.fromOpaque(refcon).takeUnretainedValue()
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    Task { @MainActor in
                        if let existingTap = tweak.eventTap {
                            CGEvent.tapEnable(tap: existingTap, enable: true)
                        }
                    }
                    return Unmanaged.passUnretained(event)
                }
                if type == .leftMouseUp {
                    let location = event.location
                    Task { @MainActor in
                        tweak.handleLeftMouseUp(at: location)
                    }
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) else {
            ActivityLog.shared.record(module: "Dock Click", "Failed to create event tap (check Accessibility permission)")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        isRunning = true

        ActivityLog.shared.record(module: "Dock Click", "Started watching Dock clicks")
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false

        pendingTask?.cancel()
        pendingTask = nil

        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil

        ActivityLog.shared.record(module: "Dock Click", "Stopped")
    }

    private func handleLeftMouseUp(at location: CGPoint) {
        guard isRunning, SettingsStore.shared.dockNewWindowEnabled else { return }

        // Check if the click landed on a Dock application icon via Accessibility.
        let systemWide = AXUIElementCreateSystemWide()
        var hitElement: AXUIElement?
        let err = AXUIElementCopyElementAtPosition(systemWide, Float(location.x), Float(location.y), &hitElement)
        guard err == .success, let element = hitElement else { return }

        guard let dockPID = element.pid,
              let dockApp = NSRunningApplication(processIdentifier: dockPID),
              dockApp.bundleIdentifier == "com.apple.dock" else {
            return
        }

        guard element.role == "AXDockItem", element.subrole == "AXApplicationDockItem" else {
            return
        }

        // Only act on apps that are already running.
        // If not running, macOS launches the app and opens its initial window in the current Space normally.
        if let runningFlag = element.isApplicationRunning, !runningFlag {
            return
        }

        guard let targetApp = resolveRunningApplication(for: element) else {
            return
        }

        let bundleID = targetApp.bundleIdentifier ?? ""
        let appName = targetApp.localizedName ?? bundleID

        // Skip excluded apps (e.g., single-window system apps).
        if SettingsStore.shared.dockNewWindowExcludedBundleIDs.contains(bundleID) {
            return
        }

        // If the app already has a visible window on the current Space, let macOS focus it normally.
        if WindowInspector.hasVisibleWindowOnCurrentSpace(pid: targetApp.processIdentifier) {
            return
        }

        // Wait briefly for macOS to finish activating the app (and for apps that open a window on reopen or unminimize).
        pendingTask?.cancel()
        pendingTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }
            await self?.openNewWindowIfStillNoneOnCurrentSpace(targetApp, appName: appName)
        }
    }

    private func openNewWindowIfStillNoneOnCurrentSpace(_ app: NSRunningApplication, appName: String) async {
        guard isRunning, !app.isTerminated else { return }

        // Re-check: did the app already bring up or create a window on the current Space?
        if WindowInspector.hasVisibleWindowOnCurrentSpace(pid: app.processIdentifier) {
            return
        }

        // Ensure the app is frontmost on the current Space before invoking New Window.
        if NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier {
            app.activate()
            try? await Task.sleep(nanoseconds: 80_000_000)
            guard !Task.isCancelled else { return }
        }

        // Final check in case activation itself caused a window to appear.
        if WindowInspector.hasVisibleWindowOnCurrentSpace(pid: app.processIdentifier) {
            return
        }

        if let method = WindowInspector.openNewWindow(for: app) {
            ActivityLog.shared.record(module: "Dock Click", "Opened new window for \(appName) in current Space via \(method)")
        } else {
            ActivityLog.shared.record(module: "Dock Click", "No New Window action available for \(appName)")
        }
    }

    private func resolveRunningApplication(for dockItem: AXUIElement) -> NSRunningApplication? {
        let running = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }

        if let url = dockItem.url?.standardizedFileURL {
            if let match = running.first(where: { $0.bundleURL?.standardizedFileURL == url }) {
                return match
            }
            if let bundle = Bundle(url: url), let bid = bundle.bundleIdentifier {
                if let match = running.first(where: { $0.bundleIdentifier == bid }) {
                    return match
                }
            }
        }

        if let title = dockItem.title {
            if let match = running.first(where: { $0.localizedName == title }) {
                return match
            }
        }

        return nil
    }
}
