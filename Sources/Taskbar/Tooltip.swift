import AppKit
import SwiftUI

// SwiftUI .help() and .onHover don't fire in a non-activating panel of a background app,
// so the bar tracks the mouse itself (BarHostingView) and draws its own popup panel.
// Media apps get clickable prev/play-pause/next buttons in the popup.
@MainActor
final class Tooltip {
    static let shared = Tooltip()
    var barFrame: NSRect = .zero
    var targets: [TooltipTarget] = []
    private var shown: TooltipTarget?
    private let panel: NSPanel

    private init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) + 1)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        panel.isOpaque = false
        panel.backgroundColor = .clear
    }

    // `point` is in the bar's SwiftUI (top-left origin) coordinates.
    func mouseMoved(to point: CGPoint) {
        guard let target = targets.first(where: { $0.frame.contains(point) }) else { return requestHide() }
        guard target != shown else { return }
        shown = target
        let view = BarHostingView(rootView: PopupView(target: target))
        view.onExit = { [weak self] in self?.popupExited() }
        let size = view.fittingSize
        panel.contentView = view
        panel.ignoresMouseEvents = !target.media
        let x = min(max(barFrame.minX + target.frame.midX - size.width / 2, barFrame.minX), barFrame.maxX - size.width)
        // Flush with the bar so the mouse can move up into the media buttons without leaving both.
        panel.setFrame(NSRect(x: x, y: barFrame.maxY, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }

    func barExited() {
        requestHide()
    }

    private func popupExited() {
        requestHide()
    }

    // Media popups have buttons, so give the mouse time to travel between the bar button and the popup.
    private func requestHide() {
        guard shown?.media == true else { return hide() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.mouseIsOverShown() else { return }
                self.hide()
            }
        }
    }

    private func mouseIsOverShown() -> Bool {
        guard let shown else { return false }
        let mouse = NSEvent.mouseLocation
        if panel.isVisible && panel.frame.contains(mouse) { return true }
        return shown.frame.contains(CGPoint(x: mouse.x - barFrame.minX, y: barFrame.maxY - mouse.y))
    }

    func hide() {
        shown = nil
        panel.orderOut(nil)
    }
}

private struct PopupView: View {
    let target: TooltipTarget

    var body: some View {
        VStack(spacing: 6) {
            Text(target.text).font(.system(size: 12))
            if target.media {
                HStack(spacing: 4) {
                    mediaButton("backward.fill", Media.previous)
                    mediaButton("playpause.fill", Media.playPause)
                    mediaButton("forward.fill", Media.next)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
        .padding(.bottom, 4)
    }

    private func mediaButton(_ symbol: String, _ key: Int32) -> some View {
        Button { Media.send(key) } label: {
            Image(systemName: symbol)
                .font(.system(size: 15))
                .frame(width: 34, height: 26)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct TooltipTarget: Equatable {
    let frame: CGRect
    let text: String
    let media: Bool
}

struct TooltipTargetsKey: PreferenceKey {
    static let defaultValue: [TooltipTarget] = []
    static func reduce(value: inout [TooltipTarget], nextValue: () -> [TooltipTarget]) {
        value += nextValue()
    }
}

extension View {
    func barTooltip(_ text: String, media: Bool = false) -> some View {
        background(GeometryReader { geometry in
            Color.clear.preference(key: TooltipTargetsKey.self,
                                   value: [TooltipTarget(frame: geometry.frame(in: .global), text: text, media: media)])
        })
    }
}

final class BarHostingView<Content: View>: NSHostingView<Content> {
    var onMove: ((CGPoint) -> Void)?
    var onExit: (() -> Void)?
    private var hoverArea: NSTrackingArea?

    // Clicks must work on the first try even though the panel never becomes key.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero,
                                  options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        hoverArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        var point = convert(event.locationInWindow, from: nil)
        if !isFlipped { point.y = bounds.height - point.y }
        onMove?(point)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        onExit?()
    }
}
