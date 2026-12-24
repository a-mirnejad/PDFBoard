import UIKit

/// Paints strokes, pointers and paper. The screen, the video and the exported PDF all use this one code path.
/// Every context passed in is top-left based and scaled to page units.
enum Drawing {
    /// Width factor and opacity of each glow layer; a white core goes on top.
    private static let glow: [(CGFloat, CGFloat)] = [(3.6, 0.16), (2.2, 0.32), (1.25, 1)]

    private static func mid(_ a: InkPoint, _ b: InkPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    static func path(_ p: [InkPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = p.first, let last = p.last else { return path }
        path.move(to: first.cg)
        if p.count == 1 {
            path.addLine(to: CGPoint(x: first.x + 0.01, y: first.y))
            return path
        }
        for i in 1..<max(1, p.count - 1) {
            path.addQuadCurve(to: mid(p[i], p[i + 1]), control: p[i].cg)
        }
        path.addLine(to: last.cg)
        return path
    }

    private static func line(_ path: CGPath, _ color: UIColor, _ width: CGFloat, _ alpha: CGFloat, in c: CGContext) {
        c.setStrokeColor(color.withAlphaComponent(alpha).cgColor)
        c.setLineWidth(width)
        c.addPath(path)
        c.strokePath()
    }

    static func stroke(_ s: Stroke, in c: CGContext, alpha: CGFloat = 1) {
        guard let first = s.points.first else { return }
        c.setLineCap(.round)
        c.setLineJoin(.round)
        let color = UIColor(hex: s.color)

        if s.tool == .highlighter {
            line(path(s.points), color, s.width, 0.38 * alpha, in: c)
        } else if s.neon {
            let shape = path(s.points)
            for (w, a) in glow { line(shape, color, s.width * w, a * alpha, in: c) }
            line(shape, .white, s.width * 0.45, 0.92 * alpha, in: c)
        } else if s.tool == .laser {
            line(path(s.points), color, s.width, alpha, in: c)
        } else {
            // Pen: width follows pressure, one short curve at a time.
            c.setStrokeColor(color.withAlphaComponent(alpha).cgColor)
            let p = s.points
            if p.count == 1 {
                c.setLineWidth(s.width * first.m)
                c.move(to: first.cg)
                c.addLine(to: CGPoint(x: first.x + 0.01, y: first.y))
                c.strokePath()
                return
            }
            // Segments outside the area being repainted are skipped; on a long stroke that is nearly all of them.
            let area = c.boundingBoxOfClipPath.insetBy(dx: -s.width * 2, dy: -s.width * 2)
            let culls = !area.isNull && !area.isEmpty
            for i in 1..<p.count {
                let a = p[i - 1], b = p[i], before = p[max(0, i - 2)]
                if culls && (max(a.x, b.x, before.x) < area.minX || min(a.x, b.x, before.x) > area.maxX
                    || max(a.y, b.y, before.y) < area.minY || min(a.y, b.y, before.y) > area.maxY) { continue }
                c.setLineWidth(s.width * a.m)
                c.move(to: i == 1 ? a.cg : mid(p[i - 2], a))
                c.addQuadCurve(to: mid(a, p[i]), control: a.cg)
                c.strokePath()
            }
            let last = p[p.count - 1]
            c.setLineWidth(s.width * last.m)
            c.move(to: mid(p[p.count - 2], last))
            c.addLine(to: last.cg)
            c.strokePath()
        }
    }

    static func dot(_ s: Stroke, in c: CGContext, alpha: CGFloat) {
        guard let p = s.points.last else { return }
        let color = UIColor(hex: s.color)
        let radius = s.width * 1.5
        func disc(_ r: CGFloat, _ fill: UIColor, _ a: CGFloat) {
            c.setFillColor(fill.withAlphaComponent(a * alpha).cgColor)
            c.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
        }
        if s.neon {
            disc(radius * 2.6, color, 0.14)
            disc(radius * 1.8, color, 0.28)
            disc(radius, color, 1)
            disc(radius * 0.45, .white, 0.95)
        } else {
            disc(radius, color, 1)
        }
    }

    static func paper(_ page: Page, in c: CGContext) {
        let dark = page.paper == .board
        c.setFillColor(dark ? UIColor(hex: "#1B1D22").cgColor : UIColor.white.cgColor)
        c.fill(CGRect(origin: .zero, size: page.size))
        guard page.paper == .lines || page.paper == .grid else { return }
        let gap = page.width / 32
        c.setStrokeColor(UIColor(hex: "#BCCBD6").cgColor)
        c.setLineWidth(page.width / 1400)
        for y in stride(from: gap * 1.5, to: page.height, by: gap) {
            c.move(to: CGPoint(x: 0, y: y))
            c.addLine(to: CGPoint(x: page.width, y: y))
        }
        if page.paper == .grid {
            for x in stride(from: gap / 2, to: page.width, by: gap) {
                c.move(to: CGPoint(x: x, y: 0))
                c.addLine(to: CGPoint(x: x, y: page.height))
            }
        }
        c.strokePath()
    }

    /// The area a stroke covers, glow included.
    static func bounds(_ s: Stroke) -> CGRect {
        guard let first = s.points.first else { return .null }
        var x0 = first.x, x1 = first.x, y0 = first.y, y1 = first.y
        for p in s.points {
            x0 = min(x0, p.x); x1 = max(x1, p.x)
            y0 = min(y0, p.y); y1 = max(y1, p.y)
        }
        return CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0).insetBy(dx: -s.reach - 1, dy: -s.reach - 1)
    }

    /// Distance test used by the eraser.
    static func hits(_ s: Stroke, _ point: CGPoint, radius: CGFloat) -> Bool {
        let limit = radius + s.width / 2
        guard let first = s.points.first else { return false }
        if s.points.count == 1 { return hypot(first.x - point.x, first.y - point.y) < limit }
        for i in 1..<s.points.count {
            let a = s.points[i - 1], b = s.points[i]
            let dx = b.x - a.x, dy = b.y - a.y
            let length = dx * dx + dy * dy
            let raw = length == 0 ? 0 : ((point.x - a.x) * dx + (point.y - a.y) * dy) / length
            let t = min(max(raw, 0), 1)
            if hypot(a.x + t * dx - point.x, a.y + t * dy - point.y) < limit { return true }
        }
        return false
    }
}
