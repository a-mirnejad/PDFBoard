import Photos
import UIKit
import WebKit

/// Shows the web app that is inside the app, and gives it what a page cannot do alone:
/// saving to Photos, a hidden status bar, PDFs from other apps and the Pencil's double tap.
final class BoardController: UIViewController {
    private static let scheme = "pdfboard"
    private static let home = URL(string: "pdfboard://app/")!

    private var web: WKWebView!
    private var full = false
    private var loaded = false
    private var waiting: URL?
    private var incoming: [String: URL] = [:]
    private var saving: [String: Save] = [:]

    private struct Save {
        let file: URL
        let type: String
        let handle: FileHandle
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        try? FileManager.default.removeItem(at: Self.savingFolder)

        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(self, forURLScheme: Self.scheme)
        configuration.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "board")
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = []
        configuration.preferences.isTextInteractionEnabled = false

        web = WKWebView(frame: view.bounds, configuration: configuration)
        web.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsLinkPreview = false
        web.scrollView.isScrollEnabled = false
        web.scrollView.contentInsetAdjustmentBehavior = .never
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) { // no glass blur over the edges of the page
            for edge in [web.scrollView.topEdgeEffect, web.scrollView.bottomEdgeEffect, web.scrollView.leftEdgeEffect, web.scrollView.rightEdgeEffect] { edge.isHidden = true }
        }
        #endif
        web.isOpaque = false
        web.backgroundColor = .clear
        view.backgroundColor = UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.045, alpha: 1) : UIColor(white: 0.88, alpha: 1) }
        view.addSubview(web)

        let pencil = UIPencilInteraction()
        pencil.delegate = self
        web.addInteraction(pencil)
        web.load(URLRequest(url: Self.home))
    }

    override var prefersStatusBarHidden: Bool { full }
    override var prefersHomeIndicatorAutoHidden: Bool { full }
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { full ? .bottom : [] }

    // MARK: A PDF from another app

    func open(_ url: URL) {
        guard loaded else { waiting = url; return }
        let id = UUID().uuidString
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(id + ".pdf")
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        do { try FileManager.default.copyItem(at: url, to: copy) } catch { return }
        for old in incoming.values { try? FileManager.default.removeItem(at: old) }
        incoming = [id: copy]
        // As JSON, so that no file name can become code.
        guard let words = try? JSONSerialization.data(withJSONObject: [url.lastPathComponent, "incoming/" + id]), let text = String(data: words, encoding: .utf8) else { return }
        web.evaluateJavaScript("window.boardOpen(..." + text + "); 0", completionHandler: nil)
    }

    // MARK: Saving

    private static var savingFolder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("saving", isDirectory: true) }

    private func begin(name: String, type: String) throws -> String {
        let id = UUID().uuidString
        let folder = Self.savingFolder.appendingPathComponent(id, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(name.replacingOccurrences(of: "/", with: "-"))
        FileManager.default.createFile(atPath: file.path, contents: nil)
        saving[id] = Save(file: file, type: type, handle: try FileHandle(forWritingTo: file))
        return id
    }

    private func finish(_ save: Save, reply: @escaping (Any?, String?) -> Void) {
        try? save.handle.close()
        let done: (Bool, String) -> Void = { ok, note in
            try? FileManager.default.removeItem(at: save.file.deletingLastPathComponent())
            reply(["ok": ok, "note": note], nil)
        }
        guard save.type.hasPrefix("video/") else { share(save.file, done); return }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                DispatchQueue.main.async { self.share(save.file, done) } // Photos was refused: offer Files and the rest
                return
            }
            PHPhotoLibrary.shared().performChanges({
                PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: save.file, options: nil)
            }, completionHandler: { ok, error in
                DispatchQueue.main.async { done(ok, ok ? "" : "Not saved. " + (error?.localizedDescription ?? "")) }
            })
        }
    }

    private func share(_ file: URL, _ done: @escaping (Bool, String) -> Void) {
        let sheet = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        sheet.popoverPresentationController?.sourceView = view
        sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
        sheet.popoverPresentationController?.permittedArrowDirections = []
        sheet.completionWithItemsHandler = { _, completed, _, _ in done(completed, completed ? "" : "Save cancelled.") }
        present(sheet, animated: true)
    }
}

// MARK: - Services for the page

