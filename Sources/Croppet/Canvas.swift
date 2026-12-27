import AppKit
import SwiftUI

/// The layer over the frozen screen: selecting an area, marking it up, producing the final image.
final class Canvas: NSView, NSTextViewDelegate {
    private enum Drag {
        case select(CGPoint)
        case move(from: CGPoint, original: CGRect)
        case resize(handle: Int, original: CGRect)
        case draw
    }

    let image: CGImage
    let state: ToolState
    /// Asked before a new selection starts, so another screen can give up its own or refuse.
    var mayStartSelection: () -> Bool = { true }
    var onClose: () -> Void = {}
    var onSave: (NSBitmapImageRep) -> Void = { _ in }

    private(set) var selection: CGRect?
    private(set) var annotations: [Annotation] = []
    private(set) var editor: NSTextView?
    /// The finished text being changed in the editor. It stays in the list, hidden, until the editor closes.
    private var editedIndex: Int?
    private var draft: Annotation?
    private var drag: Drag?
    private(set) var toolbar: NSHostingView<Toolbar>!
    private(set) var actions: NSHostingView<ActionBar>!
    private(set) var pickerPanel: NSHostingView<PickerPanel>!
    private(set) var picker: Picker?

    init(frame: CGRect, image: CGImage, state: ToolState) {
        self.image = image
        self.state = state
        super.init(frame: frame)
        toolbar = NSHostingView(rootView: Toolbar(
            state: state,
            toggle: { [weak self] in self?.togglePicker($0) },
            changed: { [weak self] in self?.toolChanged() }
        ))
        actions = NSHostingView(rootView: ActionBar(
            undo: { [weak self] in self?.undo() },
            save: { [weak self] in self?.saveImage() },
            copy: { [weak self] in self?.copyImage() },
            close: { [weak self] in self?.onClose() }
        ))
        pickerPanel = NSHostingView(rootView: PickerPanel(
            state: state,
            toggle: { [weak self] in self?.togglePicker($0) },
            changed: { [weak self] in self?.toolChanged() }
        ))
        for bar in bars {
            bar.isHidden = true
            addSubview(bar)
        }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    /// Back to front.
    private var bars: [NSView] { [actions, toolbar, pickerPanel] }

    private func isOnBar(_ p: CGPoint) -> Bool {
        bars.contains { !$0.isHidden && $0.frame.contains(p) }
    }

    // MARK: Selection

    func select(_ rect: CGRect?) {
        selection = rect
        refresh()
    }

    private static let handleSpots: [(x: CGFloat, y: CGFloat)] =
        [(0, 0), (0.5, 0), (1, 0), (0, 0.5), (1, 0.5), (0, 1), (0.5, 1), (1, 1)]

    private func handleCenters(_ r: CGRect) -> [CGPoint] {
        Self.handleSpots.map { CGPoint(x: r.minX + r.width * $0.x, y: r.minY + r.height * $0.y) }
    }

    private func handle(at p: CGPoint) -> Int? {
        guard let selection else { return nil }
        return handleCenters(selection).firstIndex { abs($0.x - p.x) <= 7 && abs($0.y - p.y) <= 7 }
    }

    private func location(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: min(max(p.x, 0), bounds.width).rounded(), y: min(max(p.y, 0), bounds.height).rounded())
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let p = location(event)
        if isOnBar(p) { return }
        if picker != nil {
            picker = nil
            return refresh()
        }
        let wasEditing = editor != nil
        commitText()

        if let selection, let handle = handle(at: p) {
            drag = .resize(handle: handle, original: selection)
        } else if let selection, selection.contains(p) {
            switch state.tool {
            case nil:
                drag = .move(from: p, original: selection)
            case .text:
                if let index = annotations.lastIndex(where: { $0.textRect(wrappingAt: selection.maxX).contains(p) }) {
                    editText(index, at: p)
                } else if !wasEditing {
                    beginText(at: p)
                }
                return
            case let tool?:
                draft = Annotation(tool: tool, color: state.color, width: state.width, points: [p])
                drag = .draw
            }
        } else if annotations.isEmpty, !wasEditing, mayStartSelection() {
            selection = nil
            drag = .select(p)
        }
        refresh()
    }

