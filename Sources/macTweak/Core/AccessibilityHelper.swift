import AppKit
import ApplicationServices
import Darwin

enum AccessibilityHelper {
    static func isTrusted(prompt: Bool = false) -> Bool {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openMissionControlSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Desktop-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }
}

extension AXUIElement {
    func copyAttribute<T>(_ attribute: String) -> T? {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(self, attribute as CFString, &value)
        guard error == .success else { return nil }
        return value as? T
    }

    var role: String? {
        copyAttribute(kAXRoleAttribute)
    }

    var subrole: String? {
        copyAttribute(kAXSubroleAttribute)
    }

    var title: String? {
        copyAttribute(kAXTitleAttribute)
    }

    var url: URL? {
        if let url: URL = copyAttribute(kAXURLAttribute) {
            return url
        }
        if let str: String = copyAttribute(kAXURLAttribute) {
            return URL(string: str)
        }
        return nil
    }

    var isMinimized: Bool {
        let num: NSNumber? = copyAttribute(kAXMinimizedAttribute)
        return num?.boolValue ?? false
    }

    var isEnabled: Bool {
        let num: NSNumber? = copyAttribute(kAXEnabledAttribute)
        return num?.boolValue ?? true
    }

    var isApplicationRunning: Bool? {
        let num: NSNumber? = copyAttribute("AXIsApplicationRunning")
        return num?.boolValue
    }

    var size: CGSize? {
        guard let axValue: AXValue = copyAttribute(kAXSizeAttribute) else { return nil }
        var size = CGSize.zero
        if AXValueGetType(axValue) == .cgSize, AXValueGetValue(axValue, .cgSize, &size) {
            return size
        }
        return nil
    }

    var pid: pid_t? {
        var pid: pid_t = 0
        let error = AXUIElementGetPid(self, &pid)
        return error == .success ? pid : nil
    }

    var windows: [AXUIElement] {
        copyAttribute(kAXWindowsAttribute) ?? []
    }

    var children: [AXUIElement] {
        copyAttribute(kAXChildrenAttribute) ?? []
    }

    var menuBar: AXUIElement? {
        copyAttribute(kAXMenuBarAttribute)
    }

    @discardableResult
    func performPress() -> Bool {
        AXUIElementPerformAction(self, kAXPressAction as CFString) == .success
    }
}

enum WindowInspector {
    /// Counts standard, user-facing AX windows (excluding sheets, popovers, and tiny invisible helper windows).
    static func countRealAXWindows(pid: pid_t) -> Int {
        let appElement = AXUIElementCreateApplication(pid)
        let windows = appElement.windows
        var count = 0
        for window in windows {
            let subrole = window.subrole ?? ""
            if subrole == "AXSheet" || subrole == "AXSystemDialog" || subrole == "AXPopover" {
                continue
            }
            if let size = window.size, (size.width < 40 || size.height < 40) {
                continue
            }
            if subrole == kAXStandardWindowSubrole as String || subrole == kAXDialogSubrole as String || subrole.isEmpty {
                count += 1
            }
        }
        return count
    }

    /// Checks whether the app has a minimized window (e.g., in the Dock).
    static func hasMinimizedAXWindow(pid: pid_t) -> Bool {
        let appElement = AXUIElementCreateApplication(pid)
        return appElement.windows.contains { $0.isMinimized }
    }

    /// Returns true if the app has at least one visible, normal window on the **current Space**.
    static func hasVisibleWindowOnCurrentSpace(pid: pid_t) -> Bool {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        for info in list {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid else {
                continue
            }
            let layer = info[kCGWindowLayer as String] as? Int ?? -1
            guard layer == 0 else { continue }

            let alpha = info[kCGWindowAlpha as String] as? Double ?? 0
            guard alpha > 0.01 else { continue }

            if let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
               let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
               rect.width >= 50, rect.height >= 50 {
                return true
            }
        }
        return false
    }

    private typealias CGSMainConnectionIDFn = @convention(c) () -> UInt32
    private typealias CGSCopySpacesForWindowsFn = @convention(c) (UInt32, Int32, CFArray) -> CFArray?

    private static let cgsSpacesHelper: (UInt32, CGSCopySpacesForWindowsFn)? = {
        guard let h = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let connSym = dlsym(h, "CGSMainConnectionID"),
              let spacesSym = dlsym(h, "CGSCopySpacesForWindows") else {
            return nil
        }
        let mainConn = unsafeBitCast(connSym, to: CGSMainConnectionIDFn.self)
        let copySpaces = unsafeBitCast(spacesSym, to: CGSCopySpacesForWindowsFn.self)
        return (mainConn(), copySpaces)
    }()

    /// Returns true if the given CGWindowNumber is actually assigned to at least one macOS Space.
    /// Real open windows on any Space belong to >= 1 Space; ordered-out/hidden ghost windows (e.g. Telegram/WhatsApp/Electron helpers) belong to 0 Spaces (`[]`).
    private static func windowBelongsToAnySpace(_ windowNumber: Int) -> Bool {
        guard let (cid, copySpaces) = cgsSpacesHelper else {
            return true
        }
        // Mask 0x7 queries all Spaces (current + other Spaces).
        let spaces = copySpaces(cid, 0x7, [NSNumber(value: windowNumber)] as CFArray) as? [Any]
        return !(spaces?.isEmpty ?? true)
    }

