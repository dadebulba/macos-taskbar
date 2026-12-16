import ServiceManagement
import SwiftUI

private let iconSize: CGFloat = 28

struct TaskbarView: View {
    @ObservedObject var model: WindowModel

    var body: some View {
        let unpinned = model.windows.filter { !model.isPinned($0) }
        HStack(spacing: 4) {
            if !model.trusted {
                Button("⚠️ Taskbar needs Accessibility access: click to open Settings") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                }
                .padding(.horizontal, 8)
            }
            ForEach(model.pinned) { app in
                PinnedButton(app: app, model: model)
            }
            if !model.pinned.isEmpty && !unpinned.isEmpty {
                Divider().padding(.vertical, 6)
            }
            ForEach(unpinned) { window in
                TaskButton(window: window, isFocused: window.element == model.focused, model: model)
            }
            Spacer(minLength: 0)
        }
        .padding(4)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial)
        .onPreferenceChange(TooltipTargetsKey.self) { targets in
            MainActor.assumeIsolated { Tooltip.shared.targets = targets }
        }
    }
}

private struct AppIcon: View {
    let icon: NSImage
    let badge: String?

    var body: some View {
        Image(nsImage: icon).resizable().frame(width: iconSize, height: iconSize)
            .overlay(alignment: .topTrailing) {
                if let badge {
                    Text(badge.count > 3 ? "•" : badge)
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4)
                        .frame(minWidth: 16, minHeight: 16)
                        .background(Capsule().fill(Color.red))
                        .offset(x: 6, y: -4)
                }
            }
    }
}

private struct PinnedButton: View {
    let app: PinnedApp
    @ObservedObject var model: WindowModel

    var body: some View {
        let windows = model.windows(of: app)
        let isFocused = windows.contains { $0.element == model.focused }
        Button { model.click(app) } label: {
            AppIcon(icon: app.icon, badge: model.badge(for: app.url))
                .frame(width: 44, height: 40)
                .background(RoundedRectangle(cornerRadius: 6)
                    .fill(isFocused ? Color.accentColor.opacity(0.35)
                          : windows.isEmpty ? Color.clear : Color.primary.opacity(0.07)))
                .overlay(alignment: .bottom) {
                    if !windows.isEmpty {
                        Capsule().fill(Color.accentColor)
                            .frame(width: isFocused ? 16 : 6, height: 3)
                    }
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .barTooltip(app.url.deletingPathExtension().lastPathComponent
                    + (windows.count > 1 ? " (\(windows.count) windows)" : ""),
                    media: Media.isMediaApp(app.bundleID))
        .contextMenu {
            ForEach(windows) { window in
                Button(window.title.isEmpty ? "Untitled" : window.title) { model.click(window) }
            }
            if let running = windows.first?.app {
                Button("Quit \(running.localizedName ?? "App")") { running.terminate() }
            }
            Divider()
            Button("Unpin from Taskbar") { model.unpin(app) }
            TaskbarMenuItems()
        }
    }
}

private struct TaskButton: View {
    let window: TaskWindow
    let isFocused: Bool
    @ObservedObject var model: WindowModel

    var body: some View {
        let appName = window.app.localizedName ?? "App"
        Button { model.click(window) } label: {
            HStack(spacing: 6) {
                if let icon = window.app.icon {
                    AppIcon(icon: icon, badge: model.badge(for: window.app.bundleURL))
                }
                Text(window.title.isEmpty ? appName : window.title)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .padding(.horizontal, 8)
            .frame(minWidth: 44, maxWidth: 200, maxHeight: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6)
                .fill(isFocused ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.07)))
            .contentShape(Rectangle())
            .opacity(window.minimized ? 0.55 : 1)
        }
        .buttonStyle(.plain)
        .barTooltip(window.title.isEmpty ? appName : "\(appName): \(window.title)",
                    media: Media.isMediaApp(window.app.bundleIdentifier))
        .contextMenu {
            Button("Close Window") { model.close(window) }
            Button("Quit \(appName)") { window.app.terminate() }
            Divider()
            if window.app.bundleIdentifier != nil {
                Button("Pin to Taskbar") { model.pin(window) }
            }
            TaskbarMenuItems()
        }
    }
}

private struct TaskbarMenuItems: View {
    var body: some View {
        Button(SMAppService.mainApp.status == .enabled ? "✓ Launch at Login" : "Launch at Login") {
            if SMAppService.mainApp.status == .enabled {
                try? SMAppService.mainApp.unregister()
            } else {
                try? SMAppService.mainApp.register()
            }
        }
        Button("Quit Taskbar") { NSApp.terminate(nil) }
    }
}
