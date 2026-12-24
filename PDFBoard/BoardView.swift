import UIKit

protocol BoardViewDelegate: AnyObject {
    func boardTurnPage(_ step: Int)
    func boardTwoFingerTap()
    func boardPencilDown()
    func boardFinished(_ stroke: Stroke)
    func boardErased(to strokes: [Stroke])
}

/// Shows one page and takes all touches.
///
/// The Pencil draws; fingers only turn pages. A touch never turns the page if it overlaps the Pencil,
/// starts just after the Pencil was lifted, moves, lasts long, or is as large as a palm.
final class BoardView: UIView {
    weak var delegate: BoardViewDelegate?
    var settings = Settings() { didSet { live.eraserWidth = settings.eraserWidth } }

    private let sheet = UIView()
    private let paperLayer = CALayer()
    let ink = InkView()
    let live = LiveView()
    let laser = LaserView()
    private let quick = QuickResponse()
    private(set) var page: Page?
    var margin: CGFloat = 10 { didSet { setNeedsLayout() } }
    var onResize: (() -> Void)?
    /// Full screen has no shadow around the page.
    var isBare = false { didSet { shade.isHidden = isBare } }
    private let shade = UIView()
    private var lastSize = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        isMultipleTouchEnabled = true
        clipsToBounds = true
        sheet.isUserInteractionEnabled = false
        sheet.clipsToBounds = true
        paperLayer.isOpaque = true
        sheet.backgroundColor = .white
        paperLayer.contentsGravity = .resize
        paperLayer.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        sheet.layer.addSublayer(paperLayer)
        sheet.addSubview(ink)
        sheet.addSubview(live)
        sheet.addSubview(laser)
        shade.isUserInteractionEnabled = false
        shade.layer.shadowColor = UIColor.black.cgColor
        shade.layer.shadowOpacity = 0.13
        shade.layer.shadowRadius = 14
        shade.layer.shadowOffset = CGSize(width: 0, height: 6)
        addSubview(shade)
        addSubview(sheet)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: Layout

    func frame(for page: Page) -> CGRect {
        let room = bounds.insetBy(dx: margin, dy: margin)
        guard room.width > 1, room.height > 1 else { return .zero }
        let scale = min(room.width / page.width, room.height / page.height)
        let size = CGSize(width: (page.width * scale).rounded(), height: (page.height * scale).rounded())
        return CGRect(x: ((bounds.width - size.width) / 2).rounded(), y: ((bounds.height - size.height) / 2).rounded(),
                      width: size.width, height: size.height)
    }

    func pixelsWide(for page: Page) -> Int {
        max(1, Int((frame(for: page).width * (window?.screen.scale ?? UIScreen.main.scale)).rounded()))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        placeSheet()
        if bounds.size != lastSize {
            lastSize = bounds.size
            onResize?()
        }
    }

    private func placeSheet() {
        guard let page = page else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sheet.frame = frame(for: page)
        shade.frame = sheet.frame
        // A given shape spares the system from working the shadow out in every frame.
        shade.layer.shadowPath = CGPath(rect: sheet.bounds, transform: nil)
        paperLayer.frame = sheet.bounds
        ink.frame = sheet.bounds
        live.frame = sheet.bounds
        laser.frame = sheet.bounds
        CATransaction.commit()
    }

