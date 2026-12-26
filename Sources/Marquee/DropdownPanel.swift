import AppKit
import SwiftUI

/// The dropdown under the menu bar icon.
/// Not an NSPopover: macOS can report the icon's window as off-screen, which strands a popover mid-screen.
final class DropdownPanel: NSPanel, NSWindowDelegate {
    private var top = CGPoint.zero
    private var clickMonitor: Any?
    private(set) var closedAt = Date.distantPast

    init(content: some View) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        delegate = self
        let shape = RoundedRectangle(cornerRadius: 12)
        contentViewController = NSHostingController(rootView: content
            .background(Color(nsColor: .windowBackgroundColor), in: shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.12))))
    }

    override var canBecomeKey: Bool { true }

    /// Opens touching the menu bar of the clicked screen, centred on the click and kept on screen.
    func open(at click: CGPoint, screen: CGRect, menuBarBottom: CGFloat) {
        contentView?.layoutSubtreeIfNeeded()
        let size = contentViewController?.view.fittingSize ?? frame.size
        setContentSize(size)
        let x = max(screen.minX + 8, min(click.x - size.width / 2, screen.maxX - size.width - 8))
        top = CGPoint(x: x, y: menuBarBottom - 2)
        setFrameTopLeftPoint(top)
        makeKeyAndOrderFront(nil)
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.close()
        }
    }

    override func close() {
        guard isVisible else { return }
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        closedAt = .now
        super.close()
    }

    override func cancelOperation(_ sender: Any?) { close() }
    func windowDidResignKey(_ notification: Notification) { close() }
    // Grow downwards when a message appears.
    func windowDidResize(_ notification: Notification) { if isVisible { setFrameTopLeftPoint(top) } }
}
