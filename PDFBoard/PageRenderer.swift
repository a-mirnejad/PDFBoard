import UIKit

/// What the screen shows for one page: the paper or PDF, and the finished ink over it.
struct PagePicture {
    let paper: CGImage
    var ink: CGImage?
    var inkID: String
    let pixels: Int
}

/// Turns pages into bitmaps. Neighbouring pages are drawn ahead of time, with their ink,
/// so changing the page only swaps images that are already in memory.
final class PageRenderer {
    /// A queue with its own open files, as one CGPDFDocument must not draw on two threads.
    private final class Worker {
        let queue: DispatchQueue
        private let folder: URL
        private var open: [String: CGPDFDocument] = [:]

        init(_ name: String, _ quality: DispatchQoS, _ folder: URL) {
            queue = DispatchQueue(label: name, qos: quality)
            self.folder = folder
        }

        func pdf(_ page: Page) -> CGPDFDocument? {
            guard let name = page.source else { return nil }
            if let ready = open[name] { return ready }
            guard let file = CGPDFDocument(folder.appendingPathComponent(name) as CFURL) else { return nil }
            if !file.isUnlocked { _ = file.unlockWithUserPassword("") }
            open[name] = file
            return file
        }
    }

    private let screen: Worker
    /// Thumbnails and export never hold up the next page.
    private let slow: Worker
    /// Only touched on the main thread.
    private var cache: [String: PagePicture] = [:]
    private var pending: Set<String> = []
    private let lock = NSLock()
    private var wantedPages: Set<String> = []
    private var wanted: Set<String> {
        get { lock.lock(); defer { lock.unlock() }; return wantedPages }
        set { lock.lock(); wantedPages = newValue; lock.unlock() }
    }

    init(folder: URL) {
        screen = Worker("pdfboard.render", .userInteractive, folder)
        slow = Worker("pdfboard.slow", .utility, folder)
    }

    /// Size of a PDF page as it is shown: crop box, turned by the page's own rotation.
    static func displaySize(of page: CGPDFPage) -> CGSize {
        let box = page.getBoxRect(.cropBox)
        let turned = abs(page.rotationAngle) % 180 == 90
        return turned ? CGSize(width: box.height, height: box.width) : box.size
    }

