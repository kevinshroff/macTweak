import AppKit
import ApplicationServices

@MainActor
final class AutoQuitTweak: TweakModule {
    let id = "auto-quit"
    let name = "Auto-Quit on Last Window Close"
    let summary = "Automatically quits regular apps when their last window is closed."

    private(set) var isRunning = false

    private var observers: [pid_t: AXObserver] = [:]
    private var hadWindowPIDs: Set<pid_t> = []
    private var lastActiveAt: [pid_t: Date] = [:]
    private var pendingQuitTasks: [pid_t: Task<Void, Never>] = [:]
    private var workspaceObservers: [NSObjectProtocol] = []
    private var closeIntentTap: CFMachPort?
    private var closeIntentRunLoopSource: CFRunLoopSource?

    func start() {
        guard !isRunning else { return }
        guard AccessibilityHelper.isTrusted(prompt: false) else { return }

        isRunning = true

        let nc = NSWorkspace.shared.notificationCenter
        let launchObs = nc.addObserver(
            forName: NSWorkspace.didLaunchApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            Task { @MainActor [weak self] in
                self?.attachObserver(for: app)
            }
        }

        let terminateObs = nc.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            Task { @MainActor [weak self] in
                self?.detachObserver(for: app.processIdentifier)
            }
        }