    /// Swaps the page in one step, with every implicit animation off.
    func show(_ page: Page, _ picture: PagePicture) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        paperLayer.contents = picture.paper
        if self.page?.id == page.id && self.page?.inkID == page.inkID {
            // The same page in another size or sharpness: writing goes on undisturbed.
            placeSheet()
            if picture.inkID == page.inkID { ink.sharpen(picture.ink) }
            return
        }
        cancelDrawing()
        if self.page?.id != page.id { laser.clear() }
        self.page = page
        placeSheet()
        live.pageWidth = page.width
        laser.pageWidth = page.width
        ink.set(page, image: picture.inkID == page.inkID ? picture.ink : PageRenderer.inkImage(page, pixelsWide: pixelsWide(for: page)))
    }

    /// Takes over the document's copy of the page after an edit made here; the screen already shows it.
    func adopt(_ page: Page) { self.page = page }

    // MARK: Drawing

    private weak var drawingTouch: UITouch?
    private var erasedFrom: [Stroke]?

    private func point(_ touch: UITouch) -> InkPoint {
        let at = touch.preciseLocation(in: sheet)
        let scale = (page?.width ?? 1) / max(sheet.bounds.width, 1)
        var m: CGFloat = 1
        if settings.tool == .pen && !settings.pen.neon && touch.type == .pencil && touch.maximumPossibleForce > 0 {
            // A normal writing force is 1.0; the curve keeps thin and thick strokes both readable.
            m = 0.55 + 0.45 * min(touch.force, 2.5)
        }
        return InkPoint(x: at.x * scale, y: at.y * scale, m: m)
    }

    private func begin(_ touch: UITouch) {
        guard page != nil else { return }
        finishDrawing()
        drawingTouch = touch
        quick.start(in: self)
        let first = point(touch)
        if settings.tool == .eraser {
            erasedFrom = page?.strokes
            ink.prepare()
            erase(first.cg)
            return
        }
        let style = settings.style
        let stroke = Stroke(tool: settings.tool, color: style.color, width: style.width, neon: style.neon, points: [first])
        if settings.tool == .laser {
            laser.begin(stroke, dot: settings.laserMode == .dot)
        } else {
            live.begin(stroke)
            ink.prepare()
        }
    }

    private func move(_ touch: UITouch, _ event: UIEvent?) {
        let samples = event?.coalescedTouches(for: touch) ?? [touch]
        if settings.tool == .eraser {
            for sample in samples { erase(point(sample).cg) }
            return
        }
        var points = samples.map { point($0) }
        if settings.tool == .laser {
            laser.extend(points)
            return
        }
        guard let last = live.current?.points.last else { return }
        var previous = last
        let gap = 0.4 * (page?.width ?? 1) / max(sheet.bounds.width, 1)
        points = points.compactMap { sample in
            guard hypot(sample.x - previous.x, sample.y - previous.y) >= gap else { return nil }
            var p = sample
            p.m = previous.m * 0.7 + p.m * 0.3
            previous = p
            return p
        }
        let ahead = (event?.predictedTouches(for: touch) ?? []).map { sample -> InkPoint in
            var p = point(sample)
            p.m = previous.m
            return p
        }
        live.extend(points, predicted: ahead)
    }

    private func erase(_ at: CGPoint) {
        live.moveRing(at)
        guard let strokes = page?.strokes else { return }
        var kept: [Stroke] = [], gone: [Stroke] = []
        for stroke in strokes {
            if Drawing.hits(stroke, at, radius: settings.eraserWidth) { gone.append(stroke) } else { kept.append(stroke) }
        }
        guard !gone.isEmpty else { return }
        page?.strokes = kept
        ink.erase(gone, leaving: kept)
    }

    func finishDrawing() {
        guard drawingTouch != nil else { return }
        drawingTouch = nil
        quick.end()
        if let before = erasedFrom {
            erasedFrom = nil
            live.moveRing(nil)
            if let after = page?.strokes, after.count != before.count { delegate?.boardErased(to: after) }
        } else if let stroke = live.current {
            page?.strokes.append(stroke)
            ink.append(stroke)
            live.end()
            delegate?.boardFinished(stroke)
        } else {
            laser.end(hold: settings.laserHold)
        }
    }

    private func cancelDrawing() {
        guard drawingTouch != nil else { return }
        drawingTouch = nil
        quick.end()
        if let before = erasedFrom {
            erasedFrom = nil
            live.moveRing(nil)
            page?.strokes = before
            if let page = page { ink.set(page, image: PageRenderer.inkImage(page, pixelsWide: pixelsWide(for: page))) }
        }
        live.end()
        laser.end(hold: 0)
    }

    #if DEBUG
    /// Drives the same code as the Pencil, for the self test.
    func testStroke(_ stroke: Stroke, step: ((TimeInterval) -> Void)? = nil) {
        guard let first = stroke.points.first else { return }
        var start = stroke
        start.points = [first]
        live.begin(start)
        ink.prepare()
        for p in stroke.points.dropFirst() {
            let time = CACurrentMediaTime()
            live.extend([p], predicted: [])
            live.layer.displayIfNeeded()
            step?(CACurrentMediaTime() - time)
        }
        page?.strokes.append(stroke)
        ink.append(stroke)
        live.end()
        delegate?.boardFinished(stroke)
    }

    func testErase(_ at: CGPoint) {
        erase(at)
        live.moveRing(nil)
        if let after = page?.strokes { delegate?.boardErased(to: after) }
    }
    #endif

    // MARK: Touches

    private struct Finger {
        let start: CGPoint
        let time: TimeInterval
        var bad: Bool
    }

    private var fingers: [ObjectIdentifier: Finger] = [:]
    private var most = 0
    private var gestureOK = true
    private weak var pencil: UITouch?
    private var pencilUp: TimeInterval = -10

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if touch.type == .pencil {
                pencil = touch
                gestureOK = false
                for key in fingers.keys { fingers[key]?.bad = true }
                if let old = drawingTouch, old.type != .pencil { cancelDrawing() }
                delegate?.boardPencilDown()
                begin(touch)
                continue
            }
            if fingers.isEmpty {
                most = 0
                gestureOK = true
            }
            let bad = pencil != nil || touch.timestamp - pencilUp < 0.45 || touch.majorRadius > 45
            fingers[ObjectIdentifier(touch)] = Finger(start: touch.location(in: self), time: touch.timestamp, bad: bad)
            most = max(most, fingers.count)
            if bad { gestureOK = false }
            if settings.fingerDraws && !bad {
                if fingers.count == 1 { begin(touch) } else if drawingTouch != nil { cancelDrawing() }
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            if touch === drawingTouch { move(touch, event) }
            if let finger = fingers[ObjectIdentifier(touch)] {
                let now = touch.location(in: self)
                if hypot(now.x - finger.start.x, now.y - finger.start.y) > 14 { gestureOK = false }
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { end(touch, cancelled: false) }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches { end(touch, cancelled: true) }
    }

    private func end(_ touch: UITouch, cancelled: Bool) {
        if touch === drawingTouch {
            if cancelled && touch.type != .pencil { cancelDrawing() } else { finishDrawing() }
        }
        if touch.type == .pencil {
            pencil = nil
            pencilUp = touch.timestamp
            return
        }
        guard let finger = fingers.removeValue(forKey: ObjectIdentifier(touch)) else { return }
        if cancelled || finger.bad || touch.timestamp - finger.time > 0.4 { gestureOK = false }
        guard fingers.isEmpty, gestureOK else { return }
        if most == 2 {
            delegate?.boardTwoFingerTap()
        } else if most == 1 && !settings.fingerDraws {
            let x = finger.start.x / max(bounds.width, 1)
            if x >= 0.5 { delegate?.boardTurnPage(1) } else if x <= 0.35 { delegate?.boardTurnPage(-1) }
        }
    }
}

