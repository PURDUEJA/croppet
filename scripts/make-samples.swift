// Draws the example pictures for the website and README, so that none of them belong to anyone else.
// Run from the project folder: swift scripts/make-samples.swift
// docs/samples gets each one. Moving ones are saved twice: as a GIF, and as a PNG with the frames side by side for the website to play.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let ink = color(0x17202E), lemon = color(0xF9CB2E), shade = color(0xE8A90C), pale = color(0xFFE88A), leaf = color(0x3E9B4F)
let coral = color(0xF2654A), sky = color(0x7CC6E8), white = CGColor(gray: 1, alpha: 1)
let turn = CGFloat.pi * 2

func color(_ rgb: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: alpha)
}

func picture(_ width: Int, _ height: Int, _ draw: (CGContext) -> Void) -> CGImage {
    let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    // Everything is drawn from the top left, at half the final size.
    c.translateBy(x: 0, y: CGFloat(height))
    c.scaleBy(x: 2, y: -2)
    c.setLineCap(.round)
    c.setLineJoin(.round)
    draw(c)
    return c.makeImage()!
}

extension CGContext {
    func at(_ x: CGFloat, _ y: CGFloat, turn angle: CGFloat = 0, scale: CGFloat = 1, stretch: CGFloat = 1, _ draw: () -> Void) {
        saveGState()
        translateBy(x: x, y: y)
        rotate(by: angle)
        scaleBy(x: scale / stretch, y: scale * stretch)
        draw()
        restoreGState()
    }

    func shape(_ fill: CGColor?, line: CGFloat = 4, _ path: (CGMutablePath) -> Void) {
        let shape = CGMutablePath()
        path(shape)
        addPath(shape)
        if let fill { setFillColor(fill) }
        setStrokeColor(ink)
        setLineWidth(line)
        drawPath(using: fill == nil ? .stroke : line > 0 ? .fillStroke : .fill)
    }

    func oval(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ fill: CGColor, line: CGFloat = 0) {
        shape(fill, line: line) { $0.addEllipse(in: CGRect(x: x - w / 2, y: y - h / 2, width: w, height: h)) }
    }

    func curve(_ points: [CGFloat], line: CGFloat = 5, stroke: CGColor = ink) {
        setStrokeColor(stroke)
        setLineWidth(line)
        move(to: CGPoint(x: points[0], y: points[1]))
        if points.count == 4 { addLine(to: CGPoint(x: points[2], y: points[3])) }
        else { addQuadCurve(to: CGPoint(x: points[4], y: points[5]), control: CGPoint(x: points[2], y: points[3])) }
        strokePath()
    }

    func words(_ text: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat, font: String? = nil, fill: CGColor = white, outline: CGFloat = 0) {
        let face = font.flatMap { NSFont(name: $0, size: size) } ?? .systemFont(ofSize: size, weight: .black)
        saveGState()
        textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        for isOutline in outline > 0 ? [true, false] : [false] {
            var style: [NSAttributedString.Key: Any] = [.font: face, .foregroundColor: NSColor(cgColor: fill)!]
            if isOutline { style[.strokeColor] = NSColor(cgColor: ink)!; style[.strokeWidth] = outline / size * 200 }
            let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: style))
            let bounds = CTLineGetBoundsWithOptions(line, .useGlyphPathBounds)
            textPosition = CGPoint(x: x - bounds.midX, y: y + bounds.midY)
            CTLineDraw(line, self)
        }
        restoreGState()
    }
}

// MARK: The lemon

enum Face { case happy, laugh, love, shock, sad, cross, sleepy, cool, plain }

