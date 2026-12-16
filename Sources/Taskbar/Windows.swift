import AppKit
import ApplicationServices

struct TaskWindow: Identifiable {
    let element: AXUIElement
    let app: NSRunningApplication
    let title: String
    let minimized: Bool
    var id: AXUIElement { element }
}

struct PinnedApp: Identifiable {
    let bundleID: String
    let url: URL
    let icon: NSImage
    var id: String { bundleID }
}

@MainActor
final class WindowModel: ObservableObject {
    @Published private(set) var windows: [TaskWindow] = []
    @Published private(set) var focused: AXUIElement?
    @Published private(set) var pinned: [PinnedApp] = []
    @Published private(set) var trusted = AXIsProcessTrusted()
    @Published private(set) var badges: [String: String] = [:]
    private var order: [AXUIElement] = []
    private let pinnedKey = "pinned"

    init() {
        loadPinned()
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification,
                     NSWorkspace.didTerminateApplicationNotification,
                     NSWorkspace.didActivateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        refresh()
    }

    func refresh() {
        trusted = AXIsProcessTrusted()
        var found: [AXUIElement: TaskWindow] = [:]
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.processIdentifier != getpid() }
        for app in apps {
            let axApp = AXUIElementCreateApplication(app.processIdentifier)
            // A hung app must not freeze the bar.
            AXUIElementSetMessagingTimeout(axApp, 0.25)
            // A busy app (e.g. Claude or another Electron app mid-render) can miss the timeout: keep its last known windows.
            guard let elements: [AXUIElement] = attribute(axApp, kAXWindowsAttribute) else {
                for window in windows where window.app == app { found[window.element] = window }
                continue
            }
            for element in elements {
                let subrole: String? = attribute(element, kAXSubroleAttribute)
                if subrole == nil, let previous = windows.first(where: { $0.element == element }) {
                    found[element] = previous
                    continue
                }
                guard subrole == kAXStandardWindowSubrole as String else { continue }
                let window = TaskWindow(
                    element: element,
                    app: app,
                    title: attribute(element, kAXTitleAttribute) ?? "",
                    minimized: attribute(element, kAXMinimizedAttribute) ?? false
                )
                found[element] = window
                if !window.minimized { fitAboveBar(element) }
            }
        }
        // During the minimize animation the app drops the window from its list (or misses the AX timeout) for a
        // moment; keep its slot while the app runs so the button doesn't jump to the end when it comes back.
        let pids = Set(apps.map(\.processIdentifier))
        order = order.filter { element in
            var pid: pid_t = 0
            return found[element] != nil || (AXUIElementGetPid(element, &pid) == .success && pids.contains(pid))
        } + found.keys.filter { !order.contains($0) }
        windows = order.compactMap { found[$0] }
        focused = focusedWindow()
        badges = appBadges(apps)
    }

    func badge(for url: URL?) -> String? {
        url.flatMap { badges[$0.standardizedFileURL.path] }
    }

    // The Dock-tile badge an app sets (e.g. Slack unread) lives in LaunchServices as "StatusLabel". There is no
    // public API to read it, and the Dock's Accessibility tree doesn't reliably carry it while the Dock is hidden.
    private func appBadges(_ apps: [NSRunningApplication]) -> [String: String] {
        guard let asnCreate = Self.asnCreate, let copyItem = Self.copyItem else { return [:] }
        var result: [String: String] = [:]
        for app in apps {
            guard let path = app.bundleURL?.standardizedFileURL.path,
                  let asn = asnCreate(nil, app.processIdentifier)?.takeRetainedValue(),
                  let info = copyItem(-2, asn, "StatusLabel" as CFString)?.takeRetainedValue() as? [String: Any],
                  let label = info["label"] as? String, !label.isEmpty else { continue }
            result[path] = label
        }
        return result
    }

    private typealias ASNCreate = @convention(c) (CFAllocator?, pid_t) -> Unmanaged<CFTypeRef>?
    private typealias CopyItem = @convention(c) (Int32, CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private static let launchServices = dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices", RTLD_LAZY)
    private static let asnCreate = dlsym(launchServices, "_LSASNCreateWithPid").map { unsafeBitCast($0, to: ASNCreate.self) }
    private static let copyItem = dlsym(launchServices, "_LSCopyApplicationInformationItem").map { unsafeBitCast($0, to: CopyItem.self) }

    func click(_ window: TaskWindow) {
        if window.element == focused && !window.minimized {
            AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
        } else {
            if window.minimized {
                AXUIElementSetAttributeValue(window.element, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementPerformAction(window.element, kAXRaiseAction as CFString)
            AXUIElementSetAttributeValue(window.element, kAXMainAttribute as CFString, kCFBooleanTrue)
            // No .activateAllWindows: only the main window (the one just raised) comes forward.
            window.app.activate(options: [])
        }
        refresh()
    }

    func windows(of app: PinnedApp) -> [TaskWindow] {
        windows.filter { $0.app.bundleIdentifier == app.bundleID }
    }

    func isPinned(_ window: TaskWindow) -> Bool {
        pinned.contains { $0.bundleID == window.app.bundleIdentifier }
    }

    // No windows: launch (or activate). Otherwise focus the next window, so repeated clicks cycle.
    func click(_ app: PinnedApp) {
        let appWindows = windows(of: app)
        guard !appWindows.isEmpty else {
            NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        if appWindows.count == 1 {
            click(appWindows[0])
            return
        }
        let current = appWindows.firstIndex { $0.element == focused }
        click(appWindows[current.map { ($0 + 1) % appWindows.count } ?? 0])
    }

    func pin(_ window: TaskWindow) {
        guard let id = window.app.bundleIdentifier else { return }
        savePinned(pinned.map(\.bundleID) + [id])
    }

    func unpin(_ app: PinnedApp) {
        savePinned(pinned.map(\.bundleID).filter { $0 != app.bundleID })
    }

    private func savePinned(_ ids: [String]) {
        UserDefaults.standard.set(ids, forKey: pinnedKey)
        loadPinned()
    }

    private func loadPinned() {
        let ids = UserDefaults.standard.stringArray(forKey: pinnedKey) ?? []
        pinned = ids.compactMap { id in
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
            return PinnedApp(bundleID: id, url: url, icon: NSWorkspace.shared.icon(forFile: url.path))
        }
    }

    func close(_ window: TaskWindow) {
        guard let button = elementAttribute(window.element, kAXCloseButtonAttribute) else { return }
        AXUIElementPerformAction(button, kAXPressAction as CFString)
        refresh()
    }

    // macOS can't reserve screen space for the bar, so shrink windows that are maximized or tiled
    // on the main screen (top at the menu bar, bottom under the bar). Hand-placed windows are left alone.
    private func fitAboveBar(_ element: AXUIElement) {
        guard let screen = NSScreen.screens.first,
              attribute(element, "AXFullScreen") != true,
              let position = axValue(element, kAXPositionAttribute, .cgPoint, CGPoint.zero),
              let size = axValue(element, kAXSizeAttribute, .cgSize, CGSize.zero) else { return }
        // AX coordinates: origin at the main screen's top-left, y grows downward.
        let menuBottom = screen.frame.maxY - screen.visibleFrame.maxY
        let barTop = screen.frame.height - barHeight
        let bottom = position.y + size.height
        guard screen.frame.minX...screen.frame.maxX ~= position.x + size.width / 2,
              position.y <= menuBottom + 20, bottom > barTop + 1, bottom <= screen.frame.height + 2 else { return }
        var newSize = CGSize(width: size.width, height: barTop - position.y)
        if let value = AXValueCreate(.cgSize, &newSize) {
            AXUIElementSetAttributeValue(element, kAXSizeAttribute as CFString, value)
        }
    }

    private func axValue<T: BitwiseCopyable>(_ element: AXUIElement, _ name: String, _ type: AXValueType, _ initial: T) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var result = initial
        return AXValueGetValue(value as! AXValue, type, &result) ? result : nil
    }

    private func focusedWindow() -> AXUIElement? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let axApp = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(axApp, 0.25)
        return elementAttribute(axApp, kAXFocusedWindowAttribute)
    }

    private func attribute<T>(_ element: AXUIElement, _ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    private func elementAttribute(_ element: AXUIElement, _ name: String) -> AXUIElement? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
}
