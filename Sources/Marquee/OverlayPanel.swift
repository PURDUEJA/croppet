import AppKit

/// Covers one screen with its frozen picture and the canvas on top.
final class OverlayPanel: NSPanel {
    let canvas: Canvas

    init(frame: CGRect, image: CGImage, state: ToolState) {
        let bounds = CGRect(origin: .zero, size: frame.size)
        canvas = Canvas(frame: bounds, image: image, state: state)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Above the menu bar and Dock, but below pop-up menus so the right-click menu shows.
        level = NSWindow.Level(NSWindow.Level.popUpMenu.rawValue - 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        acceptsMouseMovedEvents = true
        allowsToolTipsWhenApplicationIsInactive = true

        let background = NSView(frame: bounds)
        background.layer = CALayer()
        background.layer?.contents = image
        background.wantsLayer = true
        contentView = NSView(frame: bounds)
        contentView?.addSubview(background)
        contentView?.addSubview(canvas)
        setFrame(frame, display: false)
        makeFirstResponder(canvas)
    }

    override var canBecomeKey: Bool { true }

    // AppKit offers only some key presses as shortcuts; ⌥ and function keys arrive here instead.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, canvas.perform(event) { return }
        super.sendEvent(event)
    }

    // Keep AppKit from nudging the window below the menu bar.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}
