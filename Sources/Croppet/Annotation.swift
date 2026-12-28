import AppKit

enum Tool: String, CaseIterable {
    case pen, line, arrow, box, ellipse, highlighter, text

    var symbol: String {
        switch self {
        case .pen: "scribble"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .box: "rectangle"
        case .ellipse: "circle"
        case .highlighter: "highlighter"
        case .text: "textformat"
        }
    }
}

/// One mark on the screenshot. Coordinates are points from the top left of the screen.
struct Annotation {
    var tool: Tool
    var color: NSColor
    var width: CGFloat
    var points: [CGPoint]
    var text = ""
    /// Set when the mark is a GIF. Its points are then two opposite corners, as for a box.
    var clip: GifClip?

    init(tool: Tool, color: NSColor, width: CGFloat, points: [CGPoint], text: String = "") {
        self.tool = tool
        self.color = color
        self.width = width
        self.points = points
        self.text = text
    }

    init(clip: GifClip, rect: CGRect) {
        self.init(tool: .box, color: .clear, width: 0, points: [])
        self.clip = clip
        self.rect = rect
    }

    var rect: CGRect {
        get { CGRect(from: points.first ?? .zero, to: points.last ?? .zero) }
        set { points = [newValue.origin, CGPoint(x: newValue.maxX, y: newValue.maxY)] }
    }

    static func textAttributes(color: NSColor, width: CGFloat) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: 12 + width * 3, weight: .semibold), .foregroundColor: color]
    }

    /// The room for text between where it starts and the edge it wraps at. Never less than one letter.
    static func textWidth(from x: CGFloat, to edge: CGFloat, width: CGFloat) -> CGFloat {
        max(edge - x, 12 + width * 3)
    }

    /// The area the text covers when it wraps at the given edge. Empty for every other kind of mark.
    func textRect(wrappingAt edge: CGFloat) -> CGRect {
        guard tool == .text, let origin = points.first else { return .null }
        let room = CGSize(width: Self.textWidth(from: origin.x, to: edge, width: width), height: .greatestFiniteMagnitude)
        let size = (text as NSString).boundingRect(
            with: room, options: .usesLineFragmentOrigin, attributes: Self.textAttributes(color: color, width: width)).size
        return CGRect(origin: origin, size: CGSize(width: size.width.rounded(.up), height: size.height.rounded(.up)))
    }

    /// Draws into the current graphics context, which must be flipped. Text wraps at the given edge.
    /// The time picks the frame of a GIF.
    func draw(wrappingAt edge: CGFloat, at time: Int = 0) {
        guard let first = points.first, let last = points.last else { return }
        if let clip { return clip.draw(in: rect, at: time) }
        let path = NSBezierPath()
        path.lineWidth = width
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        color.set()

        switch tool {
        case .pen, .highlighter:
            if tool == .highlighter {
                path.lineWidth = width * 5
                color.withAlphaComponent(0.4).set()
            }
            path.move(to: first)
            points.dropFirst().forEach { path.line(to: $0) }
        case .line:
            path.move(to: first)
            path.line(to: last)
        case .arrow:
            let length = hypot(last.x - first.x, last.y - first.y)
            guard length > 0 else { return }
            let head = min(8 + width * 3, length)
            let ux = (last.x - first.x) / length, uy = (last.y - first.y) / length
            let base = CGPoint(x: last.x - ux * head, y: last.y - uy * head)
            let tip = NSBezierPath()
            tip.move(to: last)
            tip.line(to: CGPoint(x: base.x - uy * head * 0.5, y: base.y + ux * head * 0.5))
            tip.line(to: CGPoint(x: base.x + uy * head * 0.5, y: base.y - ux * head * 0.5))
            tip.close()
            tip.fill()
            path.lineCapStyle = .butt
            path.move(to: first)
            path.line(to: base)
        case .box:
            path.lineJoinStyle = .miter
            path.appendRect(CGRect(from: first, to: last))
        case .ellipse:
            path.appendOval(in: CGRect(from: first, to: last))
        case .text:
            let room = CGSize(width: Self.textWidth(from: first.x, to: edge, width: width), height: .greatestFiniteMagnitude)
            (text as NSString).draw(
                with: CGRect(origin: first, size: room), options: .usesLineFragmentOrigin,
                attributes: Self.textAttributes(color: color, width: width))
            return
        }
        path.stroke()
    }
}

extension CGRect {
    init(from a: CGPoint, to b: CGPoint) {
        self.init(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
    }
}