/// About 100 across, centred on 0, 0.
func lemon(_ c: CGContext, _ face: Face, look: CGFloat = 0, glasses: CGFloat? = nil, line: CGFloat = 4) {
    c.shape(leaf, line: line) { p in
        p.move(to: CGPoint(x: 4, y: -44)); p.addQuadCurve(to: CGPoint(x: 40, y: -58), control: CGPoint(x: 16, y: -66))
        p.addQuadCurve(to: CGPoint(x: 4, y: -44), control: CGPoint(x: 30, y: -40)); p.closeSubpath()
    }
    let body = CGMutablePath()
    body.move(to: CGPoint(x: -60, y: 2))
    body.addCurve(to: CGPoint(x: 0, y: -46), control1: CGPoint(x: -48, y: -10), control2: CGPoint(x: -40, y: -46))
    body.addCurve(to: CGPoint(x: 60, y: 2), control1: CGPoint(x: 40, y: -46), control2: CGPoint(x: 48, y: -10))
    body.addCurve(to: CGPoint(x: 0, y: 46), control1: CGPoint(x: 48, y: 14), control2: CGPoint(x: 40, y: 46))
    body.addCurve(to: CGPoint(x: -60, y: 2), control1: CGPoint(x: -40, y: 46), control2: CGPoint(x: -48, y: 14))
    body.closeSubpath()
    c.shape(lemon, line: 0) { $0.addPath(body) }
    c.saveGState()
    c.addPath(body); c.clip()
    c.shape(shade, line: 0) { p in
        p.addRect(CGRect(x: -70, y: -60, width: 140, height: 120)); p.addEllipse(in: CGRect(x: -74, y: -80, width: 138, height: 116))
    }
    c.shape(lemon, line: 0) { $0.addEllipse(in: CGRect(x: -74, y: -80, width: 138, height: 116)) }
    c.at(-26, -26, turn: -0.6) { c.oval(0, 0, 24, 9, pale) }
    c.restoreGState()
    c.shape(nil, line: line) { $0.addPath(body) }

    func eyes(_ draw: (CGFloat) -> Void) { for x in [-18, 18] as [CGFloat] { c.at(x, -6) { draw(x) } } }
    func dots() { eyes { _ in c.oval(look, 0, 9, 12, ink); c.oval(look + 1.5, -2.5, 3, 3.5, white) } }
    func cheeks() { for x in [-34, 34] as [CGFloat] { c.oval(x, 8, 12, 7, color(0xF59A3C)) } }
    func open(_ height: CGFloat) {
        c.shape(color(0x7A2230), line: 3.5) { p in
            p.move(to: CGPoint(x: -14, y: 9)); p.addLine(to: CGPoint(x: 14, y: 9))
            p.addCurve(to: CGPoint(x: -14, y: 9), control1: CGPoint(x: 14, y: 9 + height), control2: CGPoint(x: -14, y: 9 + height)); p.closeSubpath()
        }
    }
    switch face {
    case .plain: dots(); c.curve([-8, 13, 8, 13], line: 4)
    case .happy: cheeks(); dots(); open(20)
    case .laugh:
        eyes { _ in c.curve([-8, 3, 0, -10, 8, 3], line: 4.5) }
        open(26)
        for x in [-1, 1] as [CGFloat] { c.at(x * 38, 4, turn: x * 0.5) { c.oval(0, 0, 11, 17, sky, line: 3) } }
    case .love:
        cheeks(); open(20)
        eyes { _ in c.at(0, 0, scale: 0.24) { heart(c, coral, line: 0) } }
    case .shock: eyes { _ in c.oval(0, -2, 17, 20, white, line: 3.5); c.oval(0, -2, 5, 6, ink) }; c.oval(0, 20, 14, 18, color(0x7A2230), line: 3.5)
    case .sad:
        dots(); c.curve([-11, 21, 0, 9, 11, 21], line: 4.5)
        c.oval(-20, 14, 9, 15, sky, line: 3)
    case .cross:
        dots(); c.curve([-11, 20, 0, 11, 11, 20], line: 4.5)
        c.curve([-28, -20, -11, -13], line: 5); c.curve([28, -20, 11, -13], line: 5)
    case .sleepy: eyes { _ in c.curve([-8, -2, 0, 7, 8, -2], line: 4.5) }; c.oval(0, 16, 10, 9, color(0x7A2230), line: 3)
    case .cool: c.curve([-8, 14, 4, 23, 16, 11], line: 4.5)
    }
    if let y = glasses ?? (face == .cool ? 0 : nil) {
        c.at(0, y - 6) {
            c.curve([-36, -5, 36, -5], line: 5)
            for x in [-34, 4] as [CGFloat] {
                c.shape(ink, line: 3) { $0.addPath(CGPath(roundedRect: CGRect(x: x, y: -6, width: 30, height: 18), cornerWidth: 7, cornerHeight: 7, transform: nil)) }
                c.curve([x + 7, 0, x + 13, 0], line: 3, stroke: white)
            }
        }
    }
}