    override func mouseDragged(with event: NSEvent) {
        let p = location(event)
        switch drag {
        case .select(let anchor):
            selection = CGRect(from: anchor, to: p)
        case .move(let from, let original):
            selection = CGRect(
                x: min(max(original.minX + p.x - from.x, 0), bounds.width - original.width),
                y: min(max(original.minY + p.y - from.y, 0), bounds.height - original.height),
                width: original.width, height: original.height)
        case .resize(let handle, let r):
            let spot = Self.handleSpots[handle]
            selection = CGRect(
                from: CGPoint(x: spot.x == 0 ? p.x : r.minX, y: spot.y == 0 ? p.y : r.minY),
                to: CGPoint(x: spot.x == 1 ? p.x : r.maxX, y: spot.y == 1 ? p.y : r.maxY))
        case .draw:
            if draft?.tool == .pen || draft?.tool == .highlighter {
                draft?.points.append(p)
            } else if let first = draft?.points.first {
                draft?.points = [first, p]
            }
        case nil:
            return
        }
        refresh()
    }

    override func mouseUp(with event: NSEvent) {
        if let draft, draft.points.count > 1 { annotations.append(draft) }
        draft = nil
        drag = nil
        if let s = selection, s.width < 3 || s.height < 3 { selection = nil }
        refresh()
    }

