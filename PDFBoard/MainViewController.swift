import UIKit
import UniformTypeIdentifiers
import AVFoundation
import Photos

final class MainViewController: UIViewController, BoardViewDelegate, UIDocumentPickerDelegate {
    private let board = BoardView()
    private let bar = UIView()
    private let tools = ToolBar()
    private let options = OptionsBar()
    private let recorder = Recorder()
    private var pagesPanel: PagesViewController?

    private var settings = Settings.load()
    private var document = Document(name: "Notebook", pages: [Page(width: 960, height: 720)])
    private lazy var renderer = PageRenderer(folder: Store.shared.folder(document.id))
    private var shownPaper: CGImage?

    private struct Snapshot {
        let pages: [Page]
        let current: Int
    }
    private var undoStack: [Snapshot] = []
    private var redoStack: [Snapshot] = []

    private var isFull = false
    private var isPeeking = false
    private var belowBar: NSLayoutConstraint!
    private var wholeScreen: NSLayoutConstraint!
    private var saveTimer: Timer?
    private var clockTimer: Timer?
    private var insertPicked = false

    // MARK: Setup

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Theme.stage
        board.delegate = self
        board.settings = settings
        board.onResize = { [weak self] in self?.showCurrent() }

        bar.backgroundColor = Theme.bar
        let rows = UIStackView(arrangedSubviews: [tools, options])
        rows.axis = .vertical
        for v in [board, bar, rows] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false }
        view.addSubview(board)
        view.addSubview(bar)
        bar.addSubview(rows)
        let edge = UIView()
        edge.backgroundColor = Theme.line
        edge.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(edge)
        view.tintColor = Theme.ink
        belowBar = board.topAnchor.constraint(equalTo: bar.bottomAnchor)
        wholeScreen = board.topAnchor.constraint(equalTo: view.topAnchor)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            rows.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            rows.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 12),
            rows.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -12),
            rows.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            tools.heightAnchor.constraint(equalToConstant: 56),
            options.heightAnchor.constraint(equalToConstant: 46),
            board.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            board.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            board.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            edge.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            edge.trailingAnchor.constraint(equalTo: bar.trailingAnchor),
            edge.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
            edge.heightAnchor.constraint(equalToConstant: 1),
            belowBar
        ])
        connectBars()
        connectRecorder()
        if let id = Store.shared.all().first?.id, let last = Store.shared.load(id) {
            use(last)
        } else {
            use(document)
            say("Tap the right side with a finger for the next page.")
        }
    }

    private func connectBars() {
        tools.onFiles = { [weak self] in self?.showLibrary() }
        tools.onPages = { [weak self] in self?.togglePages() }
        tools.onStep = { [weak self] step in self?.turn(step) }
        tools.onTool = { [weak self] tool in
            self?.change { $0.tool = tool }
        }
        tools.onUndo = { [weak self] in self?.undoStep() }
        tools.onRedo = { [weak self] in self?.redoStep() }
        tools.onRecord = { [weak self] in self?.toggleRecording() }
        tools.onPause = { [weak self] in self?.togglePause() }
        tools.onSound = { [weak self] in
            guard let self = self, self.recorder.state == .idle else { return }
            self.change { $0.recordAudio.toggle() }
            self.say(self.settings.recordAudio ? "Recording with sound. Hold the button to choose a microphone." : "Recording without sound.")
        }
        tools.onFull = { [weak self] in
            guard let self = self else { return }
            self.setFull(!self.isFull)
        }
        tools.soundMenu = UIMenu(title: "Microphone", children: [UIDeferredMenuElement.uncached { [weak self] done in
            done(self?.microphoneItems() ?? [])
        }])
        tools.moreMenu = UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] done in
            done(self?.moreItems() ?? [])
        }])
        options.onChange = { [weak self] edit in self?.change(edit) }
        refreshBars()
    }

    private func change(_ edit: (inout Settings) -> Void) {
        board.finishDrawing()
        edit(&settings)
        settings.save()
        board.settings = settings
        refreshBars()
    }

    private func refreshBars() {
        options.show(settings)
        tools.show(settings: settings, name: document.name, page: document.current, count: document.pages.count,
                   canUndo: !undoStack.isEmpty, canRedo: !redoStack.isEmpty,
                   recording: recorder.state, elapsed: recorder.elapsed, full: isFull)
    }

    // MARK: Full screen

    override var prefersStatusBarHidden: Bool { isFull }
    override var prefersHomeIndicatorAutoHidden: Bool { isFull }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { isFull ? .all : [] }

    private func setFull(_ on: Bool) {
        if on { closePages() }
        isFull = on
        isPeeking = false
        bar.isHidden = on
        belowBar.isActive = false
        wholeScreen.isActive = false
        (on ? wholeScreen : belowBar)?.isActive = true
        board.isBare = on
        board.margin = on ? 0 : 10
        view.backgroundColor = on ? .black : Theme.stage
        setNeedsStatusBarAppearanceUpdate()
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        refreshBars()
        if on { say("Two-finger tap shows the tools.", seconds: 1.6) }
    }

    private func peek(_ on: Bool) {
        guard isFull else { return }
        isPeeking = on
        bar.isHidden = !on
    }

    // MARK: Document

    private func use(_ next: Document) {
        closePages()
        saveNow()
        document = next
        document.current = min(max(next.current, 0), max(next.pages.count - 1, 0))
        renderer = PageRenderer(folder: Store.shared.folder(next.id))
        undoStack = []
        redoStack = []
        showCurrent()
        saveSoon()
    }

    /// Replaces the page at once if its picture is ready; otherwise the old page stays until it is.
    private func showCurrent() {
        guard board.bounds.width > 1, document.pages.indices.contains(document.current) else { return }
        let page = document.pages[document.current]
        let pixels = board.pixelsWide(for: page)
        if let ready = renderer.cached(page, pixelsWide: pixels) {
            display(page, ready)
        } else {
            if let rough = renderer.anyCached(page) { display(page, rough) }
            renderer.load(page, pixelsWide: pixels) { [weak self] picture in
                guard let self = self, self.document.pages.indices.contains(self.document.current) else { return }
                let now = self.document.pages[self.document.current]
                if now.id == page.id { self.display(now, picture) }
            }
        }
        let near = [0, 1, -1, 2, 3].map { document.current + $0 }.filter { document.pages.indices.contains($0) }
        renderer.prepare(near.map { index in
            let p = document.pages[index]
            return (page: p, pixelsWide: board.pixelsWide(for: p))
        })
        pagesPanel?.select(document.current)
        refreshBars()
    }

    private func display(_ page: Page, _ picture: PagePicture) {
        if let old = board.page, old.id != page.id { renderer.keepInk(board.ink.image, for: old) }
        shownPaper = picture.paper
        board.show(page, picture)
    }

    private func go(_ index: Int) {
        guard document.pages.indices.contains(index), index != document.current else { return }
        board.finishDrawing()
        document.current = index
        showCurrent()
        saveSoon()
    }

    private func turn(_ step: Int) { go(document.current + step) }

    private func remember() {
        undoStack.append(Snapshot(pages: document.pages, current: document.current))
        if undoStack.count > 100 { undoStack.removeFirst() }
        redoStack = []
    }

    private func restore(_ snapshot: Snapshot) {
        document.pages = snapshot.pages
        document.current = min(snapshot.current, snapshot.pages.count - 1)
        showCurrent()
        pagesPanel?.reload(document, renderer)
        saveSoon()
    }

    private func undoStep() {
        board.finishDrawing()
        guard let last = undoStack.popLast() else { return }
        redoStack.append(Snapshot(pages: document.pages, current: document.current))
        restore(last)
    }

    private func redoStep() {
        board.finishDrawing()
        guard let next = redoStack.popLast() else { return }
        undoStack.append(Snapshot(pages: document.pages, current: document.current))
        restore(next)
    }

    private func saveSoon() {
        saveTimer?.invalidate()
        saveTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in self?.saveNow() }
    }

    private func saveNow(wait: Bool = false) {
        guard saveTimer != nil else { return }
        saveTimer?.invalidate()
        saveTimer = nil
        document.modified = Date()
        Store.shared.save(document, wait: wait)
    }

    func enterBackground() {
        board.finishDrawing()
        recorder.stop()
        saveNow(wait: true)
    }

    // MARK: Board

    func boardTurnPage(_ step: Int) {
        if isPeeking { peek(false) } else { turn(step) }
    }

    func boardTwoFingerTap() { peek(!isPeeking) }

    func boardPencilDown() {
        if isPeeking { peek(false) }
    }

    func boardFinished(_ stroke: Stroke) {
        editStrokes { $0.append(stroke) }
    }

    func boardErased(to strokes: [Stroke]) {
        editStrokes { $0 = strokes }
    }

    private func editStrokes(_ edit: (inout [Stroke]) -> Void) {
        guard let id = board.page?.id, let index = document.pages.firstIndex(where: { $0.id == id }) else { return }
        remember()
        edit(&document.pages[index].strokes)
        board.adopt(document.pages[index])
        refreshBars()
        saveSoon()
    }

    // MARK: Files

    func open(_ url: URL) {
        loadViewIfNeeded()
        importPDF(url, insert: false)
    }

    private func pickPDF(insert: Bool) {
        insertPicked = insert
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.pdf], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        if let url = urls.first { importPDF(url, insert: insertPicked) }
    }

    private func importPDF(_ url: URL, insert: Bool) {
        do {
            if insert {
                let added = try Store.shared.importPDF(url, into: document.id)
                editPages { pages, current in
                    pages.insert(contentsOf: added, at: current + 1)
                    current += 1
                }
            } else {
                let id = UUID().uuidString
                let pages = try Store.shared.importPDF(url, into: id)
                let name = url.deletingPathExtension().lastPathComponent
                use(Document(id: id, name: name, pages: pages))
            }
        } catch {
            alert("Could not open the PDF", error.localizedDescription)
        }
    }

    private func showLibrary() {
        saveNow(wait: true)
        let library = LibraryViewController(current: document.id)
        library.onOpenPDF = { [weak self] in self?.pickPDF(insert: false) }
        library.onNew = { [weak self] size in
            self?.use(Document(name: "Notebook " + LibraryViewController.stamp(Date()),
                               pages: [Page(width: size.width, height: size.height)]))
        }
        library.onPick = { [weak self] id in
            if let document = Store.shared.load(id) { self?.use(document) }
        }
        let nav = UINavigationController(rootViewController: library)
        nav.modalPresentationStyle = .formSheet
        present(nav, animated: true)
    }

    private func exportPDF() {
        board.finishDrawing()
        say("Making the PDF…")
        renderer.export(document) { [weak self] result in
            switch result {
            case .success(let url): self?.share(url)
            case .failure(let error): self?.alert("Export failed", error.localizedDescription)
            }
        }
    }

    private func share(_ url: URL) {
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        present(sheet, animated: true)
    }

    // MARK: Pages

    private func editPages(_ edit: (inout [Page], inout Int) -> Void) {
        board.finishDrawing()
        remember()
        var pages = document.pages, current = document.current
        edit(&pages, &current)
        document.pages = pages
        document.current = min(max(current, 0), pages.count - 1)
        showCurrent()
        pagesPanel?.reload(document, renderer)
        saveSoon()
    }

    private func togglePages() {
        if pagesPanel != nil {
            closePages()
            return
        }
        let panel = PagesViewController()
        panel.onPick = { [weak self] index in self?.go(index) }
        panel.onClose = { [weak self] in self?.closePages() }
        panel.onInsertPDF = { [weak self] in self?.pickPDF(insert: true) }
        panel.onAdd = { [weak self] paper in
            self?.editPages { pages, current in
                let like = pages[current]
                pages.insert(Page(width: like.width, height: like.height, paper: paper), at: current + 1)
                current += 1
            }
        }
        panel.onDuplicate = { [weak self] in
            self?.editPages { pages, current in
                var copy = pages[current]
                copy.id = UUID().uuidString
                pages.insert(copy, at: current + 1)
                current += 1
            }
        }
        panel.onMove = { [weak self] step in
            guard let self = self, self.document.pages.indices.contains(self.document.current + step) else { return }
            self.editPages { pages, current in
                pages.swapAt(current, current + step)
                current += step
            }
        }
        panel.onDelete = { [weak self] in
            self?.editPages { pages, current in
                let old = pages.remove(at: current)
                if pages.isEmpty { pages.append(Page(width: old.width, height: old.height)) }
            }
            self?.say("Page deleted. Undo brings it back.")
        }
        addChild(panel)
        panel.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(panel.view)
        NSLayoutConstraint.activate([
            panel.view.topAnchor.constraint(equalTo: bar.bottomAnchor),
            panel.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            panel.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            panel.view.widthAnchor.constraint(equalToConstant: 300)
        ])
        panel.didMove(toParent: self)
        pagesPanel = panel
        panel.reload(document, renderer)
    }

    private func closePages() {
        pagesPanel?.willMove(toParent: nil)
        pagesPanel?.view.removeFromSuperview()
        pagesPanel?.removeFromParent()
        pagesPanel = nil
    }

    // MARK: Menus

    private func moreItems() -> [UIMenuElement] {
        let export = UIAction(title: "Export PDF with ink", image: UIImage(systemName: "square.and.arrow.up")) { [weak self] _ in
            self?.exportPDF()
        }
        let finger = UIAction(title: "Draw with finger", image: UIImage(systemName: "hand.draw"),
                              state: settings.fingerDraws ? .on : .off) { [weak self] _ in
            self?.change { $0.fingerDraws.toggle() }
        }
        let clear = UIAction(title: "Clear ink on this page", image: UIImage(systemName: "trash"), attributes: .destructive) { [weak self] _ in
            guard let self = self, self.board.page?.strokes.isEmpty == false else { return }
            self.board.finishDrawing()
            self.editPages { pages, current in pages[current].strokes = [] }
        }
        return [export, finger, clear]
    }

    private func microphoneItems() -> [UIMenuElement] {
        guard recorder.state == .idle else { return [] }
        try? Recorder.prepareAudioSession()
        let off = UIAction(title: "No sound", state: settings.recordAudio ? .off : .on) { [weak self] _ in
            self?.change { $0.recordAudio = false }
        }
        let ports = Recorder.microphones
        let chosen = ports.contains { $0.uid == settings.microphone } ? settings.microphone : nil
        let auto = UIAction(title: "Automatic", state: settings.recordAudio && chosen == nil ? .on : .off) { [weak self] _ in
            self?.change { $0.recordAudio = true; $0.microphone = nil }
        }
        let list = ports.map { port in
            UIAction(title: port.portName, state: settings.recordAudio && chosen == port.uid ? .on : .off) { [weak self] _ in
                self?.change { $0.recordAudio = true; $0.microphone = port.uid }
            }
        }
        return [off, auto] + list
    }

    // MARK: Recording

    private func connectRecorder() {
        recorder.source = { [weak self] in
            guard let self = self, let page = self.board.page else { return nil }
            let board = self.board
            let paper = self.shownPaper.map { String(ObjectIdentifier($0).hashValue) } ?? "none"
            let key = [page.id, page.inkID, paper, String(board.live.revision), String(board.laser.revision)].joined(separator: "|")
            return Recorder.Source(page: page, paper: self.shownPaper, current: board.live.current, laser: board.laser.strokes,
                                   laserIsDot: board.laser.isDot, laserStrength: board.laser.strength, key: key)
        }
        recorder.onFinish = { [weak self] result in
            guard let self = self else { return }
            self.clockTimer?.invalidate()
            self.clockTimer = nil
            self.refreshBars()
            switch result {
            case .success(let url): self.offer(url)
            case .failure(let error): self.alert("Recording failed", error.localizedDescription)
            }
        }
    }

    private func toggleRecording() {
        if recorder.state != .idle {
            board.finishDrawing()
            recorder.stop()
            refreshBars()
            return
        }
        guard settings.recordAudio else {
            startRecording(audio: false)
            return
        }
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] allowed in
            DispatchQueue.main.async {
                if allowed {
                    self?.startRecording(audio: true)
                } else {
                    self?.alert("Microphone is off", "Allow it in Settings > PDF Board, or turn sound off with the microphone button.")
                }
            }
        }
    }

    private func startRecording(audio: Bool) {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let url = Store.shared.recordings.appendingPathComponent("Lesson " + format.string(from: Date()) + ".mp4")
        do {
            try recorder.start(url: url, audio: audio, microphone: settings.microphone)
            clockTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.refreshClock() }
            refreshBars()
            say(audio ? "Recording. Microphone: " + (recorder.micName ?? "default") : "Recording without sound.")
        } catch {
            alert("Recording could not start", error.localizedDescription)
        }
    }

    private func refreshClock() {
        tools.show(recording: recorder.state, elapsed: recorder.elapsed)
    }

    private func togglePause() {
        if recorder.state == .recording { recorder.pause() } else { recorder.resume() }
        refreshClock()
    }

    private func offer(_ url: URL) {
        let box = UIAlertController(title: "Recording saved",
                                    message: "It is in the Files app: On My iPad > PDF Board > Recordings.", preferredStyle: .alert)
        box.addAction(UIAlertAction(title: "Save to Photos", style: .default) { [weak self] _ in self?.saveToPhotos(url) })
        box.addAction(UIAlertAction(title: "Share…", style: .default) { [weak self] _ in self?.share(url) })
        box.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in try? FileManager.default.removeItem(at: url) })
        box.addAction(UIAlertAction(title: "Done", style: .cancel))
        show(box)
    }

    private func saveToPhotos(_ url: URL) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { self?.alert("Photos is off", "Allow it in Settings > PDF Board. The video is still in Files.") }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                _ = PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: url)
            }, completionHandler: { done, error in
                DispatchQueue.main.async {
                    if done { self?.say("Saved to Photos.") } else { self?.alert("Could not save to Photos", error?.localizedDescription ?? "") }
                }
            })
        }
    }

    #if DEBUG
    // MARK: Self test

    @MainActor
    func runSelfTest() async {
        let test = SelfTest()
        let ink = (0..<500).map { MainViewController.sampleStroke($0, points: 50) }
        var pages = (0..<8).map { _ in Page(width: 960, height: 720) }
        for i in pages.indices { pages[i].strokes = ink }
        use(Document(name: "Self test", pages: pages))
        await SelfTest.wait(4)

        var times: [TimeInterval] = []
        for i in 1..<8 {
            times.append(SelfTest.measure { turn(1); CATransaction.flush() })
            test.note("page " + String(i + 1) + (board.page?.id == document.pages[document.current].id ? " shown at once" : " NOT READY"))
            await SelfTest.wait(1.5)
        }
        test.note("turn, 500 strokes on every page", times)

        for (name, tool, neon) in [("pen", Tool.pen, false), ("neon pen", .pen, true), ("highlighter", .highlighter, false)] {
            var moves: [TimeInterval] = []
            let whole = SelfTest.measure {
                board.testStroke(MainViewController.sampleStroke(3, points: 400, tool: tool, neon: neon)) { moves.append($0) }
            }
            test.note(name + ", one move", moves)
            test.note(name + ", 400 moves and lift", [whole])
            await SelfTest.wait(0.3)
        }
        times = []
        for i in 0..<20 { times.append(SelfTest.measure { board.testErase(CGPoint(x: 100 + i * 30, y: 300)) }) }
        test.note("erase", times)

        let before = document.pages[document.current]
        Store.shared.save(document, wait: true)
        if let again = Store.shared.load(document.id) {
            test.note("saved and loaded: " + String(again.pages[document.current] == before))
        }

        let url = Store.shared.recordings.appendingPathComponent("selftest.mp4")
        try? FileManager.default.removeItem(at: url)
        let normal = recorder.onFinish
        do {
            try recorder.start(url: url, audio: false, microphone: nil)
            for i in 0..<4 {
                await SelfTest.wait(0.5)
                board.testStroke(MainViewController.sampleStroke(40 + i, points: 60))
            }
            turn(-1)
            await SelfTest.wait(0.5)
            recorder.pause()
            await SelfTest.wait(1)
            recorder.resume()
            await SelfTest.wait(0.5)
            let result: Result<URL, Error> = await withCheckedContinuation { next in
                recorder.onFinish = { next.resume(returning: $0) }
                recorder.stop()
            }
            _ = try result.get()
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.loadTracks(withMediaType: .video)
            let length = try await asset.load(.duration)
            let size = try await tracks[0].load(.naturalSize)
            test.note(String(format: "video: %.2f s without the pause (about 3 expected), %.0f x %.0f", length.seconds, size.width, size.height))
        } catch {
            test.note("VIDEO FAILED: " + error.localizedDescription)
        }
        recorder.onFinish = normal

        let exported: Result<URL, Error> = await withCheckedContinuation { next in
            renderer.export(document) { next.resume(returning: $0) }
        }
        if case .success(let file) = exported {
            let copy = Store.shared.recordings.appendingPathComponent("selftest.pdf")
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.copyItem(at: file, to: copy)
            test.note("PDF pages: " + String(CGPDFDocument(file as CFURL)?.numberOfPages ?? 0))
        } else {
            test.note("PDF FAILED")
        }
        test.finish()
    }

    /// A page worth looking at, for screenshots.
    func showSample(landscape: Bool, full: Bool) {
        if landscape { view.window?.windowScene?.requestGeometryUpdate(.iOS(interfaceOrientations: .landscapeRight)) }
        if full { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.setFull(true) } }
        settings.tool = full ? .pen : .laser
        change { _ in }
        var page = Page(width: 960, height: 640, paper: .grid)
        page.strokes = [
            Stroke(tool: .highlighter, color: "#FFD400", width: 26, neon: false, points: [InkPoint(x: 120, y: 130, m: 1), InkPoint(x: 520, y: 130, m: 1)]),
            Stroke(tool: .pen, color: "#17181C", width: 4, neon: false, points: (0..<160).map { i -> InkPoint in
                let t = CGFloat(i) / 159
                return InkPoint(x: 120 + t * 640, y: 470 - 220 * (t * t * t * 2 - t), m: 1)
            }),
            Stroke(tool: .pen, color: "#FF1744", width: 4, neon: true, points: (0..<80).map { i -> InkPoint in
                let a = CGFloat(i) / 79 * 2 * .pi
                return InkPoint(x: 580 + cos(a) * 46, y: 470 + sin(a) * 40, m: 1)
            })
        ]
        use(Document(name: "Intermediate value theorem", pages: [page, Page(width: 960, height: 640), Page(width: 960, height: 640, paper: .lines)]))
    }
    #endif

    // MARK: Messages

    private func show(_ controller: UIViewController) {
        if let open = presentedViewController {
            open.dismiss(animated: false) { self.present(controller, animated: true) }
        } else {
            present(controller, animated: true)
        }
    }

    private func alert(_ title: String, _ message: String) {
        let box = UIAlertController(title: title, message: message, preferredStyle: .alert)
        box.addAction(UIAlertAction(title: "OK", style: .default))
        show(box)
    }

    private weak var toast: UIView?

    private func say(_ text: String, seconds: TimeInterval = 3) {
        toast?.removeFromSuperview()
        let label = UILabel()
        label.text = text
        label.textColor = .white
        label.font = Theme.font(15)
        label.numberOfLines = 0
        label.textAlignment = .center
        let box = UIView()
        box.backgroundColor = UIColor(hex: "#17181C")
        box.layer.cornerRadius = 21
        box.isUserInteractionEnabled = false
        box.addSubview(label)
        view.addSubview(box)
        for v in [label, box] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            label.topAnchor.constraint(equalTo: box.topAnchor, constant: 10),
            label.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -10),
            label.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 18),
            label.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -18),
            box.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            box.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            box.widthAnchor.constraint(lessThanOrEqualToConstant: 560)
        ])
        toast = box
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak box] in box?.removeFromSuperview() }
    }

    // MARK: Keyboard and presentation clickers

    override var canBecomeFirstResponder: Bool { true }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        becomeFirstResponder()
    }

    override var keyCommands: [UIKeyCommand]? {
        let list = [
            UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(keyNext)),
            UIKeyCommand(input: UIKeyCommand.inputPageDown, modifierFlags: [], action: #selector(keyNext)),
            UIKeyCommand(input: " ", modifierFlags: [], action: #selector(keyNext)),
            UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(keyPrevious)),
            UIKeyCommand(input: UIKeyCommand.inputPageUp, modifierFlags: [], action: #selector(keyPrevious)),
            UIKeyCommand(input: UIKeyCommand.inputEscape, modifierFlags: [], action: #selector(keyEscape)),
            UIKeyCommand(input: "z", modifierFlags: .command, action: #selector(keyUndo)),
            UIKeyCommand(input: "z", modifierFlags: [.command, .shift], action: #selector(keyRedo))
        ]
        for command in list { command.wantsPriorityOverSystemBehavior = true }
        return list
    }

    @objc private func keyNext() { turn(1) }
    @objc private func keyPrevious() { turn(-1) }
    @objc private func keyEscape() { if isFull { setFull(false) } }
    @objc private func keyUndo() { undoStep() }
    @objc private func keyRedo() { redoStep() }
}
