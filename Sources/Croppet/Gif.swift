import AppKit
import ImageIO
import UniformTypeIdentifiers

/// What KLIPY offers. All of it is called a GIF in this code, moving or not. Raw values are KLIPY's names.
enum GifKind: String, Codable, CaseIterable {
    case gifs, stickers, emojis, memes = "static-memes"

    var name: String {
        switch self {
        case .gifs: "GIFs"
        case .stickers: "Stickers"
        case .emojis: "Emojis"
        case .memes: "Memes"
        }
    }

    /// Emojis and memes keep still, so they come as PNG.
    var format: String { self == .gifs || self == .stickers ? "gif" : "png" }

    var columns: Int {
        switch self {
        case .gifs, .memes: 2
        case .stickers: 3
        case .emojis: 4
        }
    }
}

/// A search result or favourite. Only the addresses are kept, never the pictures.
struct Gif: Codable, Equatable, Identifiable {
    var kind: GifKind?
    let slug: String
    let title: String
    let preview: URL
    let full: URL
    var id: String { "\(kind?.rawValue ?? "gifs")/\(slug)" }
}

enum GifError: LocalizedError {
    case noKey, busy, offline, unusable

    var errorDescription: String? {
        switch self {
        case .noKey: "This copy of Croppet was built without GIF search."
        case .busy: "Too many searches at once. Try again in a minute."
        case .offline: "GIFs can’t be reached. Check your internet connection."
        case .unusable: "That could not be loaded."
        }
    }
}

/// Searches KLIPY and downloads pictures from it. Everything it receives is treated as untrusted.
final class GifClient: NSObject, URLSessionTaskDelegate {
    static let mediaHosts = ["static.klipy.com", "static1.klipy.com", "static2.klipy.com"]

    /// Croppet's KLIPY key, added when the app is built. Never show it, log it or send it anywhere but KLIPY.
    static let builtInKey = Bundle.main.url(forResource: "gifs", withExtension: "bin").flatMap { try? Data(contentsOf: $0) }.flatMap(unscramble)

    /// The second half of the data is the key, mixed with the random bytes in the first half.
    /// This hides it from anyone searching the app's files for keys, but not from someone determined to work it out.
    static func unscramble(_ data: Data) -> String? {
        let half = data.count / 2
        let key = String(decoding: zip(data.prefix(half), data.dropFirst(half)).map { $0 ^ $1 }, as: UTF8.self)
        return key.wholeMatch(of: #/[A-Za-z0-9_-]+/#) == nil ? nil : key
    }

    private let session: URLSession
    private let key: String?

    init(configuration: URLSessionConfiguration = .ephemeral, key: String? = builtInKey) {
        self.key = key
        // Nothing is written to disk and no cookies are kept.
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 60
        session = URLSession(configuration: configuration)
    }

    struct Page {
        var gifs: [Gif]
        var hasNext: Bool
    }

    /// Search results, or what is trending when the query is empty.
    func page(_ number: Int, of kind: GifKind, query: String) async throws -> Page {
        guard let key else { throw GifError.noKey }
        var items = [
            URLQueryItem(name: "page", value: String(number)), URLQueryItem(name: "per_page", value: "24"),
            URLQueryItem(name: "content_filter", value: "high"), URLQueryItem(name: "format_filter", value: kind.format),
        ]
        if !query.isEmpty { items.append(URLQueryItem(name: "q", value: String(query.prefix(100)))) }
        let url = URL(string: "https://api.klipy.com/api/v1/\(key)/\(kind.rawValue)/\(query.isEmpty ? "trending" : "search")")!.appending(queryItems: items)
        return try Self.parse(try await fetch(url, limit: 4_000_000), as: kind)
    }

    func picture(_ url: URL) async throws -> Data {
        guard Self.isAllowed(url) else { throw GifError.unusable }
        let data = try await fetch(url, limit: 25_000_000)
        guard GifClip.source(data) != nil else { throw GifError.unusable }
        return data
    }

    static func isAllowed(_ url: URL) -> Bool {
        url.scheme == "https" && mediaHosts.contains(url.host() ?? "") && url.port == nil && url.user == nil && url.password == nil
    }

    static func parse(_ data: Data, as kind: GifKind) throws -> Page {
        struct Response: Decodable {
            struct Body: Decodable {
                let data: [Item]
                let has_next: Bool?
            }
            let data: Body
        }
        /// Anything that is not a complete picture, such as an advert, decodes to nil.
        struct Item: Decodable {
            struct Raw: Decodable {
                struct Size: Decodable {
                    let gif, png: File?
                    /// Moving if there is a choice.
                    var url: URL? { (gif ?? png)?.url }
                }
                struct File: Decodable { let url: URL }
                let slug: String
                let title: String?
                let type: String
                let file: [String: Size]
            }
            let gif: (slug: String, title: String, preview: URL, full: URL)?
            init(from decoder: Decoder) throws {
                guard let raw = try? Raw(from: decoder), raw.type != "ad",
                      let full = ["md", "hd", "sm"].lazy.compactMap({ raw.file[$0]?.url }).first,
                      let preview = ["sm", "xs", "md"].lazy.compactMap({ raw.file[$0]?.url }).first,
                      GifClient.isAllowed(full), GifClient.isAllowed(preview)
                else { gif = nil; return }
                gif = (raw.slug, raw.title ?? "Untitled", preview, full)
            }
        }
        guard let body = try? JSONDecoder().decode(Response.self, from: data).data else { throw GifError.unusable }
        let gifs = body.data.compactMap(\.gif).map {
            Gif(kind: kind, slug: $0.slug, title: $0.title, preview: $0.preview, full: $0.full)
        }
        return Page(gifs: gifs, hasNext: body.has_next ?? false)
    }

    private func fetch(_ url: URL, limit: Int) async throws -> Data {
        do {
            let (bytes, response) = try await session.bytes(for: URLRequest(url: url), delegate: self)
            defer { bytes.task.cancel() }
            switch (response as? HTTPURLResponse)?.statusCode {
            case 200: break
            case 429: throw GifError.busy
            default: throw GifError.unusable
            }
            guard response.expectedContentLength <= Int64(limit) else { throw GifError.unusable }
            var data = Data()
            data.reserveCapacity(max(0, Int(response.expectedContentLength)))
            for try await byte in bytes {
                guard data.count < limit else { throw GifError.unusable }
                data.append(byte)
            }
            return data
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw GifError.offline
        }
    }

    /// A redirect could lead to a server that has not been checked, so none are followed.
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? { nil }
}

/// A decoded picture, with one frame if it does not move. Times are in hundredths of a second, as in the file.
final class GifClip: @unchecked Sendable {
    let frames: [CGImage]
    /// When each frame stops showing.
    let ends: [Int]
    var duration: Int { ends.last ?? 0 }
    var isMoving: Bool { frames.count > 1 }
    var size: CGSize { CGSize(width: frames[0].width, height: frames[0].height) }

