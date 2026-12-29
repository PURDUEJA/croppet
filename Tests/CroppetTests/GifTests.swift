import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Croppet

/// Answers web requests from memory.
final class FakeServer: URLProtocol {
    nonisolated(unsafe) static var answer: (URLRequest) -> (Int, [String: String], Data) = { _ in (404, [:], Data()) }
    nonisolated(unsafe) static var asked: [URL] = []

    static var client: GifClient {
        asked = []
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeServer.self]
        return GifClient(configuration: configuration, key: "test-key")
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}
    override func startLoading() {
        Self.asked.append(request.url!)
        let (status, headers, data) = Self.answer(request)
        let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: headers)!
        if let target = headers["Location"] {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: target)!), redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
}

@MainActor
@Suite(.serialized)
struct GifTests {
    static func image(_ color: CGColor, _ width: Int, _ height: Int) -> CGImage {
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(color)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }

    static let red = CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
    static let green = CGColor(srgbRed: 0, green: 1, blue: 0, alpha: 1)

    static func file(_ type: UTType = .gif, width: Int = 40, height: Int = 20, delays: [Double] = [0.1, 0.3]) -> Data {
        let data = NSMutableData()
        let file = CGImageDestinationCreateWithData(data, type.identifier as CFString, delays.count, nil)!
        for (index, delay) in delays.enumerated() {
            CGImageDestinationAddImage(file, image(index % 2 == 0 ? red : green, width, height), [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: delay],
            ] as CFDictionary)
        }
        CGImageDestinationFinalize(file)
        return data as Data
    }

    func canvas(_ clip: GifClip) -> Canvas {
        let canvas = OverlayPanel(frame: CGRect(x: 0, y: 0, width: 400, height: 300),
                                  image: Self.image(.white, 800, 600), state: ToolState()).canvas
        canvas.select(CGRect(x: 100, y: 100, width: 200, height: 100))
        canvas.add(clip)
        return canvas
    }

    func drag(_ canvas: Canvas, _ a: CGPoint, _ b: CGPoint) {
        func event(_ type: NSEvent.EventType, _ p: CGPoint) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: CGPoint(x: p.x, y: 300 - p.y), modifierFlags: [], timestamp: 0,
                               windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        canvas.mouseDown(with: event(.leftMouseDown, a))
        canvas.mouseDragged(with: event(.leftMouseDragged, b))
        canvas.mouseUp(with: event(.leftMouseUp, b))
    }

    @Test func onlySensiblePicturesAreOpened() throws {
        let clip = try #require(GifClip(data: Self.file()))
        #expect(clip.ends == [10, 40] && clip.index(at: 9) == 0 && clip.index(at: 10) == 1 && clip.index(at: 45) == 0)
        #expect(clip.isMoving)
        let still = try #require(GifClip(data: Self.file(.png, delays: [0.1])))
        #expect(!still.isMoving && still.size == CGSize(width: 40, height: 20))
        #expect(GifClip(data: Self.file(.tiff, delays: [0.1])) == nil && GifClip(data: Self.file(.jpeg, delays: [0.1])) == nil)
        #expect(GifClip(data: Data("GIF89a nonsense".utf8)) == nil)
        #expect(GifClip(data: Data()) == nil)
        #expect(GifClip(data: Self.file(width: 2001, height: 1)) == nil)
        // A GIF too big for memory loses frames, not time.
        let trimmed = try #require(GifClip(data: Self.file(delays: [0.1, 0.1, 0.1, 0.1]), maxPixels: 1600))
        #expect(trimmed.ends == [20, 40])
    }

    @Test func gifIsMovedResizedAndRemoved() throws {
        let canvas = canvas(try #require(GifClip(data: Self.file())))
        #expect(canvas.annotations[0].rect == CGRect(x: 180, y: 140, width: 40, height: 20))
        drag(canvas, CGPoint(x: 200, y: 150), CGPoint(x: 210, y: 160))
        #expect(canvas.annotations[0].rect == CGRect(x: 190, y: 150, width: 40, height: 20))
        drag(canvas, CGPoint(x: 230, y: 170), CGPoint(x: 270, y: 180))
        #expect(canvas.annotations[0].rect == CGRect(x: 190, y: 150, width: 80, height: 40))
        // It cannot be lost outside the selection, and the selection itself has not moved.
        drag(canvas, CGPoint(x: 220, y: 170), CGPoint(x: 0, y: 0))
        #expect(canvas.annotations[0].rect.origin == CGPoint(x: 60, y: 80))
        #expect(canvas.selection == CGRect(x: 100, y: 100, width: 200, height: 100))
        canvas.undo()
        #expect(canvas.annotations.isEmpty)
        canvas.stop()
    }

    @Test func savesAMovingGif() async throws {
        let canvas = canvas(try #require(GifClip(data: Self.file())))
        let output = await withCheckedContinuation { done in
            canvas.onSave = { done.resume(returning: $0) }
            canvas.saveImage()
        }
        canvas.stop()
        #expect(output.type == .gif)
        let result = try #require(GifClip(data: output.data))
        #expect(result.ends == [10, 40] && result.size == CGSize(width: 400, height: 200))
        for (frame, isRed) in zip(result.frames, [true, false]) {
            let rep = NSBitmapImageRep(cgImage: frame)
            let middle = try #require(rep.colorAt(x: 200, y: 100)), edge = try #require(rep.colorAt(x: 10, y: 10))
            #expect((middle.redComponent > 0.8) == isRed && (middle.greenComponent > 0.8) == !isRed)
            #expect(edge.redComponent > 0.9 && edge.greenComponent > 0.9)
        }
    }

    /// Emojis, memes and stickers that keep still are part of an ordinary screenshot.
    @Test func savesAPngWhenNothingMoves() throws {
        let canvas = canvas(try #require(GifClip(data: Self.file(.png, delays: [0.1]))))
        var output: Output?
        canvas.onSave = { output = $0 }
        canvas.saveImage()
        #expect(output?.type == .png)
        let rep = try #require(output.flatMap { NSBitmapImageRep(data: $0.data) })
        #expect(rep.pixelsWide == 400 && rep.colorAt(x: 200, y: 100)?.greenComponent ?? 1 < 0.2)
        #expect(rep.colorAt(x: 10, y: 10)?.greenComponent ?? 0 > 0.9)
    }

    @Test func gifsOfDifferentLengthsShareOneTimeline() {
        let image = Self.image(Self.red, 1, 1)
        let short = GifClip(frames: [image, image], ends: [10, 20]), long = GifClip(frames: [image, image], ends: [25, 50])
        #expect(Picture.times([short, long]) == [0, 10, 20, 25, 30, 40, 50])
    }

    @Test func bigAreasAreShrunk() throws {
        var mark = Annotation(clip: try #require(GifClip(data: Self.file())), rect: CGRect(x: 0, y: 0, width: 40, height: 20))
        mark.rect.origin.x = 5
        let picture = Picture(image: Self.image(.white, 800, 600), area: CGRect(x: 0, y: 0, width: 800, height: 600), scale: 2, edge: 400, annotations: [mark])
        let result = try #require(picture.gif(maxPixels: 240_000).flatMap { GifClip(data: $0) })
        #expect(result.size == CGSize(width: 400, height: 300))
    }

    func answer(_ url: String, type: String = "gif", slug: String = "a") -> String {
        #"{"slug":"\#(slug)","title":"T","type":"\#(type)","file":{"sm":{"gif":{"url":"\#(url)"}},"md":{"gif":{"url":"\#(url)"}}}}"#
    }

    @Test func resultsPointingElsewhereAreDropped() throws {
        let good = "https://static.klipy.com/a.gif"
        let items = [
            answer(good), answer(good, type: "ad"), #"{"type":"ad","content":"<script>"}"#,
            answer("http://static.klipy.com/a.gif"), answer("https://static.klipy.com.evil.test/a.gif"),
            answer("https://static.klipy.com@evil.test/a.gif"), answer("https://static.klipy.com:8443/a.gif"),
            answer("file:///etc/passwd"), answer("https://127.0.0.1/a.gif"), answer("https://api.klipy.com/a.gif"),
        ]
        let page = try GifClient.parse(Data(#"{"result":true,"data":{"data":[\#(items.joined(separator: ","))],"has_next":true}}"#.utf8), as: .stickers)
        #expect(page.gifs.map(\.full.absoluteString) == [good] && page.hasNext && page.gifs[0].kind == .stickers)
        #expect(throws: GifError.self) { try GifClient.parse(Data("<html>".utf8), as: .gifs) }
    }

    @Test func searchesGoStraightToKlipy() async throws {
        FakeServer.answer = { _ in (200, [:], Data(#"{"data":{"data":[]}}"#.utf8)) }
        let client = FakeServer.client
        _ = try await client.page(1, of: .memes, query: "cats&key=x #/../é")
        _ = try await client.page(2, of: .stickers, query: "")
        let urls = FakeServer.asked
        #expect(urls[0].host() == "api.klipy.com" && urls[0].path() == "/api/v1/test-key/static-memes/search" && urls[0].fragment() == nil)
        #expect(URLComponents(url: urls[0], resolvingAgainstBaseURL: false)?.queryItems?.last?.value == "cats&key=x #/../é")
        #expect(urls[1].absoluteString == "https://api.klipy.com/api/v1/test-key/stickers/trending?page=2&per_page=24&content_filter=high&format_filter=gif")
    }

    @Test func keyIsUnscrambled() async {
        func mix(_ key: String) -> Data {
            let random = key.utf8.map { _ in UInt8.random(in: 0...255) }
            return Data(random + zip(random, key.utf8).map { $0 ^ $1 })
        }
        #expect(GifClient.unscramble(mix("aB3_-z")) == "aB3_-z")
        // Anything that could change the address is refused.
        for bad in ["", "a/b", "a?b", "a b", "a\n"] { #expect(GifClient.unscramble(mix(bad)) == nil) }
        await #expect(throws: GifError.self) { try await GifClient(key: nil).page(1, of: .gifs, query: "") }
    }

    /// Errors shown to the user never contain the address, which has the key in it.
    @Test func errorsDoNotShowTheKey() async {
        for status in [400, 401, 404, 429, 500] {
            FakeServer.answer = { (status, [:], Data($0.url!.absoluteString.utf8)) }
            let library = GifLibrary(client: FakeServer.client)
            await library.reload()
            #expect(library.problem != nil && library.problem?.contains("test-key") == false)
        }
    }

    @Test func downloadsRefuseRedirectsOtherServersAndNonGifs() async throws {
        let url = URL(string: "https://static.klipy.com/a.gif")!
        let gif = Self.file()
        FakeServer.answer = { _ in (200, [:], gif) }
        let client = FakeServer.client
        #expect(try await client.picture(url) == gif)
        await #expect(throws: GifError.self) { try await client.picture(URL(string: "https://evil.test/a.gif")!) }
        #expect(FakeServer.asked == [url])

        FakeServer.answer = { _ in (200, [:], Data("<svg/>".utf8)) }
        await #expect(throws: GifError.self) { try await client.picture(url) }
        FakeServer.answer = { _ in (200, ["Content-Length": "999999999"], gif) }
        await #expect(throws: GifError.self) { try await client.picture(url) }
        FakeServer.answer = { $0.url!.host() == "evil.test" ? (200, [:], gif) : (302, ["Location": "https://evil.test/a.gif"], Data()) }
        await #expect(throws: GifError.self) { try await client.picture(url) }
        #expect(!FakeServer.asked.contains { $0.host() == "evil.test" })
    }

    /// Emojis and memes come only as PNG.
    @Test func pngResultsAreRead() throws {
        let item = #"{"slug":"e","type":"emoji","file":{"md":{"webp":{"url":"https://static.klipy.com/e.webp"},"png":{"url":"https://static.klipy.com/e.png"}}}}"#
        let page = try GifClient.parse(Data(#"{"data":{"data":[\#(item)]}}"#.utf8), as: .emojis)
        #expect(page.gifs.map(\.full.lastPathComponent) == ["e.png"])
    }

    /// Favourites saved before stickers were added have no kind.
    @Test func olderFavouritesStillOpen() throws {
        let old = #"[{"slug":"a","title":"A","preview":"https://static.klipy.com/a.gif","full":"https://static.klipy.com/a.gif"}]"#
        #expect(try JSONDecoder().decode([Gif].self, from: Data(old.utf8)).first?.id == "gifs/a")
    }

    @Test func favouritesAreRemembered() throws {
        let store = UserDefaults.standard
        store.removeObject(forKey: GifLibrary.favouritesSetting)
        defer { store.removeObject(forKey: GifLibrary.favouritesSetting) }
        let url = URL(string: "https://static.klipy.com/a.gif")!
        let gif = Gif(kind: .emojis, slug: "a", title: "A", preview: url, full: url)
        GifLibrary().toggleFavourite(gif)
        let again = GifLibrary()
        #expect(again.favourites == [gif])
        again.toggleFavourite(gif)
        #expect(GifLibrary().favourites.isEmpty)
    }

    @Test func closingClearsTheSearchWithoutSearchingAgain() async throws {
        FakeServer.answer = { _ in (200, [:], Data(#"{"data":{"data":[]}}"#.utf8)) }
        let state = ToolState(gifs: GifLibrary(client: FakeServer.client))
        let panel = OverlayPanel(frame: CGRect(x: -9000, y: -9000, width: 960, height: 600), image: Self.image(.white, 8, 5), state: state)
        panel.orderFrontRegardless()
        panel.canvas.selectEverything()
        state.gifs.query = "cats"
        panel.canvas.togglePicker(.gif)
        try await Task.sleep(for: .seconds(1))
        #expect(FakeServer.asked.count == 1)
        panel.canvas.stop()
        panel.close()
        #expect(state.gifs.query.isEmpty)
        try await Task.sleep(for: .seconds(0.7))
        #expect(FakeServer.asked.count == 1)
    }

    /// Typing searches straight away, each time the picker opens.
    @Test func openingThePickerIsReadyForTyping() async throws {
        FakeServer.answer = { _ in (200, [:], Data(#"{"data":{"data":[]}}"#.utf8)) }
        let state = ToolState(gifs: GifLibrary(client: FakeServer.client))
        let panel = OverlayPanel(frame: CGRect(x: -9000, y: -9000, width: 960, height: 600), image: Self.image(.white, 8, 5), state: state)
        panel.orderFrontRegardless()
        panel.canvas.selectEverything()
        for letter in ["c", "a"] {
            panel.canvas.togglePicker(.gif)
            try await Task.sleep(for: .seconds(0.3))
            let box = panel.firstResponder as? NSTextView
            #expect(box != nil, "\(letter): \(String(describing: panel.firstResponder))")
            box?.insertText(letter, replacementRange: NSRange(location: NSNotFound, length: 0))
            #expect(state.gifs.query == letter)
            panel.canvas.togglePicker(.gif)
            try await Task.sleep(for: .seconds(0.1))
            #expect(panel.firstResponder === panel.canvas)
        }
        panel.canvas.stop()
        panel.close()
    }

    /// Whichever way the picker closes, the next search starts empty, and clearing it does not search again.
    @Test func otherButtonsCloseThePickerAndClearTheSearch() async throws {
        FakeServer.answer = { _ in (200, [:], Data(#"{"data":{"data":[]}}"#.utf8)) }
        let clip = try #require(GifClip(data: Self.file()))
        let state = ToolState(gifs: GifLibrary(client: FakeServer.client))
        let panel = OverlayPanel(frame: CGRect(x: -9000, y: -9000, width: 960, height: 600), image: Self.image(.white, 8, 5), state: state)
        panel.orderFrontRegardless()
        let canvas = panel.canvas
        canvas.selectEverything()
        let ways: [(String, () -> Void)] = [
            ("tool", { state.tool = .pen; canvas.toolbar.rootView.changed() }), ("undo", { canvas.actions.rootView.undo() }),
            ("save", { canvas.actions.rootView.save() }), ("color", { canvas.toolbar.rootView.toggle(.color) }), ("add", { canvas.add(clip) }),
        ]
        for (name, close) in ways {
            canvas.togglePicker(.gif)
            try await Task.sleep(for: .seconds(0.2))
            // Close well before the search is due, even on a slow machine.
            state.gifs.query = "cats"
            try await Task.sleep(for: .seconds(0.05))
            let asked = FakeServer.asked.count
            close()
            #expect(canvas.picker != .gif && state.gifs.query.isEmpty, "\(name)")
            try await Task.sleep(for: .seconds(0.45))
            #expect(FakeServer.asked.count == asked, "\(name)")
            #expect(panel.firstResponder === canvas, "\(name)")
        }
        canvas.stop()
        panel.close()
    }

    /// The button is on unless it is turned off; with it on, the column and the open picker still fit a small screen.
    @Test func buttonIsOnByDefaultAndFits() {
        let store = UserDefaults.standard
        store.removeObject(forKey: GifLibrary.enabledSetting)
        defer { store.removeObject(forKey: GifLibrary.enabledSetting) }
        func overlay() -> Canvas {
            let canvas = OverlayPanel(frame: CGRect(x: 0, y: 0, width: 1024, height: 640),
                                      image: Self.image(.white, 8, 5), state: ToolState()).canvas
            canvas.selectEverything()
            return canvas
        }
        let canvas = overlay()
        store.set(false, forKey: GifLibrary.enabledSetting)
        #expect(canvas.toolbar.frame.height > overlay().toolbar.frame.height)
        store.removeObject(forKey: GifLibrary.enabledSetting)
        let tools = canvas.toolbar.frame
        canvas.togglePicker(.gif)
        let panel = canvas.pickerPanel.frame
        #expect(canvas.bounds.contains(panel) && panel.width > 300 && !panel.intersects(canvas.actions.frame))
        #expect(canvas.toolbar.frame == tools)
    }

    /// Set CROPPET_LIVE to download a real GIF from KLIPY, and time a full-screen export.
    @Test func live() async throws {
        guard ProcessInfo.processInfo.environment["CROPPET_LIVE"] != nil else { return }
        let url = URL(string: "https://static.klipy.com/ii/935d7ab9d8c6202580a668421940ec81/14/af/8GCrVAB7.gif")!
        let clock = ContinuousClock(), start = clock.now
        let data = try await GifClient().picture(url)
        let clip = try #require(GifClip(data: data))
        print("downloaded", data.count, "frames", clip.frames.count, "cs", clip.duration, clock.now - start)
        let page = try #require(SamplePage.picture(CGSize(width: 1512, height: 982)))
        let mark = Annotation(clip: clip, rect: CGRect(x: 900, y: 400, width: 400, height: 400))
        for area in [CGRect(x: 0, y: 0, width: 3024, height: 1964), CGRect(x: 1600, y: 600, width: 1200, height: 1100)] {
            let begin = clock.now
            let gif = try #require(Picture(image: page, area: area, scale: 2, edge: 1512, annotations: [mark]).gif())
            print("export", area.size, gif.count, GifClip(data: gif)!.size, clock.now - begin)
            try gif.write(to: FileManager.default.temporaryDirectory.appending(path: "croppet-live-\(Int(area.width)).gif"))
        }
    }
}