extension BoardController: WKScriptMessageHandlerWithReply {
    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler reply: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.securityOrigin.protocol == Self.scheme, let body = message.body as? [String: Any], let op = body["op"] as? String else {
            reply(nil, "refused")
            return
        }
        switch op {
        case "begin":
            do { reply(["id": try begin(name: body["name"] as? String ?? "File", type: body["type"] as? String ?? "")], nil) }
            catch { reply(nil, "Is there enough free space?") }
        case "part":
            guard let id = body["id"] as? String, let save = saving[id], let text = body["data"] as? String, let data = Data(base64Encoded: text) else {
                reply(nil, "unknown file")
                return
            }
            do { try save.handle.write(contentsOf: data); reply(true, nil) } catch { reply(nil, "Is there enough free space?") }
        case "end":
            guard let id = body["id"] as? String, let save = saving.removeValue(forKey: id) else { reply(nil, "unknown file"); return }
            finish(save, reply: reply)
        case "full":
            full = body["on"] as? Bool ?? false
            setNeedsStatusBarAppearanceUpdate()
            setNeedsUpdateOfHomeIndicatorAutoHidden()
            setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
            reply(true, nil)
        case "awake":
            UIApplication.shared.isIdleTimerDisabled = body["on"] as? Bool ?? false
            reply(true, nil)
        #if DEBUG
        case "log": // the simulator test reads what the page reports
            let file = URL(fileURLWithPath: "/tmp/ipad/app.log"), line = Data(((body["text"] as? String ?? "") + "\n").utf8)
            if let log = try? FileHandle(forWritingTo: file) { log.seekToEndOfFile(); log.write(line); try? log.close() } else { try? line.write(to: file) }
            reply(true, nil)
        #endif
        default:
            reply(nil, nil)
        }
    }
}

// MARK: - The page's files

extension BoardController: WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return }
        let path = url.path.isEmpty || url.path == "/" ? "index.html" : String(url.path.dropFirst())
        let file = path.hasPrefix("incoming/") ? incoming[String(path.dropFirst(9))]
            : path.contains("..") ? nil : Bundle.main.resourceURL?.appendingPathComponent("web/" + path)
        let data = file.flatMap { try? Data(contentsOf: $0, options: .mappedIfSafe) }
        let types = ["html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8", "json": "application/json", "png": "image/png",
                     "ico": "image/x-icon", "woff2": "font/woff2", "pdf": "application/pdf"]
        let head = ["Content-Type": types[file?.pathExtension ?? ""] ?? "application/octet-stream", "Content-Length": String(data?.count ?? 0), "Cache-Control": "no-store"]
        task.didReceive(HTTPURLResponse(url: url, statusCode: data == nil ? 404 : 200, httpVersion: "HTTP/1.1", headerFields: head)!)
        task.didReceive(data ?? Data())
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

// MARK: - Web view

extension BoardController: WKNavigationDelegate, WKUIDelegate {
    /// Nothing but the app's own page is ever shown here.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.request.url?.scheme == Self.scheme ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        if let url = waiting { waiting = nil; open(url) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-report") { report() }
        #endif
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loaded = false
        full = false
        setNeedsStatusBarAppearanceUpdate()
        webView.load(URLRequest(url: Self.home)) // the document itself is safe in storage
    }

    /// iPadOS asks for the microphone once; the page does not ask again.
    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo,
                 type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        decisionHandler(origin.protocol == Self.scheme && type == .microphone ? .grant : .deny)
    }
}

// MARK: - Apple Pencil

extension BoardController: UIPencilInteractionDelegate {
    func pencilInteractionDidTap(_ interaction: UIPencilInteraction) {
        guard UIPencilInteraction.preferredTapAction != .ignore else { return }
        web.evaluateJavaScript("window.boardPencil()", completionHandler: nil)
    }
}

#if DEBUG
extension BoardController {
    private func report() {
        let words = ProcessInfo.processInfo.arguments
        if let i = words.firstIndex(of: "-open"), i + 1 < words.count { open(URL(fileURLWithPath: words[i + 1])) }
        web.evaluateJavaScript("""
        {let was='';const log=t=>webkit.messageHandlers.board.postMessage({op:'log',text:t});addEventListener('error',e=>log('ERROR '+e.message));
        setInterval(()=>{let s='';try{s=JSON.stringify(__t.s)+' toast:'+(document.getElementById('toast').hidden?'':document.getElementById('toast').textContent)+' clip:'+(__t.clip?__t.clip.b.size+' '+__t.clip.b.type:'')+' class:'+document.body.className+' size:'+innerWidth+'x'+innerHeight+' secure:'+isSecureContext+' mic:'+!!navigator.mediaDevices}catch(e){s='X '+e}if(s!==was){was=s;log(s)}},300)}
        0
        """, completionHandler: nil)
    }
}
#endif