    init(frames: [CGImage], ends: [Int]) {
        self.frames = frames
        self.ends = ends
    }

    /// Opens the data only if it really is a GIF or PNG of a sensible size, before any picture is decoded.
    static func source(_ data: Data) -> CGImageSource? {
        let starts = [Data("GIF87a".utf8), Data("GIF89a".utf8), Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])]
        guard starts.contains(where: data.starts),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              let type = CGImageSourceGetType(source) as String?, type == UTType.gif.identifier || type == UTType.png.identifier,
              (1...2000).contains(CGImageSourceGetCount(source)),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, (1...2000).contains(width),
              let height = info[kCGImagePropertyPixelHeight] as? Int, (1...2000).contains(height)
        else { return nil }
        return source
    }

    /// Skips frames evenly when all of them would need too much memory.
    convenience init?(data: Data, maxPixels: Int = 60_000_000) {
        guard let source = Self.source(data), let first = CGImageSourceCreateImageAtIndex(source, 0, nil),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let count = CGImageSourceGetCount(source)
        let width = first.width, height = first.height
        guard width <= 2000, height <= 2000 else { return nil }
        let step = max(1, Int((Double(width * height * count) / Double(maxPixels)).rounded(.up)))
        var frames: [CGImage] = [], ends: [Int] = [], time = 0
        for index in 0..<count {
            let keep = index % step == 0
            if keep, index > 0 { ends.append(time) }
            let info = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = info?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double ?? 0
            // Like browsers, treat "no delay" as a tenth of a second.
            time += delay > 0.011 && delay < 60 ? Int((delay * 100).rounded()) : 10
            guard keep else { continue }
            guard !Task.isCancelled,
                  let image = CGImageSourceCreateImageAtIndex(source, index, nil),
                  let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return nil }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            guard let frame = ctx.makeImage() else { return nil }
            frames.append(frame)
        }
        ends.append(time)
        self.init(frames: frames, ends: ends)
    }

    func index(at time: Int) -> Int {
        let time = time % max(duration, 1)
        return ends.firstIndex { time < $0 } ?? 0
    }

    /// Draws into the current graphics context, which must be flipped.
    func draw(in rect: CGRect, at time: Int) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.interpolationQuality = .high
        ctx.translateBy(x: rect.minX, y: rect.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(frames[index(at: time)], in: CGRect(origin: .zero, size: rect.size))
        ctx.restoreGState()
    }
}
