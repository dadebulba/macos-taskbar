import AppKit
import ApplicationServices
import SwiftUI

let barHeight: CGFloat = 48

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var panel: NSPanel!
    private var model: WindowModel!

    func applicationDidFinishLaunching(_ notification: Notification) {
        AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        setDockHidden(true)

        model = WindowModel()
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        let barView = BarHostingView(rootView: TaskbarView(model: model))
        barView.onMove = { Tooltip.shared.mouseMoved(to: $0) }
        barView.onExit = { Tooltip.shared.barExited() }
        panel.contentView = barView
        layout()
        panel.orderFrontRegardless()

        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.layout() }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        setDockHidden(false)
    }

    // Hidden = auto-hide with a huge reveal delay, so the Dock never pops up while the bar runs.
    // The user's own settings are saved first and put back on quit. A delay of 1000 means a crash left
    // our settings in place, so the earlier saved ones are kept.
    private func setDockHidden(_ hidden: Bool) {
        let dock = UserDefaults(suiteName: "com.apple.dock")
        let saved = UserDefaults.standard
        let commands: [[String]]
        if hidden {
            if dock?.double(forKey: "autohide-delay") != 1000 {
                saved.set(dock?.object(forKey: "autohide"), forKey: "dock.autohide")
                saved.set(dock?.object(forKey: "autohide-delay"), forKey: "dock.autohide-delay")
            }
            commands = [["write", "com.apple.dock", "autohide", "-bool", "true"],
                        ["write", "com.apple.dock", "autohide-delay", "-float", "1000"]]
        } else {
            let delay = saved.object(forKey: "dock.autohide-delay").map { "\($0)" }
            commands = [["write", "com.apple.dock", "autohide", "-bool", saved.bool(forKey: "dock.autohide") ? "true" : "false"],
                        delay.map { ["write", "com.apple.dock", "autohide-delay", "-float", $0] }
                            ?? ["delete", "com.apple.dock", "autohide-delay"]]
        }
        for arguments in commands {
            run("/usr/bin/defaults", arguments)
        }
        run("/usr/bin/killall", ["Dock"])
    }

    private func run(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
        process.waitUntilExit()
    }

    private func layout() {
        guard let screen = NSScreen.screens.first else { return }
        panel.setFrame(NSRect(x: screen.frame.minX, y: screen.frame.minY,
                              width: screen.frame.width, height: barHeight), display: true)
        Tooltip.shared.barFrame = panel.frame
    }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