func heart(_ c: CGContext, _ fill: CGColor, line: CGFloat = 4) {
    c.shape(fill, line: line) { p in
        p.move(to: CGPoint(x: 0, y: 38))
        p.addCurve(to: CGPoint(x: 0, y: -18), control1: CGPoint(x: -72, y: -8), control2: CGPoint(x: -30, y: -58))
        p.addCurve(to: CGPoint(x: 0, y: 38), control1: CGPoint(x: 30, y: -58), control2: CGPoint(x: 72, y: -8)); p.closeSubpath()
    }
}

func burst(_ c: CGContext, _ points: Int, _ outer: CGFloat, _ inner: CGFloat, _ fill: CGColor, line: CGFloat = 4) {
    c.shape(fill, line: line) { p in
        for i in 0..<points * 2 {
            let r = i % 2 == 0 ? outer : inner, a = turn * CGFloat(i) / CGFloat(points * 2)
            let spot = CGPoint(x: cos(a) * r, y: sin(a) * r)
            i == 0 ? p.move(to: spot) : p.addLine(to: spot)
        }
        p.closeSubpath()
    }
}

/// Bent at the elbow or knee.
func limb(_ c: CGContext, _ points: [CGFloat], end: CGColor = white) {
    c.curve(points, line: 5)
    c.oval(points[4], points[5], 13, 11, end, line: 3.5)
}

// MARK: The pictures. Time runs from 0 to 1.

typealias Scene = (_ c: CGContext, _ t: CGFloat) -> Void

let gifs: [(String, Scene)] = [
    ("dance", { c, t in
        c.setFillColor(coral); c.fill(CGRect(x: 0, y: 0, width: 240, height: 180))
        c.at(120, 80) { for i in 0..<12 where i % 2 == 0 { c.shape(color(0xF7836B), line: 0) { p in
            let a = turn * (CGFloat(i) + t * 2) / 12, b = a + turn / 12
            p.move(to: .zero); p.addLine(to: CGPoint(x: cos(a) * 220, y: sin(a) * 220)); p.addLine(to: CGPoint(x: cos(b) * 220, y: sin(b) * 220)); p.closeSubpath()
        } } }
        c.setFillColor(color(0x9E3528)); c.fill(CGRect(x: 0, y: 150, width: 240, height: 30))
        let sway = sin(t * turn), hop = abs(sin(t * turn * 2)) * 13
        c.oval(120, 157, 92 - hop, 11, color(0x7E261C))
        c.at(120 + sway * 13, 90 - hop) {
            limb(c, [-20, 36, -31 + sway * 9, 50, -25 - sway * 13, 62 + hop], end: ink)
            limb(c, [20, 36, 31 + sway * 9, 50, 25 - sway * 13, 62 + hop], end: ink)
            c.at(0, 0, turn: sway * 0.2, stretch: 1 + (hop - 6) * 0.007) {
                limb(c, [-52, 8, -77, 6 + sway * 24, -71, -22 - sway * 27])
                limb(c, [52, 8, 77, 6 - sway * 24, 71, -22 + sway * 27])
                lemon(c, .cool)
            }
        }
    }),
    ("rain", { c, t in
        c.setFillColor(sky); c.fill(CGRect(x: 0, y: 0, width: 240, height: 180))
        for i in 0..<14 {
            let x = CGFloat(i * 53 % 240) + 6, y = (CGFloat(i * 37 % 100) / 100 + t).truncatingRemainder(dividingBy: 1) * 230 - 25
            c.at(x, y, turn: CGFloat(i) + t * turn * (i % 2 == 0 ? 1 : -1), scale: 0.26) { lemon(c, .plain, line: 7) }
        }
        let bob = sin(t * turn) * 3
        c.at(98, 130 + bob, scale: 0.86) {
            c.curve([44, 26, 44, -62], line: 5)
            c.shape(coral) { p in
                p.move(to: CGPoint(x: -34, y: -58)); p.addCurve(to: CGPoint(x: 122, y: -58), control1: CGPoint(x: -22, y: -118), control2: CGPoint(x: 110, y: -118))
                for i in 1...3 { let x = 122 - CGFloat(i) * 52; p.addQuadCurve(to: CGPoint(x: x, y: -58), control: CGPoint(x: x + 26, y: -72)) }
                p.closeSubpath()
            }
            lemon(c, .happy); c.oval(45, 22, 14, 13, white, line: 3.5)
        }
    }),
    ("shades", { c, t in
        c.setFillColor(color(0x263A52)); c.fill(CGRect(x: 0, y: 0, width: 240, height: 180))
        let fall = min(1, t * 1.9), landed = fall == 1
        if landed { c.at(120, 92, turn: t * 0.8) { burst(c, 14, 260, 42, color(0x35506F), line: 0) } }
        let nod = landed ? sin((t - 0.53) * turn * 2.1) * 4 : 0
        c.at(120, 98 + nod, scale: 1.35) { lemon(c, landed ? .cool : .plain, glasses: -92 + 92 * fall * fall) }
    }),
    ("roll", { c, t in
        c.setFillColor(pale); c.fill(CGRect(x: 0, y: 0, width: 240, height: 180))
        c.setFillColor(leaf); c.fill(CGRect(x: 0, y: 136, width: 240, height: 44))
        for i in 0..<7 { c.curve([CGFloat(i) * 40 - t * 40, 150, CGFloat(i) * 40 - t * 40 + 14, 150], line: 4, stroke: color(0x2C7A3C)) }
        c.oval(120, 141, 96, 9, color(0x2C7A3C))
        c.at(120, 90 - abs(sin(t * turn)) * 6, turn: t * turn, scale: 0.95) { lemon(c, .laugh) }
        for i in 0..<3 { c.curve([24 - CGFloat(i % 2) * 8, 66 + CGFloat(i) * 22, 44 - CGFloat(i % 2) * 8, 66 + CGFloat(i) * 22], line: 4, stroke: color(0xD8A51A)) }
    }),
]

