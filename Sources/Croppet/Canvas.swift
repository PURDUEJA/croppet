import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The layer over the frozen screen: selecting an area, marking it up, producing the final image.
final class Canvas: NSView, NSTextViewDelegate {
    private enum Drag {
        case select(CGPoint)
        /// Every point the right button has been dragged through.
        case lasso([CGPoint])
        case move(from: CGPoint, original: CGRect)
        case resize(handle: Int, original: CGRect)
        case draw
        case moveGif(Int, from: CGPoint, original: CGRect)
        /// The corner opposite the one being dragged stays put.
        case resizeGif(Int, corner: Int, original: CGRect)
    }

    let image: CGImage
    let state: ToolState
    /// Asked before a new selection starts, so another screen can give up its own or refuse.
    var mayStartSelection: () -> Bool = { true }
    var onClose: () -> Void = {}
    var onCopy: () -> Void = {}
    var onSave: (Output) -> Void = { _ in }

    /// Copies as soon as an area is selected, without showing any tools.
    var copiesAtOnce = false

    private(set) var selection: CGRect?
    /// The outline drawn with the right button, as fractions of the selection, so it moves and stretches with it.
    private var lasso: [CGPoint]?
    /// Where the right button went down, until it is clear whether this is a click or a lasso.
    private var rightPress: CGPoint?
    private var lastPoint = CGPoint.zero
    private(set) var annotations: [Annotation] = []
    private(set) var editor: NSTextView?
    /// The finished text being changed in the editor. It stays in the list, hidden, until the editor closes.
    private var editedIndex: Int?
    private var draft: Annotation?
    private var drag: Drag?
    private var export: Task<Void, Never>?
    private var timer: Timer?
    private var shownFrames: [Int] = []
    private(set) var toolbar: NSHostingView<Toolbar>!
    private(set) var actions: NSHostingView<ActionBar>!
    private(set) var pickerPanel: NSHostingView<PickerPanel>!
    private(set) var picker: Picker? {
        didSet {
            guard oldValue == .gif, picker != .gif else { return }
            // Close the picker first, so that clearing its search does not start a new one.
            pickerPanel.rootView.picker = picker
            state.gifs.query = ""
        }
    }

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
            changed: { [weak self] in self?.toolChanged() },
            addGif: { [weak self] in self?.add($0) }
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
        lasso = nil
        if rect == nil { picker = nil }
        refresh()
    }

    /// The lasso's outline on the screen. Nil when the selection is a plain box.
    private var outline: CGPath? {
        guard let selection, let lasso else { return nil }
        let path = CGMutablePath()
        path.addLines(between: lasso.map {
            CGPoint(x: selection.minX + $0.x * selection.width, y: selection.minY + $0.y * selection.height)
        })
        path.closeSubpath()
        return path
    }

    private func follow(_ points: [CGPoint]) {
        let xs = points.map(\.x), ys = points.map(\.y)
        let box = CGRect(from: CGPoint(x: xs.min()!, y: ys.min()!), to: CGPoint(x: xs.max()!, y: ys.max()!))
        selection = box
        lasso = points.map {
            CGPoint(x: ($0.x - box.minX) / max(box.width, 1), y: ($0.y - box.minY) / max(box.height, 1))
        }
    }

    /// Where the opposite corner goes to make a square, as large as the drag but never past the edge of the screen.
    private func square(from a: CGPoint, to p: CGPoint) -> CGPoint {
        let left = p.x < a.x, up = p.y < a.y
        let room = min(left ? a.x : bounds.width - a.x, up ? a.y : bounds.height - a.y)
        let side = min(max(abs(p.x - a.x), abs(p.y - a.y)), room)
        return CGPoint(x: a.x + (left ? -side : side), y: a.y + (up ? -side : side))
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

    // MARK: GIFs

    /// Stickers and emojis that keep still can go in a PNG.
    private var isMoving: Bool { annotations.contains { $0.clip?.isMoving == true } }

    /// Hundredths of a second, for choosing which frame to show.
    private var now: Int { Int(CACurrentMediaTime() * 100) }

    private static let gifCorners: [(x: CGFloat, y: CGFloat)] = [(0, 0), (1, 0), (0, 1), (1, 1)]

    private func corner(_ index: Int, of r: CGRect) -> CGPoint {
        CGPoint(x: r.minX + r.width * Self.gifCorners[index].x, y: r.minY + r.height * Self.gifCorners[index].y)
    }

    /// The topmost GIF here that can be moved, and its corner if that is what is here.
    private func gif(at p: CGPoint) -> (index: Int, corner: Int?)? {
        guard state.tool == nil, let selection, selection.contains(p) else { return nil }
        for (index, mark) in annotations.enumerated().reversed() where mark.clip != nil {
            let corner = Self.gifCorners.indices.first {
                let c = self.corner($0, of: mark.rect)
                return abs(c.x - p.x) <= 7 && abs(c.y - p.y) <= 7
            }
            if corner != nil || mark.rect.contains(p) { return (index, corner) }
        }
        return nil
    }

    /// Puts a GIF in the middle of the selection, ready to be moved.
    func add(_ clip: GifClip) {
        guard let selection else { return }
        commitText()
        let fit = min(1, selection.width * 0.5 / clip.size.width, selection.height * 0.5 / clip.size.height)
        let size = CGSize(width: max(clip.size.width * fit, 1), height: max(clip.size.height * fit, 1))
        annotations.append(Annotation(clip: clip, rect: CGRect(
            x: selection.midX - size.width / 2, y: selection.midY - size.height / 2, width: size.width, height: size.height)))
        state.tool = nil
        picker = nil
        refresh()
    }

    @objc private func removeGif(_ item: NSMenuItem) {
        guard annotations.indices.contains(item.tag), annotations[item.tag].clip != nil else { return }
        annotations.remove(at: item.tag)
        refresh()
    }

    private func updateTimer() {
        guard isMoving else {
            timer?.invalidate()
            timer = nil
            return
        }
        guard timer == nil else { return }
        let timer = Timer(timeInterval: 1 / 30, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated { self.showNextFrames() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func showNextFrames() {
        let gifs = annotations.filter { $0.clip != nil }, now = now
        let frames = gifs.map { $0.clip!.index(at: now) }
        if frames.count == shownFrames.count {
            for (index, gif) in gifs.enumerated() where frames[index] != shownFrames[index] {
                setNeedsDisplay(gif.rect.insetBy(dx: -6, dy: -6))
            }
        } else {
            needsDisplay = true
        }
        shownFrames = frames
    }

    private func location(_ event: NSEvent) -> CGPoint {
        let p = convert(event.locationInWindow, from: nil)
        return CGPoint(x: min(max(p.x, 0), bounds.width).rounded(), y: min(max(p.y, 0), bounds.height).rounded())
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard export == nil, !isLassoing else { return }
        let p = location(event)
        if isOnBar(p) { return }
        rightPress = nil
        if picker != nil {
            picker = nil
            return refresh()
        }
        let wasEditing = editor != nil
        commitText()

        if let selection, let handle = handle(at: p) {
            drag = .resize(handle: handle, original: selection)
        } else if let gif = gif(at: p) {
            let original = annotations[gif.index].rect
            drag = gif.corner.map { .resizeGif(gif.index, corner: $0, original: original) }
                ?? .moveGif(gif.index, from: p, original: original)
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
            lasso = nil
            drag = .select(p)
        }
        refresh()
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isLassoing else { return }
        drag(to: location(event), square: event.modifierFlags.contains(.shift))
    }

    /// Shift takes effect at once, even while the mouse is still.
    override func flagsChanged(with event: NSEvent) {
        switch drag {
        case .select, .resize: drag(to: lastPoint, square: event.modifierFlags.contains(.shift))
        default: super.flagsChanged(with: event)
        }
    }

    private func drag(to p: CGPoint, square isSquare: Bool) {
        lastPoint = p
        switch drag {
        case .select(let anchor):
            selection = CGRect(from: anchor, to: isSquare ? square(from: anchor, to: p) : p)
        case .lasso(let points):
            guard p != points.last else { return }
            drag = .lasso(points + [p])
            follow(points + [p])
        case .move(let from, let original):
            selection = CGRect(
                x: min(max(original.minX + p.x - from.x, 0), bounds.width - original.width),
                y: min(max(original.minY + p.y - from.y, 0), bounds.height - original.height),
                width: original.width, height: original.height)
        case .resize(let handle, let r):
            let spot = Self.handleSpots[handle]
            var p = p
            if isSquare, spot.x != 0.5, spot.y != 0.5 {
                p = square(from: CGPoint(x: spot.x == 0 ? r.maxX : r.minX, y: spot.y == 0 ? r.maxY : r.minY), to: p)
            }
            selection = CGRect(
                from: CGPoint(x: spot.x == 0 ? p.x : r.minX, y: spot.y == 0 ? p.y : r.minY),
                to: CGPoint(x: spot.x == 1 ? p.x : r.maxX, y: spot.y == 1 ? p.y : r.maxY))
        case .moveGif(let index, let from, let original):
            guard annotations.indices.contains(index), let selection else { return }
            // Its middle stays inside the selection, so it can always be picked up again.
            let x = min(max(original.midX + p.x - from.x, selection.minX), selection.maxX)
            let y = min(max(original.midY + p.y - from.y, selection.minY), selection.maxY)
            annotations[index].rect = CGRect(
                x: x - original.width / 2, y: y - original.height / 2, width: original.width, height: original.height)
        case .resizeGif(let index, let corner, let original):
            guard annotations.indices.contains(index) else { return }
            let spot = Self.gifCorners[corner], fixed = self.corner(3 - corner, of: original)
            let shape = original.width / original.height
            let across = spot.x == 1 ? p.x - fixed.x : fixed.x - p.x, down = spot.y == 1 ? p.y - fixed.y : fixed.y - p.y
            let width = max(across, down * shape, 20, 20 * shape)
            annotations[index].rect = CGRect(from: fixed, to: CGPoint(
                x: fixed.x + (spot.x == 1 ? width : -width), y: fixed.y + (spot.y == 1 ? width : -width) / shape))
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
        if !isLassoing { endDrag() }
    }

    private func endDrag() {
        guard drag != nil else { return }
        if let draft, draft.points.count > 1 { annotations.append(draft) }
        draft = nil
        drag = nil
        if let s = selection, s.width < 3 || s.height < 3 { select(nil) }
        refresh()
        if copiesAtOnce, selection != nil { copyImage() }
    }

    private var isLassoing: Bool {
        if case .lasso = drag { true } else { false }
    }

    /// Outside the selection the right button can draw a lasso, so its menu waits for the button to come up.
    override func rightMouseDown(with event: NSEvent) {
        let p = location(event)
        guard event.type == .rightMouseDown, export == nil, drag == nil, annotations.isEmpty, editor == nil, !isOnBar(p),
              selection?.contains(p) != true else { return super.rightMouseDown(with: event) }
        rightPress = p
    }

    override func rightMouseDragged(with event: NSEvent) {
        let p = location(event)
        if let start = rightPress, hypot(p.x - start.x, p.y - start.y) >= 4, mayStartSelection() {
            rightPress = nil
            select(nil)
            drag = .lasso([start])
        }
        if isLassoing { drag(to: p, square: false) }
    }

    override func rightMouseUp(with event: NSEvent) {
        if isLassoing { return endDrag() }
        guard rightPress != nil else { return super.rightMouseUp(with: event) }
        rightPress = nil
        if let menu = menu(for: event) { NSMenu.popUpContextMenu(menu, with: event, for: self) }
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
        } else if let corner = gif(at: p)?.corner {
            if #available(macOS 15, *) {
                let positions: [NSCursor.FrameResizePosition] = [.topLeft, .topRight, .bottomLeft, .bottomRight]
                NSCursor.frameResize(position: positions[corner], directions: .all).set()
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
        guard export == nil else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        func add(_ title: String, _ action: Selector, _ command: Command?, enabled: Bool = true) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: "")
            command?.shortcut?.apply(to: item)
            item.target = self
            item.isEnabled = enabled
        }
        add("Copy", #selector(copyImage), .copy, enabled: selection != nil)
        add("Save…", #selector(saveImage), .save, enabled: selection != nil)
        menu.addItem(.separator())
        add("Undo", #selector(undo), .undo, enabled: !annotations.isEmpty || editor != nil)
        if let gif = gif(at: location(event)) {
            add("Remove Picture", #selector(removeGif), nil)
            menu.items.last?.tag = gif.index
        }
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
        if event.keyCode == 53, picker == .gif {
            togglePicker(.gif)
            return true
        }
        guard export == nil, let shortcut = Shortcut(event: event) else { return false }
        // While typing, on the picture or in the GIF search, the usual text editing keys come first.
        if let editor = window?.firstResponder as? NSTextView ?? editor {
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
        case .capture, .copyArea, .copyScreen, nil: return false
        }
        return true
    }

    // MARK: Actions

    @objc private func cancel() { onClose() }

    @objc func selectEverything() {
        guard mayStartSelection() else { return }
        select(bounds)
        if copiesAtOnce { copyImage() }
    }

    /// While typing, this drops what was typed; otherwise the last mark.
    @objc func undo() {
        picker = nil
        if editor != nil {
            removeEditor()
        } else {
            _ = annotations.popLast()
        }
        refresh()
    }

    @objc func copyImage() {
        if isMoving { return copyGif() }
        guard let rep = render() else { return }
        guard Self.copy(rep) else { return NSSound.beep() }
        onCopy()
        onClose()
    }

    static func copy(_ rep: NSBitmapImageRep) -> Bool {
        let item = NSPasteboardItem()
        if let png = rep.representation(using: .png, properties: [:]) { item.setData(png, forType: .png) }
        if let tiff = rep.tiffRepresentation { item.setData(tiff, forType: .tiff) }
        NSPasteboard.general.clearContents()
        return NSPasteboard.general.writeObjects([item])
    }

    /// Closes straight away; the GIF is made while the person gets on with things.
    private func copyGif() {
        commitText()
        guard let picture else { return }
        guard CopiedGif.copy(picture) else { return NSSound.beep() }
        onCopy()
        onClose()
    }

    @objc func saveImage() {
        if isMoving { return exportGif { [weak self] in self?.onSave(Output(data: $0, type: .gif)) } }
        picker = nil
        refresh()
        guard let png = render()?.representation(using: .png, properties: [:]) else { return }
        onSave(Output(data: png, type: .png))
    }

    func togglePicker(_ kind: Picker) {
        picker = picker == kind ? nil : kind
        if picker == .gif { commitText() }
        refresh()
        if picker == .gif { focusSearch() }
    }

    /// Lets the user search without clicking the box. SwiftUI's own way misses the first time, as the panel is still hidden.
    private func focusSearch() {
        func field(in view: NSView) -> NSTextField? {
            (view as? NSTextField).flatMap { $0.isEditable ? $0 : nil } ?? view.subviews.lazy.compactMap(field).first
        }
        pickerPanel.layoutSubtreeIfNeeded()
        if let field = field(in: pickerPanel) { window?.makeFirstResponder(field) }
    }

    private func toolChanged() {
        picker = nil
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
        updateTimer()
        // Leaving the GIF search gives the keyboard back.
        if picker != .gif, editor == nil, let window, window.firstResponder !== self { window.makeFirstResponder(self) }
        guard let s = selection, drag == nil, export == nil else {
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
        NSColor.black.withAlphaComponent(0.45).setFill()
        bounds.fill()
        guard let selection else { return }
        let outline = outline.map(NSBezierPath.init(cgPath:)) ?? NSBezierPath(rect: selection)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current?.compositingOperation = .clear
        outline.fill()
        NSGraphicsContext.restoreGraphicsState()

        NSGraphicsContext.saveGraphicsState()
        outline.addClip()
        let now = now
        for (index, mark) in annotations.enumerated() where index != editedIndex { mark.draw(wrappingAt: selection.maxX, at: now) }
        draft?.draw(wrappingAt: selection.maxX)
        NSGraphicsContext.restoreGraphicsState()
        if state.tool == nil {
            for mark in annotations where mark.clip != nil { (0..<4).forEach { drawDot(corner($0, of: mark.rect)) } }
        }

        NSColor.white.setStroke()
        if lasso != nil {
            outline.stroke()
            NSColor.white.withAlphaComponent(0.4).setStroke()
        }
        if !isLassoing {
            NSBezierPath(rect: selection.insetBy(dx: -0.5, dy: -0.5)).stroke()
            handleCenters(selection).forEach(drawDot)
        }

        let px = pixelRect(selection)
        let label = (export == nil ? "\(Int(px.width)) × \(Int(px.height))" : "Making GIF…") as NSString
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

    private func drawDot(_ c: CGPoint) {
        let dot = NSBezierPath(ovalIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8))
        NSColor.white.setFill()
        dot.fill()
        NSColor.controlAccentColor.setStroke()
        dot.stroke()
    }

    // MARK: Output

    private func pixelRect(_ r: CGRect) -> CGRect {
        let scale = CGFloat(image.width) / bounds.width
        return CGRect(x: r.minX * scale, y: r.minY * scale, width: r.width * scale, height: r.height * scale)
            .integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }

    var picture: Picture? {
        selection.map {
            Picture(image: image, area: pixelRect($0), scale: CGFloat(image.width) / bounds.width,
                    edge: $0.maxX, annotations: annotations, outline: outline)
        }
    }

    /// The selected area at full resolution with every mark drawn on it. GIFs show their first frame.
    func render() -> NSBitmapImageRep? {
        commitText()
        guard let picture, let result = picture.bitmap() else { return nil }
        let rep = NSBitmapImageRep(cgImage: result)
        rep.size = CGSize(width: picture.area.width / picture.scale, height: picture.area.height / picture.scale)
        return rep
    }

    /// Makes the moving version in the background, then hands it over unless the overlay has closed.
    private func exportGif(_ done: @escaping (Data) -> Void) {
        commitText()
        guard export == nil, let picture else { return }
        picker = nil
        export = Task { [weak self] in
            let work = Task.detached(priority: .userInitiated) { picture.gif() }
            let data = await withTaskCancellationHandler { await work.value } onCancel: { work.cancel() }
            guard let self, !Task.isCancelled else { return }
            export = nil
            refresh()
            if let data { done(data) } else { NSSound.beep() }
        }
        refresh()
    }

    /// Called when the overlay closes.
    func stop() {
        export?.cancel()
        export = nil
        timer?.invalidate()
        timer = nil
        picker = nil
    }
}

/// Right-clicking while typing should offer to copy the image, not the text.
private final class TextEditor: NSTextView {
    override func menu(for event: NSEvent) -> NSMenu? { superview?.menu(for: event) }
}