    /// Maps PDF space to the top-left based space used everywhere else in the app.
    static func transform(for page: CGPDFPage) -> CGAffineTransform {
        let box = page.getBoxRect(.cropBox)
        let toOrigin = CGAffineTransform(translationX: -box.minX, y: -box.minY)
        let w = box.width, h = box.height
        let turn: CGAffineTransform
        switch ((Int(page.rotationAngle) % 360) + 360) % 360 {
        case 90: turn = CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        case 180: turn = CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: w, ty: 0)
        case 270: turn = CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: h, ty: w)
        default: turn = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: h)
        }
        return toOrigin.concatenating(turn)
    }

    /// Draws paper or PDF content into a top-left based context in page units.
    static func draw(_ page: Page, pdf: CGPDFDocument?, in c: CGContext) {
        guard page.source != nil else {
            Drawing.paper(page, in: c)
            return
        }
        let bounds = CGRect(origin: .zero, size: page.size)
        c.setFillColor(UIColor.white.cgColor)
        c.fill(bounds)
        guard let content = pdf?.page(at: page.index + 1) else { return }
        c.saveGState()
        c.clip(to: bounds)
        c.concatenate(transform(for: content))
        c.interpolationQuality = .high
        c.drawPDFPage(content)
        c.restoreGState()
    }

    /// A bitmap context, top-left based and scaled to page units.
    static func bitmap(for page: Page, pixelsWide: Int) -> CGContext? {
        let scale = CGFloat(pixelsWide) / page.width
        let high = max(1, Int((page.height * scale).rounded()))
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let c = CGContext(data: nil, width: pixelsWide, height: high, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info) else { return nil }
        c.translateBy(x: 0, y: CGFloat(high))
        c.scaleBy(x: scale, y: -CGFloat(high) / page.height)
        return c
    }

    func cached(_ page: Page, pixelsWide: Int) -> PagePicture? {
        guard let entry = cache[page.id], entry.pixels == pixelsWide, entry.inkID == page.inkID else { return nil }
        return entry
    }

    /// The best picture available now, even one drawn for another size.
    func anyCached(_ page: Page) -> PagePicture? {
        guard let entry = cache[page.id], entry.inkID == page.inkID else { return nil }
        return entry
    }

    /// Takes the ink the screen has already painted, so coming back to a page costs nothing.
    func keepInk(_ ink: CGImage?, for page: Page) {
        cache[page.id]?.ink = ink
        cache[page.id]?.inkID = page.inkID
    }

    static func inkImage(_ page: Page, pixelsWide: Int) -> CGImage? {
        guard !page.strokes.isEmpty, let c = bitmap(for: page, pixelsWide: pixelsWide) else { return nil }
        for stroke in page.strokes { Drawing.stroke(stroke, in: c) }
        return c.makeImage()
    }

    /// Renders off the main thread and calls back on it. `done` is called at once when the picture is ready.
    func load(_ page: Page, pixelsWide: Int, done: ((PagePicture) -> Void)? = nil) {
        if let ready = cached(page, pixelsWide: pixelsWide) {
            done?(ready)
            return
        }
        let key = page.id + "@" + String(pixelsWide) + "@" + page.inkID
        if done == nil && pending.contains(key) { return }
        pending.insert(key)
        // Only the ink changed: keep the paper.
        let paper = cache[page.id].flatMap { $0.pixels == pixelsWide ? $0.paper : nil }
        screen.queue.async { [weak self] in
            guard let self = self else { return }
            var picture: PagePicture?
            // Pages passed over by fast tapping are not worth drawing any more.
            if done != nil || self.wanted.contains(page.id) {
                autoreleasepool {
                    var image = paper
                    if image == nil, let c = PageRenderer.bitmap(for: page, pixelsWide: pixelsWide) {
                        PageRenderer.draw(page, pdf: self.screen.pdf(page), in: c)
                        image = c.makeImage()
                    }
                    if let ready = image {
                        picture = PagePicture(paper: ready, ink: PageRenderer.inkImage(page, pixelsWide: pixelsWide),
                                              inkID: page.inkID, pixels: pixelsWide)
                    }
                }
            }
            let result = picture
            DispatchQueue.main.async {
                self.pending.remove(key)
                guard let made = result else { return }
                if self.wanted.contains(page.id) { self.cache[page.id] = made }
                done?(made)
            }
        }
    }

    /// Keeps only these pages in memory and prepares the missing ones, in this order.
    func prepare(_ pages: [(page: Page, pixelsWide: Int)]) {
        let keep = Set(pages.map { $0.page.id })
        wanted = keep
        cache = cache.filter { keep.contains($0.key) }
        for item in pages { load(item.page, pixelsWide: item.pixelsWide) }
    }

    /// Small picture with ink, for the page list.
    func thumbnail(_ page: Page, pixelsWide: Int, done: @escaping (UIImage) -> Void) {
        slow.queue.async { [weak self] in
            guard let self = self, let c = PageRenderer.bitmap(for: page, pixelsWide: pixelsWide) else { return }
            PageRenderer.draw(page, pdf: self.slow.pdf(page), in: c)
            for stroke in page.strokes { Drawing.stroke(stroke, in: c) }
            guard let image = c.makeImage() else { return }
            DispatchQueue.main.async { done(UIImage(cgImage: image)) }
        }
    }

    /// Writes all pages with their ink as vectors into a new PDF.
    func export(_ document: Document, done: @escaping (Result<URL, Error>) -> Void) {
        slow.queue.async { [weak self] in
            guard let self = self else { return }
            let safe = document.name.components(separatedBy: CharacterSet(charactersIn: "/\\:")).joined(separator: "-")
            let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe + ".pdf")
            let first = document.pages.first?.size ?? CGSize(width: 595, height: 842)
            let writer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: first))
            do {
                try writer.writePDF(to: url) { context in
                    for page in document.pages {
                        autoreleasepool {
                            context.beginPage(withBounds: CGRect(origin: .zero, size: page.size), pageInfo: [:])
                            let c = context.cgContext
                            PageRenderer.draw(page, pdf: self.slow.pdf(page), in: c)
                            for stroke in page.strokes { Drawing.stroke(stroke, in: c) }
                        }
                    }
                }
                DispatchQueue.main.async { done(.success(url)) }
            } catch {
                DispatchQueue.main.async { done(.failure(error)) }
            }
        }
    }
}