let stickers: [(String, Scene)] = [
    ("cup", { c, t in
        c.at(80, 86, turn: sin(t * turn) * 0.1) {
            c.curve([14, -30, 30, -74], line: 13); c.curve([14, -30, 30, -74], line: 6, stroke: coral)
            c.shape(color(0xDFF3FB)) { p in p.addLines(between: [CGPoint(x: -38, y: -36), CGPoint(x: 38, y: -36), CGPoint(x: 27, y: 48), CGPoint(x: -27, y: 48)]); p.closeSubpath() }
            let wave = sin(t * turn) * 5
            c.shape(lemon, line: 0) { p in
                p.move(to: CGPoint(x: -33, y: -14 - wave)); p.addCurve(to: CGPoint(x: 33, y: -14 + wave), control1: CGPoint(x: -12, y: -22 + wave), control2: CGPoint(x: 12, y: -6 - wave))
                p.addLine(to: CGPoint(x: 25, y: 46)); p.addLine(to: CGPoint(x: -25, y: 46)); p.closeSubpath()
            }
            c.at(0, 16, scale: 0.9) { for x in [-10, 10] as [CGFloat] { c.oval(x, 0, 7, 10, ink) }; c.curve([-7, 9, 0, 17, 7, 9], line: 4) }
        }
    }),
    ("wow", { c, t in
        c.at(80, 80, scale: 1 + sin(t * turn) * 0.06) {
            c.at(0, 0, turn: t * turn / 12) { burst(c, 12, 68, 50, coral) }
            c.at(0, 0, turn: -0.12) { c.words("WOW", 0, 0, size: 36) }
        }
    }),
    ("heart", { c, t in c.at(80, 84, scale: 1.35 + pow(abs(sin(t * turn / 2 * 2)), 3) * 0.16) { heart(c, coral); c.at(-22, -24, turn: -0.6) { c.oval(0, 0, 18, 9, color(0xFFB3A3)) } } }),
    ("sold-out", { c, t in
        c.at(80, 80, turn: -0.16 + sin(t * turn) * 0.07) {
            c.shape(color(0x2B77F0)) { $0.addPath(CGPath(roundedRect: CGRect(x: -66, y: -29, width: 132, height: 58), cornerWidth: 10, cornerHeight: 10, transform: nil)) }
            c.words("SOLD OUT", 0, 0, size: 22)
        }
    }),
    ("slice", { c, t in
        c.at(80, 80, turn: t * turn / 8) {
            c.oval(0, 0, 124, 124, lemon, line: 4); c.oval(0, 0, 104, 104, color(0xFFF7D6))
            for i in 0..<8 { c.at(0, 0, turn: turn * CGFloat(i) / 8) { c.shape(color(0xFFDD55), line: 0) { p in
                p.move(to: CGPoint(x: 0, y: -8)); p.addCurve(to: CGPoint(x: 0, y: -8), control1: CGPoint(x: -34, y: -62), control2: CGPoint(x: 34, y: -62)); p.closeSubpath()
            } } }
        }
    }),
    ("sun", { c, t in
        c.at(80, 80) {
            c.at(0, 0, turn: t * turn / 10) { burst(c, 10, 70, 46, color(0xFF9F2E)) }
            c.oval(0, 0, 78, 78, lemon, line: 4)
            for x in [-14, 14] as [CGFloat] { c.oval(x, -5, 8, 11, ink) }
            c.curve([-14, 9, 0, 24, 14, 9], line: 4.5)
        }
    }),
]