    override func mouseMoved(with event: NSEvent) {
        let p = location(event)
        if isOnBar(p) {
            NSCursor.arrow.set()
        } else if let handle = handle(at: p) {
            if #available(macOS 15, *) {
                let positions: [NSCursor.FrameResizePosition] =
                    [.topLeft, .top, .topRight, .left, .right, .bottomLeft, .bottom, .bottomRight]
                NSCursor.frameResize(position: positions[handle], directions: .all).set()
            } else {
                NSCursor.crosshair.set()
            }
        } else if let selection, selection.contains(p), state.tool == nil {
            NSCursor.openHand.set()
        } else if let selection, selection.contains(p), state.tool == .text {
            NSCursor.iBeam.set()
        } else {
            NSCursor.crosshair.set()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, _ command: Command?, enabled: Bool = true) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            command?.shortcut.apply(to: item)
            item.target = self
            item.isEnabled = enabled
        }
        add("Copy", #selector(copyImage), .copy, enabled: selection != nil)
        add("Save…", #selector(saveImage), .save, enabled: selection != nil)
        menu.addItem(.separator())
        add("Undo", #selector(undo), .undo, enabled: !annotations.isEmpty || editor != nil)
        add("Select Entire Screen", #selector(selectEverything), .selectAll, enabled: annotations.isEmpty)
        menu.addItem(.separator())
        add("Cancel", #selector(cancel), nil)
        menu.items.last?.keyEquivalent = "\u{1b}"
        menu.items.last?.keyEquivalentModifierMask = []
        return menu
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onClose() } else { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        perform(event) || super.performKeyEquivalent(with: event)
    }

    /// The app has no menu bar of its own, so shortcuts are handled here.
    func perform(_ event: NSEvent) -> Bool {
        guard let shortcut = Shortcut(event: event) else { return false }
        // While typing, the usual text editing keys come first.
        if let editor {
            let hasSelection = editor.selectedRange().length > 0
            switch shortcut.label {
            case "⌘C" where hasSelection: editor.copy(nil); return true
            case "⌘X" where hasSelection: editor.cut(nil); return true
            case "⌘V": editor.pasteAsPlainText(nil); return true
            case "⌘A": editor.selectAll(nil); return true
            default: break
            }
        }
        switch Command.using(shortcut) {
        case .copy: copyImage()
        case .save: saveImage()
        case .undo: undo()
        case .selectAll: if annotations.isEmpty, editor == nil { selectEverything() }
        case .capture, nil: return false
        }
        return true
    }

    // MARK: Actions

    @objc private func cancel() { onClose() }

    @objc func selectEverything() {
        guard mayStartSelection() else { return }
        select(bounds)
    }

    /// While typing, this drops what was typed; otherwise the last mark.
    @objc func undo() {
        if editor != nil {
            removeEditor()
        } else {
            _ = annotations.popLast()
        }
        refresh()
    }

    @objc func copyImage() {
        guard let rep = render() else { return }
        let item = NSPasteboardItem()
        if let png = rep.representation(using: .png, properties: [:]) { item.setData(png, forType: .png) }
        if let tiff = rep.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        NSPasteboard.general.clearContents()
        guard NSPasteboard.general.writeObjects([item]) else { return NSSound.beep() }
        onClose()
    }

    @objc func saveImage() {
        if let rep = render() { onSave(rep) }
    }

    func togglePicker(_ kind: Picker) {
        picker = picker == kind ? nil : kind
        refresh()
    }

    private func toolChanged() {
        if state.tool != .text { commitText() }
        if let editor {
            let attributes = Annotation.textAttributes(color: state.color, width: state.width)
            editor.font = attributes[.font] as? NSFont
            editor.textColor = state.color
            editor.insertionPointColor = state.color
            // Lines break at the right edge of the selection.
            let room = Annotation.textWidth(from: editor.frame.minX, to: selection?.maxX ?? bounds.maxX, width: state.width)
            editor.textContainer?.size.width = room
            editor.maxSize.width = room
        }
        refresh()
    }

    // MARK: Text

    func beginText(at p: CGPoint) {
        let editor = TextEditor(frame: CGRect(x: p.x, y: p.y, width: 10, height: 10))
        editor.isRichText = false
        editor.drawsBackground = false
        editor.textContainerInset = .zero
        editor.textContainer?.lineFragmentPadding = 0
        editor.textContainer?.widthTracksTextView = false
        editor.textContainer?.size = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        editor.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        editor.isHorizontallyResizable = true
        editor.isVerticallyResizable = true
        editor.delegate = self
        self.editor = editor
        addSubview(editor, positioned: .below, relativeTo: actions)
        toolChanged()
        window?.makeFirstResponder(editor)
    }

    /// Opens finished text for changes, in its own colour and size, with the cursor where the user clicked.
    private func editText(_ index: Int, at p: CGPoint) {
        let mark = annotations[index]
        state.color = mark.color
        state.width = mark.width
        editedIndex = index
        beginText(at: mark.points[0])
        guard let editor else { return }
        editor.string = mark.text
        editor.sizeToFit()
        editor.setSelectedRange(NSRange(location: editor.characterIndexForInsertion(at: editor.convert(p, from: self)), length: 0))
    }

    /// Turns whatever is being typed into a mark on the image. Finished text that was emptied is removed.
    func commitText() {
        guard let editor else { return }
        let isBlank = editor.string.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let mark = Annotation(
            tool: .text, color: editor.textColor ?? state.color, width: state.width,
            points: [editor.frame.origin], text: editor.string)
        let index = editedIndex ?? annotations.count
        annotations.replaceSubrange(index..<(editedIndex == nil ? index : index + 1), with: isBlank ? [] : [mark])
        removeEditor()
        refresh()
    }

    private func removeEditor() {
        editor?.removeFromSuperview()
        editor = nil
        editedIndex = nil
        window?.makeFirstResponder(self)
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        guard selector == #selector(cancelOperation(_:)) else { return false }
        commitText()
        return true
    }

    // MARK: Drawing

    private func refresh() {
        needsDisplay = true
        guard let s = selection, drag == nil else {
            bars.forEach { $0.isHidden = true }
            return
        }
        placeBars(around: s)
    }

    /// The actions run left from the selection's bottom right corner and the tools run up from it.
    /// Both move to stay on screen and clear of each other.
    private func placeBars(around s: CGRect) {
        let screen = bounds.insetBy(dx: 8, dy: 8), gap: CGFloat = 10, space: CGFloat = 6
        func clamp(_ y: CGFloat, _ height: CGFloat) -> CGFloat { max(screen.minY, min(y, screen.maxY - height)) }

        // Below the selection; else above it; else inside its bottom edge.
        var row = CGRect(origin: CGPoint(x: 0, y: s.maxY + gap), size: actions.fittingSize)
        var right = s.maxX
        if row.maxY > screen.maxY { row.origin.y = s.minY - gap - row.height }
        if row.minY < screen.minY {
            row.origin.y = s.maxY - gap - row.height
            right -= gap
        }
        row.origin.x = max(screen.minX, min(right, screen.maxX) - row.width)

        /// The first place that is on screen and clear of the actions, else the first.
        func pick(_ places: [CGRect]) -> CGRect {
            places.first { screen.contains($0) && !$0.intersects(row) } ?? places[0]
        }

        // Right of the selection; else left of it; else inside its right edge.
        toolbar.rootView.picker = picker
        let size = toolbar.fittingSize
        var x = s.maxX + gap, bottom = s.maxY
        if x + size.width > screen.maxX { x = s.minX - gap - size.width }
        if x < screen.minX {
            x = s.maxX - gap - size.width
            bottom -= gap
        }
        let y = clamp(bottom - size.height, size.height)
        let column = pick([
            CGPoint(x: x, y: y),
            CGPoint(x: row.maxX + space, y: y),
            CGPoint(x: x, y: row.minY - space - size.height),
            CGPoint(x: row.minX - space - size.width, y: y),
        ].map { CGRect(origin: $0, size: size) })

        actions.frame = row
        toolbar.frame = column
        actions.isHidden = false
        toolbar.isHidden = false

        // The picker opens level with its button, to the right if there is room.
        pickerPanel.rootView.picker = picker
        pickerPanel.isHidden = picker == nil
        guard let picker else { return }
        let panel = pickerPanel.fittingSize
        let level = clamp(column.maxY - Toolbar.rise(of: picker) - panel.height / 2, panel.height)
        let fitsRight = column.maxX + space + panel.width <= screen.maxX
        let side = fitsRight ? column.maxX + space : column.minX - space - panel.width
        pickerPanel.frame = pick([level, row.minY - space - panel.height, row.maxY + space].map {
            CGRect(origin: CGPoint(x: side, y: $0), size: panel)
        })
    }

    override func draw(_ dirtyRect: NSRect) {
        let shade = NSBezierPath(rect: bounds)
        if let selection { shade.appendRect(selection) }
        shade.windingRule = .evenOdd
        NSColor.black.withAlphaComponent(0.45).setFill()
        shade.fill()
        guard let selection else { return }

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: selection).addClip()
        for (index, mark) in annotations.enumerated() where index != editedIndex { mark.draw(wrappingAt: selection.maxX) }
        draft?.draw(wrappingAt: selection.maxX)
        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.setStroke()
        NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5)).stroke()
        for c in handleCenters(selection) {
            let dot = NSBezierPath(ovalIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8))
            NSColor.white.setFill()
            dot.fill()
            NSColor.controlAccentColor.setStroke()
            dot.stroke()
        }

        let px = pixelRect(selection)
        let label = "\(Int(px.width)) × \(Int(px.height))" as NSString
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium), .foregroundColor: NSColor.white,
        ]
        let size = label.size(withAttributes: attributes)
        // Above the selection; else inside it; else beside whichever bar is in the way.
        let above = CGRect(
            x: selection.minX, y: selection.minY - size.height - 14, width: size.width + 12, height: size.height + 6)
        let inside = above.offsetBy(dx: 0, dy: size.height + 22)
        let shown = [toolbar, actions].compactMap { $0 as NSView? }.filter { !$0.isHidden }.map(\.frame)
        let beside = shown.flatMap { bar in
            [bar.maxX + 8, bar.minX - 8 - above.width].map { inside.offsetBy(dx: $0 - inside.minX, dy: 0) }
        }
        let box = ([above, inside] + beside).first { box in
            bounds.contains(box) && !shown.contains { $0.intersects(box) }
        } ?? inside
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: box, xRadius: 5, yRadius: 5).fill()
        label.draw(at: CGPoint(x: box.minX + 6, y: box.minY + 3), withAttributes: attributes)
    }

    // MARK: Output

    private func pixelRect(_ r: CGRect) -> CGRect {
        let scale = CGFloat(image.width) / bounds.width
        return CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale)
            .integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }

    /// The selected area at full resolution with every mark drawn on it.
    func render() -> NSBitmapImageRep? {
        commitText()
        guard let selection else { return nil }
        let px = pixelRect(selection)
        let scale = CGFloat(image.width) / bounds.width
        func context(_ space: CGColorSpace) -> CGContext? {
            CGContext(data: nil, width: Int(px.width), height: Int(px.height), bitsPerComponent: 8, bytesPerRow: 0,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        guard let crop = image.cropping(to: px),
              let ctx = image.colorSpace.flatMap(context) ?? context(CGColorSpace(name: CGColorSpace.sRGB)!)
        else { return nil }
        ctx.draw(crop, in: CGRect(origin: .zero, size: px.size))
        ctx.translateBy(x: -px.minX, y: px.height + px.minY)
        ctx.scaleBy(x: scale, y: -scale)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        annotations.forEach { $0.draw(wrappingAt: selection.maxX) }
        NSGraphicsContext.restoreGraphicsState()

        guard let result = ctx.makeImage() else { return nil }
        let rep = NSBitmapImageRep(cgImage: result)
        rep.size = CGSize(width: px.width / scale, height: px.height / scale)
        return rep
    }
}

/// Right-clicking while typing should offer to copy the image, not the text.
private final class TextEditor: NSTextView {
    override func menu(for event: NSEvent) -> NSMenu? { superview?.menu(for: event) }
}
