import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The finished screenshot, ready to copy or save.
struct Output {
    let data: Data
    let type: UTType
}

/// Everything needed to draw the selected area, so a GIF can be made away from the main thread.
struct Picture: @unchecked Sendable {
    let image: CGImage
    /// The selected area in the image's own pixels.
    let area: CGRect
    /// Image pixels per point.
    let scale: CGFloat
    /// Where text wraps, in points.
    let edge: CGFloat
    let annotations: [Annotation]
    /// Everything outside this is see-through, in points. Nil keeps the whole area.
    var outline: CGPath?

    /// Draws the area with every mark on it. A shrink below 1 makes the result smaller than the screen.
    func bitmap(at time: Int = 0, shrink: CGFloat = 1, space: CGColorSpace? = nil) -> CGImage? {
        let width = max(1, Int(area.width * shrink)), height = max(1, Int(area.height * shrink))
        func context(_ space: CGColorSpace) -> CGContext? {
            CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        }
        guard let crop = image.cropping(to: area),
              let ctx = (space ?? image.colorSpace).flatMap(context) ?? context(CGColorSpace(name: CGColorSpace.sRGB)!)
        else { return nil }
        ctx.scaleBy(x: CGFloat(width) / area.width, y: CGFloat(height) / area.height)
        ctx.interpolationQuality = .high
        if let outline {
            var toPixels = CGAffineTransform(a: scale, b: 0, c: 0, d: -scale, tx: -area.minX, ty: area.height + area.minY)
            guard let path = outline.copy(using: &toPixels) else { return nil }
            ctx.addPath(path)
            ctx.clip()
        }
        ctx.draw(crop, in: CGRect(origin: .zero, size: area.size))
        ctx.translateBy(x: -area.minX, y: area.height + area.minY)
        ctx.scaleBy(x: scale, y: -scale)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        annotations.forEach { $0.draw(wrappingAt: edge, at: time) }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    /// When each frame of the finished GIF starts, and when the last one ends. Runs for as long as the longest GIF.
    static func times(_ clips: [GifClip]) -> [Int] {
        let total = clips.map(\.duration).max() ?? 0
        var changes = Set<Int>()
        for clip in clips where clip.duration > 0 {
            for start in stride(from: 0, to: total, by: clip.duration) {
                changes.formUnion(clip.ends.map { start + $0 }.filter { $0 < total })
            }
        }
        // Viewers slow down frames shorter than 2, and a very long GIF would be too big to share.
        let gap = max(2, total / 200)
        var times = [0]
        for time in changes.sorted() where time - times.last! >= gap && total - time >= 2 { times.append(time) }
        return times + [total]
    }

    /// Large areas are shrunk so that the file stays a reasonable size.
    func gif(maxPixels: CGFloat = 40_000_000) -> Data? {
        let times = Self.times(annotations.compactMap(\.clip))
        let count = times.count - 1
        let shrink = min(1, (maxPixels / (area.width * area.height * CGFloat(count))).squareRoot())
        let data = NSMutableData()
        guard let file = CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, count, nil) else { return nil }
        CGImageDestinationSetProperties(file, [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0],
        ] as CFDictionary)
        for (start, end) in zip(times, times.dropFirst()) {
            let added: Bool = autoreleasepool {
                guard !Task.isCancelled,
                      let frame = bitmap(at: start, shrink: shrink, space: CGColorSpace(name: CGColorSpace.sRGB)) else { return false }
                CGImageDestinationAddImage(file, frame, [
                    kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFUnclampedDelayTime: Double(end - start) / 100,
                                                   kCGImagePropertyGIFDelayTime: Double(end - start) / 100],
                ] as CFDictionary)
                return true
            }
            guard added else { return nil }
        }
        return CGImageDestinationFinalize(file) ? data as Data : nil
    }
}

/// A copied GIF. It goes on the clipboard at once as a promise, and pasting waits for it if it is still being made.
/// Apps such as Discord only keep a pasted GIF moving when it is a file, so it is offered as a temporary file too.
final class CopiedGif: NSObject, NSPasteboardItemDataProvider {
    private static let folder = FileManager.default.temporaryDirectory.appending(path: "io.github.purdueja.croppet.copied")
    private static let gifType = NSPasteboard.PasteboardType(UTType.gif.identifier)
    private static var current: CopiedGif?

    private final class Work: @unchecked Sendable {
        let done = DispatchGroup()
        var data: Data?
    }

    private let work = Work()
    private var task: Task<Void, Never>?
    private var file: URL?

    private init(_ picture: Picture) {
        work.done.enter()
        task = Task.detached(priority: .userInitiated) { [work] in
            work.data = picture.gif()
            work.done.leave()
        }
    }

    static func copy(_ picture: Picture) -> Bool {
        let gif = CopiedGif(picture)
        let item = NSPasteboardItem()
        guard item.setDataProvider(gif, forTypes: [.fileURL, gifType]) else { return false }
        NSPasteboard.general.clearContents()
        current?.task?.cancel()
        clear()
        current = gif
        return NSPasteboard.general.writeObjects([item])
    }

    /// Called when something is pasted.
    func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
        work.done.wait()
        guard self === Self.current, let data = work.data else { return }
        if type == .fileURL {
            if file == nil { file = try? Self.write(data) }
            if let file { item.setString(file.absoluteString, forType: .fileURL) }
        } else {
            item.setData(data, forType: type)
        }
    }

    private static func write(_ data: Data) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let file = folder.appending(path: "Screenshot.gif")
        try data.write(to: file, options: .atomic)
        return file
    }

    static func clear() { try? FileManager.default.removeItem(at: folder) }
}