let emojis: [(String, Face)] = [
    ("happy", .happy), ("laugh", .laugh), ("love", .love), ("cool", .cool), ("shock", .shock), ("sad", .sad), ("cross", .cross), ("sleepy", .sleepy),
]

func caption(_ c: CGContext, _ top: String, _ bottom: String) {
    c.words(top, 120, 21, size: 24, font: "Impact", outline: 3)
    c.words(bottom, 120, 160, size: 24, font: "Impact", outline: 3)
}

let memes: [(String, (CGContext) -> Void)] = [
    ("chart", { c in
        c.setFillColor(color(0xBFE3D0)); c.fill(CGRect(x: 0, y: 0, width: 240, height: 180))
        for (i, h) in [30, 44, 60, 84, 112].enumerated() { c.shape(coral, line: 3.5) { $0.addRect(CGRect(x: 124 + CGFloat(i) * 22, y: 180 - CGFloat(h), width: 22, height: CGFloat(h) + 6)) } }
        c.at(66, 98, turn: -0.1) { lemon(c, .cool) }
        caption(c, "ONE GOOD TUESDAY", "ME, A BUSINESS EXPERT")
    }),
    ("sugar", { c in
        c.setFillColor(color(0x6D7F93)); c.fill(CGRect(x: 0, y: 0, width: 240, height: 180))
        c.setFillColor(color(0x4C5B6C)); c.fill(CGRect(x: 0, y: 124, width: 240, height: 56))
        c.at(84, 92) { lemon(c, .sad) }
        c.at(184, 104, turn: 1.45) { c.shape(white) { $0.addRect(CGRect(x: -22, y: -28, width: 44, height: 56)) }; c.words("SUGAR", 0, 0, size: 11, fill: ink) }
        caption(c, "40 CUSTOMERS WAITING", "NO SUGAR LEFT")
    }),
    ("days", { c in
        c.setFillColor(color(0x39485C)); c.fill(CGRect(x: 0, y: 0, width: 120, height: 180))
        c.setFillColor(color(0xF29E4C)); c.fill(CGRect(x: 120, y: 0, width: 120, height: 180))
        c.at(60, 92, scale: 0.85) { lemon(c, .sleepy) }
        c.at(180, 92, turn: 0.12, scale: 0.85) { lemon(c, .laugh) }
        c.words("MONDAY", 60, 160, size: 24, font: "Impact", outline: 3)
        c.words("FRIDAY", 180, 160, size: 24, font: "Impact", outline: 3)
    }),
    ("meeting", { c in
        c.setFillColor(color(0xE9D8B8)); c.fill(CGRect(x: 0, y: 0, width: 240, height: 180))
        for (i, x) in [44, 120, 196].enumerated() { c.at(CGFloat(x), 88, scale: 0.62) { lemon(c, i == 1 ? .shock : .plain, look: i == 0 ? 4 : -4) } }
        c.shape(color(0x9A6A3C)) { $0.addRect(CGRect(x: -10, y: 116, width: 260, height: 80)) }
        caption(c, "WHO CHANGED", "THE RECIPE?")
    }),
]