    /// Counts real normal layer-0 windows belonging to `pid` across all Spaces
    /// (filtering out ordered-out / invisible helper windows that belong to 0 Spaces).
    static func countNormalWindowsAcrossAllSpaces(pid: pid_t) -> Int {
        let options: CGWindowListOption = [.excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return 0
        }

        var count = 0
        for info in list {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid else {
                continue
            }
            let layer = info[kCGWindowLayer as String] as? Int ?? -1
            guard layer == 0 else { continue }

            let alpha = info[kCGWindowAlpha as String] as? Double ?? 0
            guard alpha > 0.01 else { continue }

            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  rect.width >= 100, rect.height >= 80 else {
                continue
            }

            if let winNum = info[kCGWindowNumber as String] as? Int,
               windowBelongsToAnySpace(winNum) {
                count += 1
            }
        }
        return count
    }

    /// Returns true if the app has a real normal window on another Space (assigned to >= 1 Space).
    /// Excludes ordered-out / hidden helper windows (e.g. Telegram/WhatsApp/Electron 500x500 helpers) which belong to 0 Spaces.
    static func hasOffSpaceNormalWindow(pid: pid_t) -> Bool {
        let options: CGWindowListOption = [.excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else {
            return false
        }

        for info in list {
            guard let ownerPID = info[kCGWindowOwnerPID as String] as? pid_t, ownerPID == pid else {
                continue
            }
            let layer = info[kCGWindowLayer as String] as? Int ?? -1
            guard layer == 0 else { continue }

            let isOnscreen = (info[kCGWindowIsOnscreen as String] as? Bool) ?? false
            if isOnscreen {
                continue
            }

            let alpha = info[kCGWindowAlpha as String] as? Double ?? 0
            guard alpha > 0.01 else { continue }

            guard let boundsDict = info[kCGWindowBounds as String] as? [String: Any],
                  let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                  rect.width >= 100, rect.height >= 80 else {
                continue
            }

            if let winNum = info[kCGWindowNumber as String] as? Int,
               windowBelongsToAnySpace(winNum) {
                return true
            }
        }
        return false
    }

    /// Attempts to open a new window for the target app, first via its `File` menu (`New Window`, `New Document`, `New`),
    /// and falling back to synthesizing `⌘N` if the app is frontmost.
    /// Returns a short description of the method used, or `nil` if unsuccessful.
    static func openNewWindow(for app: NSRunningApplication) -> String? {
        if let menuAction = pressNewWindowMenuItem(pid: app.processIdentifier) {
            return menuAction
        }

        // Fallback: synthesize Cmd+N only if the target app is currently frontmost.
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier {
            sendCommandN()
            return "⌘N fallback"
        }
        return nil
    }

    private static func pressNewWindowMenuItem(pid: pid_t) -> String? {
        let appElement = AXUIElementCreateApplication(pid)
        guard let menuBar = appElement.menuBar else { return nil }

        let topLevelItems = menuBar.children
        // Look at the File menu first (usually index 2 after Apple menu & App menu), then fall back to scanning others.
        let orderedMenus = topLevelItems.sorted { lhs, rhs in
            let lFile = (lhs.title?.lowercased() == "file")
            let rFile = (rhs.title?.lowercased() == "file")
            if lFile != rFile { return lFile }
            return false
        }

        let preferredExactTitles = [
            "new window",
            "new browser window",
            "new finder window",
            "new viewer window",
            "new terminal window",
            "new editor window",
            "new document",
            "new note",
            "new message",
            "new"
        ]

        var fallbackCandidate: (element: AXUIElement, title: String)?

        for topItem in orderedMenus {
            // Skip Apple menu
            if topItem.title == "Apple" { continue }
            guard let submenu = topItem.children.first else { continue }

            for item in submenu.children {
                guard item.isEnabled, let rawTitle = item.title else { continue }
                let normalized = rawTitle
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "…", with: "")
                    .replacingOccurrences(of: "...", with: "")
                    .lowercased()

                // Explicitly avoid New Tab / New Private / New Incognito / New Folder
                if normalized.contains("tab") ||
                    normalized.contains("private") ||
                    normalized.contains("incognito") ||
                    normalized.contains("folder") ||
                    normalized.contains("smart") {
                    continue
                }

                if preferredExactTitles.contains(normalized) {
                    if item.performPress() {
                        return "menu \"\(rawTitle)\""
                    }
                } else if fallbackCandidate == nil, normalized.hasPrefix("new "), normalized.contains("window") {
                    fallbackCandidate = (item, rawTitle)
                }
            }
        }

        if let candidate = fallbackCandidate, candidate.element.performPress() {
            return "menu \"\(candidate.title)\""
        }

        return nil
    }

    private static func sendCommandN() {
        let source = CGEventSource(stateID: .hidSystemState)
        // Virtual key code for 'N' on ANSI keyboard is 45 (0x2D)
        let keyCode: CGKeyCode = 45
        guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
              let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false) else {
            return
        }
        keyDown.flags = .maskCommand
        keyUp.flags = .maskCommand
        keyDown.post(tap: .cghidEventTap)
        keyUp.post(tap: .cghidEventTap)
    }
}