/// Finished strokes, kept in one bitmap. A new stroke costs the same on a full page as on an empty one,
/// and erasing repaints only the area of what was erased.
final class InkView: UIView {
    private(set) var image: CGImage?
    private var strokes: [Stroke] = []
    private var page = Page(width: 1, height: 1)
    private var bitmap: CGContext?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        layer.actions = ["contents": NSNull()]
        layer.contentsGravity = .resize
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var pixelsWide: Int { Int((bounds.width * (window?.screen.scale ?? UIScreen.main.scale)).rounded()) }

    /// Shows ink that is already painted.
    func set(_ page: Page, image: CGImage?) {
        self.page = page
        strokes = page.strokes
        bitmap = nil
        publish(image)
    }

    /// Swaps in a sharper picture of the same ink.
    func sharpen(_ image: CGImage?) {
        if bitmap == nil { publish(image) }
    }

    /// Gets the bitmap ready while the Pencil is still going down, so lifting it is free.
    func prepare() {
        guard bounds.width > 1, bitmap?.width != pixelsWide,
              let c = PageRenderer.bitmap(for: page, pixelsWide: pixelsWide) else { return }
        if let ready = image, ready.width == c.width, ready.height == c.height {
            c.saveGState()
            c.concatenate(c.ctm.inverted())
            c.draw(ready, in: CGRect(x: 0, y: 0, width: c.width, height: c.height))
            c.restoreGState()
        } else {
            for stroke in strokes { Drawing.stroke(stroke, in: c) }
        }
        bitmap = c
    }