// MARK: Files

/// Like a paper sticker: a white edge all the way round.
func cutOut(_ image: CGImage) -> CGImage {
    picture(image.width, image.height) { c in
        let all = CGRect(x: 0, y: 0, width: image.width / 2, height: image.height / 2)
        func paste(_ dx: CGFloat, _ dy: CGFloat) {
            c.saveGState(); c.translateBy(x: dx, y: all.height + dy); c.scaleBy(x: 1, y: -1); c.draw(image, in: all); c.restoreGState()
        }
        c.beginTransparencyLayer(auxiliaryInfo: nil)
        for i in 0..<32 { let a = turn * CGFloat(i) / 32; paste(cos(a) * 5, sin(a) * 5) }
        c.setBlendMode(.sourceIn); c.setFillColor(white); c.fill(all)
        c.endTransparencyLayer()
        paste(0, 0)
    }
}

func write(_ image: CGImage, _ file: String) {
    let out = CGImageDestinationCreateWithURL(URL(filePath: file) as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(out, image, nil)
    CGImageDestinationFinalize(out)
}

/// GIF pixels are either there or not, so half-covered ones at the edge are decided here.
func hardEdges(_ image: CGImage) -> CGImage {
    let w = image.width, h = image.height
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let c = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    for i in stride(from: 0, to: bytes.count, by: 4) {
        let a = Int(bytes[i + 3])
        for k in 0..<3 { bytes[i + k] = a < 128 ? 0 : UInt8(min(255, Int(bytes[i + k]) * 255 / a)) }
        bytes[i + 3] = a < 128 ? 0 : 255
    }
    return c.makeImage()!
}

/// Fewer shades, which the eye does not miss here, make a much smaller PNG.
func lighter(_ image: CGImage) -> CGImage {
    let w = image.width, h = image.height
    let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    c.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
    let bytes = c.data!.assumingMemoryBound(to: UInt8.self)
    for i in 0..<w * h * 4 where bytes[i] != 255 { bytes[i] = bytes[i] & 0xF0 | bytes[i] >> 4 }
    return c.makeImage()!
}

let folder = "docs/samples"
try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
let count = 12
// The website shows these at about two thirds of the size of the GIF files.
for (kind, scenes, w, h, small) in [("gifs", gifs, 480, 360, CGSize(width: 320, height: 240)), ("stickers", stickers, 320, 320, CGSize(width: 220, height: 220))] {
    for (name, scene) in scenes {
        let frames = (0..<count).map { i -> CGImage in
            let image = picture(w, h) { scene($0, CGFloat(i) / CGFloat(count)) }
            return kind == "stickers" ? cutOut(image) : image
        }
        let out = CGImageDestinationCreateWithURL(URL(filePath: "\(folder)/\(kind)-\(name).gif") as CFURL, UTType.gif.identifier as CFString, count, nil)!
        CGImageDestinationSetProperties(out, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)
        for frame in frames {
            CGImageDestinationAddImage(out, hardEdges(frame), [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
        }
        CGImageDestinationFinalize(out)
        write(lighter(picture(Int(small.width) * count, Int(small.height)) { c in
            c.interpolationQuality = .high
            for (i, frame) in frames.enumerated() {
                c.saveGState(); c.translateBy(x: CGFloat(i) * small.width / 2, y: small.height / 2); c.scaleBy(x: 1, y: -1)
                c.draw(frame, in: CGRect(x: 0, y: 0, width: small.width / 2, height: small.height / 2)); c.restoreGState()
            }
        }), "\(folder)/\(kind)-\(name).png")
    }
}
for (name, face) in emojis {
    write(lighter(picture(280, 280) { c in c.at(70, 74, scale: 1.05) { lemon(c, face) } }), "\(folder)/emojis-\(name).png")
}
for (name, scene) in memes { write(lighter(picture(480, 360, scene)), "\(folder)/static-memes-\(name).png") }
