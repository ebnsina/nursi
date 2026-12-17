import AppKit
import SwiftUI

/// The panel under the menu bar icon. Its top edge is pinned, so content that grows can only grow downward.
/// `NSPopover` pins the bottom instead, which pushed the panel off the top of the screen.
final class PanelWindow: NSPanel, NSWindowDelegate {
    private static let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

    private let top: CGFloat
    private let onClose: () -> Void
    private var monitor: Any?

    init(below anchor: NSRect, on screen: NSRect, content: some View, onClose: @escaping () -> Void) {
        top = min(anchor.minY, screen.maxY) - 4
        self.onClose = onClose
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        let host = NSHostingController(rootView: content
            .background(.regularMaterial, in: Self.shape)
            .overlay(Self.shape.strokeBorder(.separator)))
        host.sizingOptions = .preferredContentSize
        contentViewController = host
        setContentSize(host.view.fittingSize)
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        level = .popUpMenu
        animationBehavior = .none
        collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace, .transient]
        delegate = self
        let left = min(max(anchor.midX - frame.width / 2, screen.minX + 8), screen.maxX - frame.width - 8)
        setFrameTopLeftPoint(NSPoint(x: left, y: top))
        // Clicks in other apps. A click on the icon reaches this app instead, and toggles the panel.
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
    }

    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { close() }

    func windowDidResize(_ notification: Notification) {
        setFrameTopLeftPoint(NSPoint(x: frame.minX, y: top))
    }

    override func close() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        super.close()
        onClose()
    }
}

extension NSWindow {
    /// With Keyboard Navigation on, macOS draws a focus ring on the first control of every window it opens.
    /// This waits for the Tab key instead.
    func startWithoutFocus() {
        makeFirstResponder(nil)
        // SwiftUI picks its first control a moment after the window appears.
        DispatchQueue.main.async { [weak self] in self?.makeFirstResponder(nil) }
    }
}
