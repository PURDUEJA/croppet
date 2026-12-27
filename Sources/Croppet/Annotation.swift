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

    static func textAttributes(color: NSColor, width: CGFloat) -> [NSAttributedString.Key: Any] {
        [.font: NSFont.systemFont(ofSize: 12 + width * 3, weight: .semibold), .foregroundColor: color]
    }

    /// The area the text covers. Empty for every other kind of mark.
    var textRect: CGRect {
        guard tool == .text, let origin = points.first else { return .null }
        return CGRect(origin: origin, size: (text as NSString).size(withAttributes: Self.textAttributes(color: color, width: width)))
    }

    /// Draws into the current graphics context, which must be flipped.
    func draw() {
        guard let first = points.first, let last = points.last else { return }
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
            (text as NSString).draw(at: first, withAttributes: Self.textAttributes(color: color, width: width))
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