        let activateObs = nc.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            Task { @MainActor [weak self] in
                self?.lastActiveAt[app.processIdentifier] = Date()
            }
        }

        workspaceObservers = [launchObs, terminateObs, activateObs]

        if let front = NSWorkspace.shared.frontmostApplication {
            lastActiveAt[front.processIdentifier] = Date()
        }

        for app in NSWorkspace.shared.runningApplications {
            attachObserver(for: app)
        }

        installCloseIntentTap()

        ActivityLog.shared.record(module: "Auto-Quit", "Started watching \(observers.count) apps")
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false

        removeCloseIntentTap()

        let nc = NSWorkspace.shared.notificationCenter
        for obs in workspaceObservers {
            nc.removeObserver(obs)
        }
        workspaceObservers.removeAll()

        for (_, task) in pendingQuitTasks {
            task.cancel()
        }
        pendingQuitTasks.removeAll()

        let allPIDs = Array(observers.keys)
        for pid in allPIDs {
            detachObserver(for: pid)
        }
        hadWindowPIDs.removeAll()

        ActivityLog.shared.record(module: "Auto-Quit", "Stopped")
    }

    private func attachObserver(for app: NSRunningApplication) {
        guard isRunning else { return }
        let pid = app.processIdentifier
        guard pid != ProcessInfo.processInfo.processIdentifier else { return }
        guard app.activationPolicy == .regular else { return }
        guard observers[pid] == nil else { return }

        var observer: AXObserver?
        let callback: AXObserverCallback = { _, element, notification, refcon in
            guard let refcon else { return }
            let tweak = Unmanaged<AutoQuitTweak>.fromOpaque(refcon).takeUnretainedValue()
            let notifName = notification as String
            let pid = element.pid
            Task { @MainActor in
                tweak.handleAXNotification(notifName, pid: pid, element: element)
            }
        }

        let result = AXObserverCreate(pid, callback, &observer)
        guard result == .success, let observer else { return }

        let appElement = AXUIElementCreateApplication(pid)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        AXObserverAddNotification(observer, appElement, kAXUIElementDestroyedNotification as CFString, refcon)
        AXObserverAddNotification(observer, appElement, kAXWindowCreatedNotification as CFString, refcon)
        AXObserverAddNotification(observer, appElement, kAXFocusedWindowChangedNotification as CFString, refcon)

        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        observers[pid] = observer

        if WindowInspector.countRealAXWindows(pid: pid) > 0 || WindowInspector.hasVisibleWindowOnCurrentSpace(pid: pid) {
            hadWindowPIDs.insert(pid)
        }
    }

    private func detachObserver(for pid: pid_t) {
        pendingQuitTasks[pid]?.cancel()
        pendingQuitTasks.removeValue(forKey: pid)
        hadWindowPIDs.remove(pid)
        lastActiveAt.removeValue(forKey: pid)

        guard let observer = observers.removeValue(forKey: pid) else { return }
        CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
    }

    private func handleAXNotification(_ notification: String, pid: pid_t?, element: AXUIElement) {
        guard isRunning, let pid else { return }

        if notification == (kAXWindowCreatedNotification as String) ||
            notification == (kAXFocusedWindowChangedNotification as String) {
            hadWindowPIDs.insert(pid)
            pendingQuitTasks[pid]?.cancel()
            pendingQuitTasks.removeValue(forKey: pid)
            return
        }

        if notification == (kAXUIElementDestroyedNotification as String) {
            // Ignore non-window UI elements (menus, tooltips, tabs, buttons) being destroyed.
            if let role = element.role, role != (kAXWindowRole as String) {
                return
            }

            // Only consider quitting apps we know had a window at some point.
            guard hadWindowPIDs.contains(pid) else { return }

            // Safety: only auto-quit an app that is frontmost or was active within the last 4 seconds
            // (prevents background apps on another Space from being quit by stray AX notifications).
            let isFrontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
            let recentlyActive = lastActiveAt[pid].map { Date().timeIntervalSince($0) < 4.0 } ?? false
            guard isFrontmost || recentlyActive else { return }

            // Debounce slightly so closing a dialog, sheet, or swapping windows doesn't race.
            pendingQuitTasks[pid]?.cancel()
            pendingQuitTasks[pid] = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 350_000_000)
                guard !Task.isCancelled else { return }
                self?.evaluateQuit(for: pid)
            }
        }
    }

    private func evaluateQuit(for pid: pid_t) {
        pendingQuitTasks.removeValue(forKey: pid)
        guard isRunning, SettingsStore.shared.autoQuitEnabled else { return }

        guard let app = NSRunningApplication(processIdentifier: pid),
              !app.isTerminated,
              app.activationPolicy == .regular else {
            return
        }

        let bundleID = app.bundleIdentifier ?? ""
        let appName = app.localizedName ?? bundleID

        // Never quit excluded apps
        if SettingsStore.shared.autoQuitExcludedBundleIDs.contains(bundleID) {
            return
        }

        // Never quit hidden apps (Cmd+H)
        if app.isHidden {
            return
        }

        // Check AX windows first
        if WindowInspector.countRealAXWindows(pid: pid) > 0 {
            return
        }

        // Check visible windows on the current Space
        if WindowInspector.hasVisibleWindowOnCurrentSpace(pid: pid) {
            return
        }

        // Protect windows on other Spaces / minimized windows if enabled
        if SettingsStore.shared.autoQuitProtectOtherSpaces {
            if WindowInspector.hasMinimizedAXWindow(pid: pid) || WindowInspector.hasOffSpaceNormalWindow(pid: pid) {
                ActivityLog.shared.record(module: "Auto-Quit", "Kept \(appName) running (window still open on another Space or minimized)")
                return
            }
        }

        // Gracefully terminate the app
        if app.terminate() {
            ActivityLog.shared.record(module: "Auto-Quit", "Quit \(appName) after last window closed")
        }
    }

    // MARK: - Hide-on-Close Support (Red Close Button & ⌘W for apps like Telegram)

    /// Listens (read-only) for clicks on any window's red close button (`AXCloseButton`) or `⌘W`
    /// so apps that hide (`orderOut`) their window instead of destroying it (e.g. Telegram, Slack)
    /// are still cleanly auto-quit when their last window closes.
    private func installCloseIntentTap() {
        let mask = CGEventMask(1 << CGEventType.leftMouseDown.rawValue)
            | CGEventMask(1 << CGEventType.keyDown.rawValue)
        let refcon = Unmanaged.passUnretained(self).toOpaque()

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let tweak = Unmanaged<AutoQuitTweak>.fromOpaque(refcon).takeUnretainedValue()

                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    Task { @MainActor in
                        if let existingTap = tweak.closeIntentTap {
                            CGEvent.tapEnable(tap: existingTap, enable: true)
                        }
                    }
                    return Unmanaged.passUnretained(event)
                }

                if type == .leftMouseDown {
                    let location = event.location
                    Task { @MainActor in
                        tweak.handleMouseDownForCloseButton(at: location)
                    }
                } else if type == .keyDown {
                    let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
                    let flags = event.flags.intersection([.maskCommand, .maskShift, .maskAlternate, .maskControl])
                    // Key code 13 == 'W' on ANSI keyboard; require plain ⌘W only.
                    if keyCode == 13 && flags == .maskCommand {
                        Task { @MainActor in
                            tweak.handleCommandW()
                        }
                    }
                }
                return Unmanaged.passUnretained(event)
            },
            userInfo: refcon
        ) else {
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        closeIntentTap = tap
        closeIntentRunLoopSource = source
    }

    private func removeCloseIntentTap() {
        if let tap = closeIntentTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = closeIntentRunLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        closeIntentTap = nil
        closeIntentRunLoopSource = nil
    }

    private func handleMouseDownForCloseButton(at location: CGPoint) {
        guard isRunning, SettingsStore.shared.autoQuitEnabled else { return }

        let systemWide = AXUIElementCreateSystemWide()
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(location.x), Float(location.y), &hit) == .success,
              let element = hit,
              element.subrole == (kAXCloseButtonSubrole as String),
              let pid = element.pid,
              pid != ProcessInfo.processInfo.processIdentifier else {
            return
        }

        scheduleCloseIntentEvaluation(for: pid)
    }

    private func handleCommandW() {
        guard isRunning, SettingsStore.shared.autoQuitEnabled else { return }
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.activationPolicy == .regular,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
            return
        }

        scheduleCloseIntentEvaluation(for: front.processIdentifier)
    }

    private func scheduleCloseIntentEvaluation(for pid: pid_t) {
        // Snapshot total windows across all Spaces BEFORE the close takes effect.
        // If <= 1, we know the app has 0 windows on other Spaces (even if it keeps an ordered-out window in memory).
        let windowsBefore = WindowInspector.countNormalWindowsAcrossAllSpaces(pid: pid)
        hadWindowPIDs.insert(pid)
        lastActiveAt[pid] = Date()

        pendingQuitTasks[pid]?.cancel()
        pendingQuitTasks[pid] = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            self?.evaluateQuitAfterExplicitClose(for: pid, hadOnlySingleWindow: windowsBefore <= 1)
        }
    }

    private func evaluateQuitAfterExplicitClose(for pid: pid_t, hadOnlySingleWindow: Bool) {
        pendingQuitTasks.removeValue(forKey: pid)
        guard isRunning, SettingsStore.shared.autoQuitEnabled else { return }

        guard let app = NSRunningApplication(processIdentifier: pid),
              !app.isTerminated,
              app.activationPolicy == .regular,
              !app.isHidden else {
            return
        }

        let bundleID = app.bundleIdentifier ?? ""
        let appName = app.localizedName ?? bundleID
        if SettingsStore.shared.autoQuitExcludedBundleIDs.contains(bundleID) {
            return
        }

        // If any visible window remains on the current Space, do nothing (e.g. closing a tab or one of multiple windows).
        if WindowInspector.hasVisibleWindowOnCurrentSpace(pid: pid) {
            return
        }

        // Never quit if the window was minimized rather than closed.
        if WindowInspector.hasMinimizedAXWindow(pid: pid) {
            return
        }

        // If the app had multiple windows before closing, still protect windows on other Spaces.
        if !hadOnlySingleWindow && SettingsStore.shared.autoQuitProtectOtherSpaces {
            if WindowInspector.hasOffSpaceNormalWindow(pid: pid) {
                ActivityLog.shared.record(module: "Auto-Quit", "Kept \(appName) running (window still open on another Space)")
                return
            }
        }

        if app.terminate() {
            ActivityLog.shared.record(module: "Auto-Quit", "Quit \(appName) after closing last window")
        }
    }
}