    func append(_ stroke: Stroke) {
        prepare()
        strokes.append(stroke)
        guard let c = bitmap else { return }
        Drawing.stroke(stroke, in: c)
        publish(c.makeImage())
    }

    func erase(_ gone: [Stroke], leaving kept: [Stroke]) {
        prepare()
        strokes = kept
        guard let c = bitmap else { return }
        var area = CGRect.null
        for stroke in gone { area = area.union(Drawing.bounds(stroke)) }
        // Whole pixels, or a faint edge would stay behind.
        let scale = CGFloat(c.width) / page.width
        let x0 = (area.minX * scale).rounded(.down) / scale, x1 = (area.maxX * scale).rounded(.up) / scale
        let y0 = (area.minY * scale).rounded(.down) / scale, y1 = (area.maxY * scale).rounded(.up) / scale
        area = CGRect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
        c.saveGState()
        c.clip(to: area)
        c.clear(area)
        for stroke in kept where Drawing.bounds(stroke).intersects(area) { Drawing.stroke(stroke, in: c) }
        c.restoreGState()
        publish(c.makeImage())
    }

    private func publish(_ image: CGImage?) {
        self.image = image
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.contents = image
        CATransaction.commit()
    }
}

/// Common ground of the two layers that repaint while the Pencil moves.
class MovingView: UIView {
    var pageWidth: CGFloat = 1
    fileprivate(set) var revision = 0
    fileprivate var scale: CGFloat { bounds.width / max(pageWidth, 1) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    fileprivate static func area<S: Sequence>(_ points: S) -> CGRect where S.Element == InkPoint {
        var area = CGRect.null
        for p in points { area = area.union(CGRect(x: p.x, y: p.y, width: 0.1, height: 0.1)) }
        return area
    }

    /// Repaints only this part of the page.
    fileprivate func refresh(_ area: CGRect, pad: CGFloat) {
        guard !area.isNull else { return }
        setNeedsDisplay(area.insetBy(dx: -pad, dy: -pad).applying(CGAffineTransform(scaleX: scale, y: scale)).integral)
    }
}

/// The stroke being written, and the eraser ring.
final class LiveView: MovingView {
    var eraserWidth: CGFloat = 14
    private(set) var current: Stroke?
    private var predicted: [InkPoint] = []
    private var ring: CGPoint?

    func begin(_ stroke: Stroke) {
        current = stroke
        predicted = []
        revision += 1
        refresh(Self.area(stroke.points), pad: stroke.reach + 3)
    }

    func extend(_ points: [InkPoint], predicted next: [InkPoint]) {
        guard var stroke = current else { return }
        let from = max(0, stroke.points.count - 3)
        // Emptied first, so the array grows in place instead of being copied on every move.
        current = nil
        stroke.points += points
        let area = Self.area(stroke.points[from...]).union(Self.area(predicted)).union(Self.area(next))
        predicted = next
        let pad = stroke.reach * 1.6 + 3
        current = stroke
        revision += 1
        refresh(area, pad: pad)
    }

