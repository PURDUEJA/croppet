import AppKit
import Carbon.HIToolbox
import Testing
@testable import Croppet

/// Drives the real overlay with synthetic mouse events over a plain white 400×300 "screen" at 2x.
@MainActor
@Suite(.serialized)
struct CanvasTests {
    let state = ToolState()
    let panel: OverlayPanel
    var canvas: Canvas { panel.canvas }

    init() {
        _ = NSApplication.shared
        let ctx = CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(.white)
        ctx.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
        // Blue strip along the top, to catch an upside-down or offset crop.
        ctx.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 560, width: 800, height: 40))
        panel = OverlayPanel(frame: CGRect(x: 0, y: 0, width: 400, height: 300), image: ctx.makeImage()!, state: state)
    }

    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 300 - y), modifierFlags: flags, timestamp: 0,
                           windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    func drag(_ x0: CGFloat, _ y0: CGFloat, _ x1: CGFloat, _ y1: CGFloat, _ flags: NSEvent.ModifierFlags = []) {
        canvas.mouseDown(with: mouse(.leftMouseDown, x0, y0, flags))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, x1, y1, flags))
        canvas.mouseUp(with: mouse(.leftMouseUp, x1, y1, flags))
    }

    func lasso(_ points: (CGFloat, CGFloat)...) {
        canvas.rightMouseDown(with: mouse(.rightMouseDown, points[0].0, points[0].1))
        for p in points.dropFirst() { canvas.rightMouseDragged(with: mouse(.rightMouseDragged, p.0, p.1)) }
        canvas.rightMouseUp(with: mouse(.rightMouseUp, points.last!.0, points.last!.1))
    }

    func alpha(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> CGFloat { rep.colorAt(x: x, y: y)?.alphaComponent ?? -1 }

    func isRed(_ rep: NSBitmapImageRep, _ x: Int, _ y: Int) -> Bool {
        guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
        return c.redComponent > 0.8 && c.greenComponent < 0.5 && c.blueComponent < 0.5
    }

    @Test func selectMoveAndResize() {
        drag(200, 150, 100, 50)
        #expect(canvas.selection == CGRect(x: 100, y: 50, width: 100, height: 100))
        drag(150, 120, 170, 130)
        #expect(canvas.selection == CGRect(x: 120, y: 60, width: 100, height: 100))
        drag(220, 160, 240, 200)
        #expect(canvas.selection == CGRect(x: 120, y: 60, width: 120, height: 140))
        drag(150, 120, 0, 0)
        #expect(canvas.selection?.origin == .zero)
    }

    @Test func shiftMakesASquareThatStaysOnScreen() {
        drag(100, 50, 160, 150, .shift)
        #expect(canvas.selection == CGRect(x: 100, y: 50, width: 100, height: 100))
        // By a corner, the opposite one stays put.
        drag(200, 150, 180, 100, .shift)
        #expect(canvas.selection == CGRect(x: 100, y: 50, width: 80, height: 80))
        canvas.select(nil)
        drag(300, 200, 0, 190, .shift)
        #expect(canvas.selection == CGRect(x: 100, y: 0, width: 200, height: 200))
        // Pressing Shift counts at once, and letting go gives the free shape back.
        canvas.select(nil)
        canvas.mouseDown(with: mouse(.leftMouseDown, 10, 10))
        canvas.mouseDragged(with: mouse(.leftMouseDragged, 60, 30))
        func shift(_ flags: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                             characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(kVK_Shift))!
        }
        canvas.flagsChanged(with: shift(.shift))
        #expect(canvas.selection == CGRect(x: 10, y: 10, width: 50, height: 50))
        canvas.flagsChanged(with: shift([]))
        #expect(canvas.selection == CGRect(x: 10, y: 10, width: 50, height: 20))
        canvas.mouseUp(with: mouse(.leftMouseUp, 60, 30))
    }

    @Test func lassoKeepsOnlyWhatIsInsideIt() throws {
        // A triangle with its right angle at the bottom left.
        lasso((100, 100), (100, 200), (200, 200))
        #expect(canvas.selection == CGRect(x: 100, y: 100, width: 100, height: 100))
        func check() throws {
            let rep = try #require(canvas.render())
            #expect(rep.pixelsWide == 200 && rep.pixelsHigh == 200)
            #expect(alpha(rep, 40, 160) == 1 && alpha(rep, 160, 40) == 0)
            let png = try #require(rep.representation(using: .png, properties: [:]).flatMap(NSBitmapImageRep.init(data:)))
            #expect(alpha(png, 40, 160) == 1 && alpha(png, 160, 40) == 0)
        }
        try check()
        // The shape moves along with the selection, and marks outside it are cut off too.
        drag(120, 180, 140, 200)
        #expect(canvas.selection == CGRect(x: 120, y: 120, width: 100, height: 100))
        state.tool = .box
        state.width = 8
        drag(130, 130, 210, 210)
        try check()
        let marked = try #require(canvas.render())
        #expect(isRed(marked, 20, 100) && alpha(marked, 100, 20) == 0)
    }

    @Test func lassoStretchesAndGivesWayToABox() throws {
        lasso((100, 100), (100, 200), (200, 200))
        drag(200, 200, 300, 200)
        #expect(canvas.selection == CGRect(x: 100, y: 100, width: 200, height: 100))
        let wide = try #require(canvas.render())
        #expect(wide.pixelsWide == 400 && alpha(wide, 180, 120) == 1 && alpha(wide, 220, 80) == 0)
        drag(20, 20, 60, 60)
        #expect(canvas.selection == CGRect(x: 20, y: 20, width: 40, height: 40))
        let box = try #require(canvas.render())
        #expect(alpha(box, 79, 0) == 1)
        // Lines that cross leave no holes, and a flick too thin to use selects nothing.
        canvas.select(nil)
        lasso((100, 100), (200, 100), (200, 200), (100, 200), (100, 100), (200, 100), (200, 200), (100, 200))
        let twice = try #require(canvas.render())
        #expect(alpha(twice, 100, 100) == 1)
        lasso((10, 10), (40, 10))
        #expect(canvas.selection == nil)
    }

    @Test func lassoedGifsAreSeeThroughOutsideTheLine() throws {
        lasso((100, 100), (100, 200), (200, 200))
        canvas.add(try #require(GifClip(data: GifTests.file(width: 20, height: 20, delays: [0.1, 0.1]))))
        let gif = try #require(canvas.picture?.gif())
        let clip = try #require(GifClip(data: gif))
        #expect(clip.frames.count == 2)
        for frame in clip.frames {
            let rep = NSBitmapImageRep(cgImage: frame)
            #expect(alpha(rep, 40, 160) == 1 && alpha(rep, 160, 40) == 0)
        }
    }

    @Test func instantCaptureCopiesAsSoonAsAnAreaIsSelected() throws {
        let restore = keepClipboard()
        defer { restore() }
        var closed = 0, noted = 0
        canvas.onClose = { closed += 1 }
        canvas.onCopy = { noted += 1 }
        canvas.copiesAtOnce = true
        drag(100, 100, 101, 101)
        #expect(closed == 0)
        drag(100, 100, 200, 150)
        #expect(closed == 1)
        let rep = try #require(NSPasteboard.general.data(forType: .png).flatMap(NSBitmapImageRep.init(data:)))
        #expect(rep.pixelsWide == 200 && rep.pixelsHigh == 100)
        canvas.select(nil)
        lasso((100, 100), (100, 200), (200, 200))
        #expect(closed == 2)
        canvas.selectEverything()
        #expect(closed == 3 && noted == 3)
    }

    @Test func copiedNoteStaysOutOfTheWayAndLeaves() async throws {
        let screen = try #require(NSScreen.main)
        CopiedNote.show(on: screen)
        let first = try #require(CopiedNote.current)
        #expect(first.isVisible && first.ignoresMouseEvents && !first.isKeyWindow)
        #expect(screen.visibleFrame.contains(first.frame) && first.frame.width < 120 && first.frame.height < 40)
        // Copying again replaces it, rather than piling up.
        CopiedNote.show(on: screen)
        #expect(!first.isVisible && CopiedNote.current !== first)
        try await Task.sleep(for: .seconds(3))
        #expect(CopiedNote.current == nil)
    }

    @Test func eachSignatureStartsAfreshWithPermissionOnce() throws {
        let name = "io.github.purdueja.croppet.tests", settings = try #require(UserDefaults(suiteName: name))
        settings.removePersistentDomain(forName: name)
        defer { settings.removePersistentDomain(forName: name) }
        settings.set(true, forKey: "askedForScreenRecording")  // Coming from 1.0.
        #expect(Permission.needsFreshStart(for: "a", in: settings) && !Permission.needsFreshStart(for: "a", in: settings))
        #expect(Permission.needsFreshStart(for: "b", in: settings) && !Permission.needsFreshStart(for: "b", in: settings))
        #expect(Permission.signature != "unsigned")
    }

    @Test func onlyNewerVersionsAreOffered() {
        func newer(_ tag: String) -> String? { Updates.newer("https://github.com/PURDUEJA/croppet/releases/tag/\(tag)", than: "1.9.0") }
        #expect(newer("v1.10.0") == "1.10.0" && newer("v2.0.0") == "2.0.0")
        for tag in ["v1.9.0", "v1.8.9", "v0.10.0", "v2", "v2.0.0-beta", "v2.0.0/x", ""] { #expect(newer(tag) == nil, "\(tag)") }
        #expect(Updates.newer("https://example.com/PURDUEJA/croppet/releases/tag/v2.0.0", than: "1.9.0") == nil)
    }

    /// Only an undamaged copy of the version that was asked for may replace the app.
    @Test func onlyTheRightUpdateIsAccepted() throws {
        let files = FileManager.default, app = files.temporaryDirectory.appending(path: "\(UUID().uuidString)/Croppet.app")
        defer { try? files.removeItem(at: app.deletingLastPathComponent()) }
        func make(id: String = "io.github.purdueja.croppet", version: String = "2.0.0", oldest: String = "14.0") throws {
            try? files.removeItem(at: app)
            try files.createDirectory(at: app.appending(path: "Contents/MacOS"), withIntermediateDirectories: true)
            try files.copyItem(atPath: "/usr/bin/true", toPath: app.path + "/Contents/MacOS/Croppet")
            let info = ["CFBundleIdentifier": id, "CFBundleShortVersionString": version, "LSMinimumSystemVersion": oldest,
                        "CFBundleExecutable": "Croppet", "CFBundlePackageType": "APPL"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: app.appending(path: "Contents/Info.plist"))
            let sign = try Process.run(URL(filePath: "/usr/bin/codesign"), arguments: ["--force", "--sign", "-", app.path])
            sign.waitUntilExit()
        }
        let anyone = #"identifier "io.github.purdueja.croppet""#
        try make()
        #expect(!Updates.isCroppet("2.0.0", at: app), "not signed with Croppet's certificate")
        #expect(Updates.isCroppet("2.0.0", at: app, signed: anyone))
        #expect(!Updates.isCroppet("2.0.1", at: app, signed: anyone))
        try Data("changed".utf8).write(to: app.appending(path: "Contents/extra"))
        #expect(!Updates.isCroppet("2.0.0", at: app, signed: anyone))
        try make(id: "com.example.other")
        #expect(!Updates.isCroppet("2.0.0", at: app, signed: #"identifier "com.example.other""#))
        try make(oldest: "99.0")
        #expect(!Updates.isCroppet("2.0.0", at: app, signed: anyone))
    }

    @Test func cropIsFullResolutionAndRightWayUp() throws {
        drag(50, 0, 150, 60)
        let rep = try #require(canvas.render())
        #expect(rep.pixelsWide == 200 && rep.pixelsHigh == 120)
        #expect(rep.size == CGSize(width: 100, height: 60))
        #expect(try #require(rep.colorAt(x: 100, y: 10)).redComponent < 0.2)
        #expect(try #require(rep.colorAt(x: 100, y: 100)).redComponent > 0.9)
    }

    @Test func everyShapeLandsWhereItWasDrawn() throws {
        drag(50, 50, 350, 250)
        for tool in Tool.allCases where tool != .text && tool != .highlighter {
            state.tool = tool
            drag(100, 100, 200, 200)
            let rep = try #require(canvas.render())
            // Box and ellipse touch the top edge midpoint or left edge; the rest cross the middle.
            let (x, y) = switch tool {
            case .box, .ellipse: (200, 100)
            default: (200, 200)
            }
            #expect(isRed(rep, x, y), "\(tool)")
            canvas.undo()
            #expect(canvas.annotations.isEmpty)
        }
    }

    @Test func marksProtectTheSelection() {
        drag(50, 50, 200, 200)
        state.tool = .line
        drag(100, 100, 150, 150)
        drag(300, 250, 350, 290)
        #expect(canvas.selection == CGRect(x: 50, y: 50, width: 150, height: 150))
        #expect(canvas.annotations.count == 1)
    }

    @Test func clickingFinishedTextEditsItAgain() throws {
        drag(50, 50, 350, 250)
        state.tool = .text
        func click(_ x: CGFloat, _ y: CGFloat) {
            canvas.mouseDown(with: mouse(.leftMouseDown, x, y))
            canvas.mouseUp(with: mouse(.leftMouseUp, x, y))
        }
        func write(_ text: String, _ x: CGFloat, _ y: CGFloat) throws {
            click(x, y)
            try #require(canvas.editor).insertText(text, replacementRange: NSRange(location: 0, length: 0))
            canvas.commitText()
        }
        try write("First", 100, 100)
        try write("Second", 100, 180)
        state.color = .systemBlue
        state.width = 8

        // It opens in place, in its own colour and size, with the cursor where the click was.
        click(101, 110)
        let editor = try #require(canvas.editor)
        #expect(editor.string == "First" && editor.selectedRange() == NSRange(location: 0, length: 0))
        #expect(editor.frame.origin == CGPoint(x: 100, y: 100) && editor.textColor == .systemRed && state.width == 4)
        editor.insertText("My ", replacementRange: editor.selectedRange())

        // Clicking other text finishes this one and opens that one. The order of the marks stays the same.
        click(101, 190)
        #expect(canvas.annotations.map(\.text) == ["My First", "Second"])
        #expect(canvas.annotations[0].points == [CGPoint(x: 100, y: 100)])
        #expect(canvas.editor?.string == "Second")

        // Undo while editing brings the finished text back as it was.
        canvas.editor?.string = "Changed"
        canvas.undo()
        #expect(canvas.editor == nil && canvas.annotations.map(\.text) == ["My First", "Second"])

        // Emptying the text removes it.
        click(101, 110)
        canvas.editor?.string = ""
        canvas.commitText()
        #expect(canvas.annotations.map(\.text) == ["Second"])
    }

    @Test func textWrapsAtTheSelectionAndFollowsItsEdge() throws {
        drag(50, 50, 200, 250)
        state.tool = .text
        let words = "The quick brown fox jumps over it, supercalifragilisticexpialidocious"
        canvas.mouseDown(with: mouse(.leftMouseDown, 100, 80))
        let editor = try #require(canvas.editor)
        editor.insertText(words, replacementRange: NSRange(location: 0, length: 0))
        editor.sizeToFit()
        #expect(editor.frame.maxX <= 200 && editor.frame.height > 60)
        canvas.commitText()
        let mark = canvas.annotations[0]
        #expect(mark.text == words)
        #expect(mark.textRect(wrappingAt: 200).maxX <= 200)

        // Dragging the edge out puts the words back on fewer lines, and back in on more.
        let narrow = try #require(canvas.render())
        func lowestRed(_ rep: NSBitmapImageRep) -> Int {
            (0..<rep.pixelsHigh).last { y in (0..<rep.pixelsWide).contains { isRed(rep, $0, y) } } ?? 0
        }
        drag(200, 250, 390, 250)
        #expect(canvas.selection?.maxX == 390)
        let wide = try #require(canvas.render())
        #expect(lowestRed(wide) < lowestRed(narrow) - 40)
        drag(390, 250, 200, 250)
        #expect(lowestRed(try #require(canvas.render())) == lowestRed(narrow))
    }

    /// Finished text must break into the same lines as it did while typing.
    @Test func typedAndFinishedTextBreakAlike() throws {
        state.tool = .text
        for text in ["The quick brown fox jumps over it ", "One\n\ntwo three four five", "supercalifragilisticexpialidocious is long", "well-known a/b/c, 日本語の文章です。"] {
            for width in [2, 4, 8] as [CGFloat] {
                state.width = width
                for edge in stride(from: CGFloat(105), through: 380, by: 7) {
                    canvas.select(CGRect(x: 50, y: 20, width: edge - 50, height: 270))
                    canvas.beginText(at: CGPoint(x: 90, y: 40))
                    let editor = try #require(canvas.editor)
                    editor.insertText(text, replacementRange: NSRange(location: 0, length: 0))
                    editor.sizeToFit()
                    let typed = editor.frame.height
                    canvas.commitText()
                    let finished = canvas.annotations[0].textRect(wrappingAt: edge).height
                    #expect(abs(typed - finished) <= 2, "\(text) \(width) \(edge): \(typed) \(finished)")
                    canvas.undo()
                }
            }
        }
    }

    /// Returns what puts the clipboard back as it was.
    func keepClipboard() -> () -> Void {
        let board = NSPasteboard.general
        let before = (board.pasteboardItems ?? []).map { old in
            let item = NSPasteboardItem()
            for type in old.types { if let data = old.data(forType: type) { item.setData(data, forType: type) } }
            return item
        }
        return {
            board.clearContents()
            board.writeObjects(before)
        }
    }

    /// Copying closes at once, and another app that pastes straight away still gets the finished GIF.
    @Test func copyingAGifClosesAtOnceAndPastingWaitsForIt() async throws {
        let restore = keepClipboard()
        defer {
            restore()
            CopiedGif.clear()
        }
        var closed = false
        canvas.onClose = { closed = true }
        drag(50, 50, 350, 250)
        canvas.add(try #require(GifClip(data: GifTests.file(width: 200, height: 120, delays: Array(repeating: 0.05, count: 60)))))
        let clock = ContinuousClock(), start = clock.now
        canvas.copyImage()
        #expect(closed && clock.now - start < .milliseconds(200))

        let paste = Process(), pipe = Pipe()
        paste.executableURL = URL(filePath: "/usr/bin/osascript")
        paste.arguments = ["-e", "POSIX path of (the clipboard as «class furl»)"]
        paste.standardOutput = pipe
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, Error>) in
            paste.terminationHandler = { _ in done.resume() }
            do { try paste.run() } catch { done.resume(throwing: error) }
        }
        let path = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let gif = try #require(GifClip(data: try Data(contentsOf: URL(filePath: path))))
        #expect(gif.duration == 300 && gif.size == CGSize(width: 600, height: 400))
        #expect(NSPasteboard.general.data(forType: NSPasteboard.PasteboardType("com.compuserve.gif")) != nil)
    }

    @Test func rightClickCopyIncludesMarkupAndUnfinishedText() throws {
        let board = NSPasteboard.general
        let restore = keepClipboard()
        defer { restore() }
        var closed = false
        canvas.onClose = { closed = true }
        drag(50, 50, 350, 250)
        state.tool = .box
        drag(100, 100, 200, 200)
        state.tool = .text
        canvas.mouseDown(with: mouse(.leftMouseDown, 220, 100))
        try #require(canvas.editor).insertText("Hi", replacementRange: NSRange(location: 0, length: 0))

        let menu = try #require(canvas.editor?.menu(for: mouse(.rightMouseDown, 225, 105)))
        #expect(menu.items[0].title == "Copy" && menu.items[0].isEnabled)
        menu.performActionForItem(at: 0)

        #expect(closed)
        let png = try #require(board.data(forType: .png))
        let rep = try #require(NSBitmapImageRep(data: png))
        #expect(isRed(rep, 200, 100))
        let textPixels = (340..<420).flatMap { x in (100..<170).map { (x, $0) } }.filter { isRed(rep, $0.0, $0.1) }
        #expect(textPixels.count > 50)
    }

    func overlay(_ size: CGSize = CGSize(width: 1440, height: 900)) -> Canvas {
        OverlayPanel(frame: CGRect(origin: .zero, size: size), image: canvas.image, state: state).canvas
    }

    @Test func barsMeetAtTheBottomRightCorner() {
        let canvas = overlay()
        var tools: CGRect { canvas.toolbar.frame }
        var actions: CGRect { canvas.actions.frame }
        canvas.select(CGRect(x: 400, y: 400, width: 300, height: 200))
        #expect(tools.minX == 710 && tools.maxY == 600)
        #expect(actions.maxX == 700 && actions.minY == 610)
        // No room on the right: the tools go left.
        canvas.select(CGRect(x: 1120, y: 400, width: 300, height: 200))
        #expect(tools.maxX == 1110 && tools.maxY == 600)
        #expect(actions.maxX == 1420 && actions.minY == 610)
        // No room below: the actions go above.
        canvas.select(CGRect(x: 400, y: 600, width: 300, height: 280))
        #expect(tools.minX == 710 && tools.maxY == 880)
        #expect(actions.maxX == 700 && actions.maxY == 590)
        // No room above for the tools: they slide down.
        canvas.select(CGRect(x: 400, y: 20, width: 300, height: 40))
        #expect(tools.minX == 710 && tools.minY == 8)
        // The whole screen: both go inside, with the actions in the corner.
        canvas.selectEverything()
        #expect(actions.maxX == 1430 && actions.maxY == 890)
        #expect(tools.maxX == 1430 && tools.maxY == actions.minY - 6)
    }

    @Test func pickersOpenBesideTheColumnAndLeaveItInPlace() {
        let canvas = overlay()
        for picker in [Picker.color, .width] {
            for (width, opensRight) in [(300.0, true), (980, false)] {
                canvas.select(CGRect(x: 400, y: 400, width: width, height: 200))
                let tools = canvas.toolbar.frame, actions = canvas.actions.frame
                canvas.togglePicker(picker)
                let panel = canvas.pickerPanel.frame
                #expect(!canvas.pickerPanel.isHidden && panel.width > 100)
                #expect(opensRight ? panel.minX == tools.maxX + 6 : panel.maxX == tools.minX - 6)
                #expect(panel.midY == tools.maxY - Toolbar.rise(of: picker))
                #expect(canvas.toolbar.frame == tools && canvas.actions.frame == actions)
                canvas.togglePicker(picker)
                #expect(canvas.pickerPanel.isHidden)
            }
        }
    }

    /// Wherever the selection is, on common laptop screens and at the "larger text" setting too.
    @Test(arguments: [(1024, 640), (1440, 900), (1470, 956), (1512, 982), (1710, 1107), (1728, 1117)])
    func barsStayOnScreenAndApart(width: Int, height: Int) async {
        let canvas = overlay(CGSize(width: width, height: height))
        let screen = canvas.bounds
        let xs = stride(from: 0, through: screen.width, by: screen.width / 10)
        let ys = stride(from: 0, through: screen.height, by: screen.height / 10)
        func check(_ area: CGRect) {
            canvas.select(area)
            let tools = canvas.toolbar.frame, actions = canvas.actions.frame
            #expect(screen.contains(tools) && screen.contains(actions) && !tools.intersects(actions), "\(area)")
            for picker in [Picker.color, .width] {
                canvas.togglePicker(picker)
                let panel = canvas.pickerPanel.frame
                #expect(screen.contains(panel) && !panel.intersects(tools) && !panel.intersects(actions), "\(picker) \(area)")
                canvas.togglePicker(picker)
            }
        }
        for x in xs { for y in ys {
            // Tests that run at the same time and wait on the clock need the main thread too.
            await Task.yield()
            // Small areas everywhere, and everything from this point to the far corner.
            check(CGRect(x: min(x, screen.width - 10), y: min(y, screen.height - 10), width: 10, height: 10))
            if x < screen.width, y < screen.height {
                check(CGRect(x: x, y: y, width: screen.width - x, height: screen.height - y))
                check(CGRect(x: 0, y: 0, width: screen.width - x, height: screen.height - y))
            }
        } }
    }

    /// The instructions name the keys as they are now, and still make sense once they are cleared.
    @Test func howToUseFollowsTheShortcuts() {
        func clear() { Command.allCases.forEach { UserDefaults.standard.removeObject(forKey: $0.rawValue) } }
        func words() -> String { HowToUse.parts.flatMap { [$0.title] + $0.lines.map { ($0.name ?? "") + $0.text } }.joined(separator: "\n") }
        clear()
        defer { clear() }
        #expect(words().contains("Press Shift + Command + 9 in any app, or click the Croppet icon"))
        #expect(words().contains("Copy button, or press Command + C."))
        Command.allCases.forEach { $0.shortcut = nil }
        #expect(words().contains("Click the Croppet icon (square") && words().contains("Click the Copy button. "))
        #expect(!words().contains("Command + C") && !words().contains("or press"))
        for symbol in HowToUse.parts.flatMap(\.lines).compactMap(\.symbol) {
            #expect(NSImage(systemSymbolName: symbol, accessibilityDescription: nil) != nil, "\(symbol)")
        }

        let window = HowToUseWindow()
        window.orderFrontRegardless()
        #expect(window.isVisible && window.frame.width == 580)
        window.cancelOperation(nil)
        #expect(!window.isVisible)
    }

    @Test func dropdownTouchesTheMenuBar() {
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        for x in [5.0, 972, 1435] {
            let dropdown = DropdownPanel(content: SettingsView(hotKey: HotKey { _ in }, updates: Updates()) {})
            dropdown.open(at: CGPoint(x: x, y: 885), screen: screen, menuBarBottom: 870)
            #expect(dropdown.frame.maxY == 868)
            #expect(dropdown.frame.minX >= 8 && dropdown.frame.maxX <= 1432)
            #expect(dropdown.frame.width == 280 && dropdown.frame.height > 100)
            if x == 972 { #expect(abs(dropdown.frame.midX - x) <= 1) }
            dropdown.close()
        }
    }

    func key(_ code: Int, _ characters: String, _ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                         windowNumber: panel.windowNumber, context: nil, characters: characters,
                         charactersIgnoringModifiers: characters, isARepeat: false, keyCode: UInt16(code))!
    }

    @Test func shortcutsCanBeChangedAndClashesAreRefused() throws {
        func clear() { Command.allCases.forEach { UserDefaults.standard.removeObject(forKey: $0.rawValue) } }
        clear()
        defer { clear() }
        #expect(SettingsView.assign(key(kVK_ANSI_K, "k", []), to: .undo) != nil)
        #expect(SettingsView.assign(key(kVK_ANSI_C, "c", .command), to: .undo)?.contains("Copy") == true)
        #expect(Command.undo.shortcut == Command.undo.standard)
        #expect(SettingsView.assign(key(kVK_F6, "", []), to: .undo) == nil)
        #expect(SettingsView.assign(key(kVK_ANSI_K, "k", [.option, .shift]), to: .selectAll) == nil)
        #expect(Command.selectAll.shortcut?.keys == ["⌥", "⇧", "K"])

        // The instant captures start without keys, take some, and Esc clears them again.
        #expect(Command.copyArea.shortcut == nil && Command.copyScreen.shortcut == nil)
        #expect(SettingsView.assign(key(kVK_F6, "", []), to: .copyArea)?.contains("Undo") == true)
        #expect(SettingsView.assign(key(kVK_F19, "", [.control, .option, .shift]), to: .copyArea) == nil)
        #expect(Command.copyArea.shortcut?.label == "⌃⌥⇧F19")
        #expect(SettingsView.assign(key(kVK_Escape, "\u{1b}", []), to: .copyArea) == nil)
        #expect(Command.copyArea.shortcut == nil)
        // The others can be cleared too, and stay clear. Their old keys do nothing and are free for something else.
        #expect(SettingsView.assign(key(kVK_Escape, "\u{1b}", []), to: .save) == nil)
        #expect(Command.save.shortcut == nil && Command.save.tip == "Save" && Command.undo.tip == "Undo (F6)")
        #expect(!canvas.performKeyEquivalent(with: key(kVK_ANSI_S, "s", .command)))
        #expect(SettingsView.assign(key(kVK_ANSI_S, "s", .command), to: .copy) == nil)
        #expect(Command.copy.shortcut?.label == "⌘S")

        // The new keys work on the overlay, the old ones stop, and the right-click menu shows them.
        panel.sendEvent(key(kVK_ANSI_K, "k", [.option, .shift]))
        #expect(canvas.selection == canvas.bounds)
        state.tool = .line
        drag(100, 100, 150, 150)
        #expect(!canvas.performKeyEquivalent(with: key(kVK_ANSI_Z, "z", .command)))
        #expect(canvas.annotations.count == 1)
        panel.sendEvent(key(kVK_F6, "", []))
        #expect(canvas.annotations.isEmpty)
        let menu = try #require(canvas.menu(for: mouse(.rightMouseDown, 100, 100)))
        let undo = try #require(menu.item(withTitle: "Undo"))
        #expect(undo.keyEquivalent.unicodeScalars.first?.value == UInt32(NSF6FunctionKey))
        #expect(undo.keyEquivalentModifierMask == [])
    }

    /// Set CROPPET_SNAPSHOTS to the website's folder to redraw its pictures and the README's, using made-up content.
    /// Run it with --filter snapshots, because it shares the pretend web server with the GIF tests.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["CROPPET_SNAPSHOTS"] != nil)) func snapshots() async throws {
        let folder = ProcessInfo.processInfo.environment["CROPPET_SNAPSHOTS"]!
        func write(_ rep: NSBitmapImageRep, _ name: String) throws {
            // Drop the profile of whichever display this runs on.
            let plain = try #require(rep.converting(to: .sRGB, renderingIntent: .default))
            try plain.representation(using: .png, properties: [:])!.write(to: URL(filePath: "\(folder)/\(name).png"))
        }
        func save(_ view: NSView, over picture: CGImage? = nil, _ name: String) throws {
            view.layoutSubtreeIfNeeded()
            let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            view.cacheDisplay(in: view.bounds, to: rep)
            if let picture {
                let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
                context.setBlendMode(.destinationOver)
                context.draw(picture, in: view.bounds)
            }
            NSGraphicsContext.restoreGraphicsState()
            try write(rep, name)
        }

        // KLIPY's place is taken by our own drawings.
        let samples = ["gifs-dance", "gifs-rain", "gifs-shades", "gifs-roll", "stickers-sun", "stickers-wow"]
        let items = samples.map { name in
            let file = ["gif": ["url": "https://\(GifClient.mediaHosts[0])/\(name).gif"]]
            return ["slug": name, "title": name, "type": "gif", "file": ["md": file, "sm": file]] as [String: Any]
        }
        let list = try JSONSerialization.data(withJSONObject: ["data": ["data": items, "has_next": false]])
        FakeServer.answer = { request in
            guard request.url!.host() == GifClient.mediaHosts[0] else { return (200, [:], list) }
            return (200, [:], (try? Data(contentsOf: URL(filePath: "\(folder)/samples/\(request.url!.lastPathComponent)"))) ?? Data())
        }
        GifPicker.logo = NSImage(contentsOfFile: "Resources/PoweredByKlipy.svg")
        defer { GifPicker.logo = nil }

        let state = ToolState(gifs: GifLibrary(client: FakeServer.client))
        let size = CGSize(width: 1250, height: 610)
        let page = try #require(SamplePage.picture(size))
        let panel = OverlayPanel(frame: CGRect(origin: .zero, size: size), image: page, state: state), canvas = panel.canvas
        defer { panel.close() }
        func pull(_ tool: Tool?, _ color: NSColor, _ a: CGPoint, _ b: CGPoint) {
            func event(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
                NSEvent.mouseEvent(with: type, location: CGPoint(x: p.x, y: size.height - p.y), modifierFlags: [],
                                   timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
            }
            state.tool = tool
            state.color = color
            canvas.mouseDown(with: event(.leftMouseDown, a))
            canvas.mouseDragged(with: event(.leftMouseDragged, b))
            canvas.mouseUp(with: event(.leftMouseUp, b))
        }
        /// A new picture lands in the middle, so shrink it by its corner and then drag it into place.
        func place(_ name: String, _ width: CGFloat, at center: CGPoint) throws {
            let clip = try #require(GifClip(data: Data(contentsOf: URL(filePath: "\(folder)/samples/\(name).gif"))))
            canvas.add(clip)
            let fit = min(1, 350 / clip.size.width, 215 / clip.size.height), shape = clip.size.height / clip.size.width
            let start = CGPoint(x: 500 - clip.size.width * fit / 2, y: 305 - clip.size.height * fit / 2)
            pull(nil, .systemRed, CGPoint(x: start.x + clip.size.width * fit, y: start.y + clip.size.height * fit),
                 CGPoint(x: start.x + width, y: start.y + width * shape))
            pull(nil, .systemRed, CGPoint(x: start.x + width / 2, y: start.y + width * shape / 2), center)
        }
        pull(nil, .systemRed, CGPoint(x: 150, y: 90), CGPoint(x: 850, y: 520))
        state.width = 8
        pull(.highlighter, .systemYellow, CGPoint(x: 208, y: 148), CGPoint(x: 516, y: 148))
        state.width = 4
        pull(.box, .systemRed, CGPoint(x: 580, y: 182), CGPoint(x: 766, y: 288))
        pull(.arrow, .systemRed, CGPoint(x: 588, y: 320), CGPoint(x: 630, y: 295))
        pull(.text, .systemRed, CGPoint(x: 416, y: 302), CGPoint(x: 416, y: 302))
        canvas.editor?.insertText("Best week yet!", replacementRange: NSRange(location: 0, length: 0))
        canvas.commitText()
        try place("gifs-dance", 212, at: CGPoint(x: 290, y: 414))
        try place("stickers-wow", 120, at: CGPoint(x: 778, y: 180))
        state.tool = nil

        // What someone would paste or save, moving and still.
        let picture = try #require(canvas.picture)
        try #require(picture.gif(maxPixels: 6_000_000)).write(to: URL(filePath: "\(folder)/result.gif"))
        let still = try #require(picture.bitmap(space: CGColorSpace(name: CGColorSpace.sRGB)))
        try write(NSBitmapImageRep(cgImage: still), "result")
        CTFontManagerRegisterFontsForURL(URL(filePath: "\(folder)/figtree.woff2") as CFURL, .process, nil)
        try write(NSBitmapImageRep(cgImage: #require(ShareCard.picture(still))), "share")

        canvas.togglePicker(.gif)
        panel.orderBack(nil)  // The picker only loads once it is on a screen.
        try await Task.sleep(for: .seconds(3))
        try save(canvas, over: page, "markup")

        let dropdown = DropdownPanel(content: SettingsView(hotKey: HotKey { _ in }, updates: Updates()) {})
        dropdown.open(at: CGPoint(x: 700, y: 885), screen: CGRect(x: 0, y: 0, width: 1440, height: 900), menuBarBottom: 870)
        defer { dropdown.close() }
        try save(dropdown.contentView!, "dropdown")
    }
}
