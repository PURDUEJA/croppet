import AppKit
import SwiftUI

/// Says "Copied", or another word or two, for a moment in the corner by the menu bar. It is silent, and clicks go straight through it.
final class CopiedNote: NSPanel {
    private(set) static var current: CopiedNote?

    static func show(_ text: String = "Copied", on screen: NSScreen) {
        current?.close()
        let note = CopiedNote(text, corner: CGPoint(x: screen.visibleFrame.maxX - 12, y: screen.visibleFrame.maxY - 12))
        current = note
        note.alphaValue = 0
        note.orderFrontRegardless()
        note.fade(to: 1)
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested, userInfo: [.announcement: text])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
            note.fade(to: 0) {
                note.close()
                if current === note { current = nil }
            }
        }
    }

    private init(_ text: String, corner: CGPoint) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        backgroundColor = .clear
        isOpaque = false
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        let view = NSHostingView(rootView: Label(text, systemImage: "checkmark")
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color(white: 0.13), in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.15)))
            .fixedSize())
        contentView = view
        let size = view.fittingSize
        setFrame(CGRect(x: corner.x - size.width, y: corner.y - size.height, width: size.width, height: size.height), display: true)
    }

    private func fade(to alpha: CGFloat, then done: @escaping () -> Void = {}) {
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            animator().alphaValue = alpha
        }, completionHandler: done)
    }
}