    func end() {
        guard current != nil else { return }
        current = nil
        predicted = []
        revision += 1
        setNeedsDisplay()
    }

    func moveRing(_ point: CGPoint?) {
        let area = Self.area([ring, point].compactMap { $0 }.map { InkPoint(x: $0.x, y: $0.y, m: 1) })
        ring = point
        refresh(area, pad: eraserWidth + 3)
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        c.scaleBy(x: scale, y: scale)
        if var stroke = current {
            stroke.points += predicted
            Drawing.stroke(stroke, in: c)
        }
        if let at = ring {
            c.setStrokeColor(UIColor(hex: "#646772").cgColor)
            c.setLineWidth(1.5 / scale)
            c.strokeEllipse(in: CGRect(x: at.x - eraserWidth, y: at.y - eraserWidth, width: eraserWidth * 2, height: eraserWidth * 2))
        }
    }
}

/// The pointer. It stays for a while after the Pencil is lifted, then the layer fades; nothing is repainted for that.
final class LaserView: MovingView {
    private(set) var strokes: [Stroke] = []
    private(set) var isDot = false
    private var fadeStart: CFTimeInterval?
    private var link: CADisplayLink?
    private let fade: CFTimeInterval = 0.35

    var strength: CGFloat {
        guard let start = fadeStart else { return 1 }
        return CGFloat(min(max(1 - (CACurrentMediaTime() - start) / fade, 0), 1))
    }

    func begin(_ stroke: Stroke, dot: Bool) {
        stopFading()
        if dot || isDot != dot {
            strokes = []
            setNeedsDisplay()
        }
        isDot = dot
        strokes.append(stroke)
        revision += 1
        refresh(Self.area(stroke.points), pad: stroke.width * 4 + 3)
    }

    func extend(_ points: [InkPoint]) {
        guard let last = strokes.indices.last, let newest = points.last else { return }
        let from = max(0, strokes[last].points.count - 3)
        let old = Self.area(strokes[last].points[from...])
        if isDot { strokes[last].points = [newest] } else { strokes[last].points += points }
        revision += 1
        refresh(old.union(Self.area(points)), pad: strokes[last].width * 4 + 3)
    }

    func end(hold: Double) {
        guard !strokes.isEmpty else { return }
        fadeStart = CACurrentMediaTime() + hold
        if link == nil {
            let new = CADisplayLink(target: self, selector: #selector(step))
            new.add(to: .main, forMode: .common)
            link = new
        }
    }

    func clear() {
        stopFading()
        guard !strokes.isEmpty else { return }
        strokes = []
        revision += 1
        setNeedsDisplay()
    }

    private func setOpacity(_ value: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = Float(value)
        CATransaction.commit()
    }

    private func stopFading() {
        link?.invalidate()
        link = nil
        fadeStart = nil
        setOpacity(1)
    }

    @objc private func step() {
        let now = strength
        if now <= 0 {
            clear()
        } else if now < 1 {
            revision += 1
            setOpacity(now)
        }
    }

    override func draw(_ rect: CGRect) {
        guard let c = UIGraphicsGetCurrentContext() else { return }
        c.scaleBy(x: scale, y: scale)
        for stroke in strokes {
            if isDot { Drawing.dot(stroke, in: c, alpha: 1) } else { Drawing.stroke(stroke, in: c) }
        }
    }
}

/// While the Pencil is down, asks iPadOS 18 for touches later in the frame and pictures on screen sooner.
final class QuickResponse {
    private var stop: (() -> Void)?

    func start(in view: UIView) {
        guard stop == nil else { return }
        if #available(iOS 18.0, *) {
            let link = UIUpdateLink(view: view)
            link.addAction { _, _ in }
            link.requiresContinuousUpdates = true
            link.wantsLowLatencyEventDispatch = true
            link.wantsImmediatePresentation = true
            link.isEnabled = true
            stop = { link.isEnabled = false }
        }
    }

    func end() {
        stop?()
        stop = nil
    }
}
