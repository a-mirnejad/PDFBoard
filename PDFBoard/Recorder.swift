import UIKit
import AVFoundation

/// Records the page itself, not the screen: every frame is composed from the page image, the ink and the pointer.
/// Margins, toolbar and notifications can never appear in the video.
final class Recorder: NSObject {
    enum State { case idle, recording, paused }

    /// One moment of the screen. These are values that share memory with the originals, so taking one is cheap.
    struct Source {
        var page: Page
        var paper: CGImage?
        var current: Stroke?
        var laser: [Stroke]
        var laserIsDot: Bool
        var laserStrength: CGFloat
        /// Changes whenever something visible changes.
        var key: String
    }

    private(set) var state: State = .idle
    private(set) var micName: String?
    var source: (() -> Source?)?
    /// Called on the main thread when recording stops for any reason.
    var onFinish: ((Result<URL, Error>) -> Void)?

    private let queue = DispatchQueue(label: "pdfboard.recorder", qos: .userInitiated)
    /// Frames are painted here, never on the main thread, so recording does not slow down writing.
    private let painter = DispatchQueue(label: "pdfboard.painter", qos: .userInitiated)
    private var link: CADisplayLink?
    private var painting = false

    // Only touched on `painter`.
    private var background: CGContext?
    private var backgroundPage: Page?
    private var backgroundPaper: CGImage?
    private var pool: CVPixelBufferPool?
    private var lastDrawn = ""
    private var lastFrame: CFTimeInterval = 0
    private var size = CGSize.zero
    private var startedAt: CFTimeInterval = 0
    private var pausedAt: CFTimeInterval = 0
    private var pausedTotal: CFTimeInterval = 0

    // Only touched on `queue`.
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var offset = CMTime.zero
    private var firstTime = CMTime.invalid
    private var lastTime = CMTime.invalid
    private var accepting = false
    private var soundSession: AVCaptureSession?

    private var capture: AVCaptureSession?

    var elapsed: TimeInterval {
        switch state {
        case .idle: return 0
        case .recording: return CACurrentMediaTime() - startedAt - pausedTotal
        case .paused: return pausedAt - startedAt - pausedTotal
        }
    }

    // MARK: Microphones

    static func prepareAudioSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .defaultToSpeaker])
        try session.setActive(true)
    }

    static var microphones: [AVAudioSessionPortDescription] {
        AVAudioSession.sharedInstance().availableInputs ?? []
    }

    // MARK: Start and stop

    func start(url: URL, audio: Bool, microphone: String?) throws {
        guard state == .idle, let first = source?() else { return }

        // The longer side is 1920 pixels; both sides are even, as H.264 needs.
        let scale = 1920 / max(first.page.width, first.page.height)
        func even(_ v: CGFloat) -> CGFloat { max(2, (v * scale / 2).rounded() * 2) }
        size = CGSize(width: even(first.page.width), height: even(first.page.height))

        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(size.width),
            AVVideoHeightKey: Int(size.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 8_000_000,
                AVVideoMaxKeyFrameIntervalDurationKey: 2,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ] as [String: Any]
        ])
        video.expectsMediaDataInRealTime = true
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_32BGRA),
            kCVPixelBufferWidthKey as String: Int(size.width),
            kCVPixelBufferHeightKey as String: Int(size.height),
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true
        ])
        writer.add(video)

        var sound: AVAssetWriterInput?
        micName = nil
        if audio {
            let session = try makeCapture(microphone)
            let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 48_000,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 96_000
            ])
            input.expectsMediaDataInRealTime = true
            writer.add(input)
            sound = input
            capture = session
            micName = AVAudioSession.sharedInstance().currentRoute.inputs.first?.portName
        }

        guard writer.startWriting() else {
            capture = nil
            throw writer.error ?? NSError(domain: "PDFBoard", code: 1, userInfo: [NSLocalizedDescriptionKey: "The video file could not be started."])
        }

        let session = capture
        queue.sync {
            self.soundSession = session
            self.writer = writer
            self.videoInput = video
            self.audioInput = sound
            self.adaptor = adaptor
            self.offset = .zero
            self.firstTime = .invalid
            self.lastTime = .invalid
            self.accepting = true
        }
        let pool = adaptor.pixelBufferPool
        painter.sync {
            self.pool = pool
            background = nil
            backgroundPage = nil
            backgroundPaper = nil
        }
        painting = false
        lastDrawn = ""
        lastFrame = 0
        pausedTotal = 0
        startedAt = CACurrentMediaTime()
        state = .recording
        UIApplication.shared.isIdleTimerDisabled = true

        if let session = session {
            DispatchQueue.global(qos: .userInitiated).async { session.startRunning() }
        }
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.preferredFramesPerSecond = 30
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private func makeCapture(_ microphone: String?) throws -> AVCaptureSession {
        try Recorder.prepareAudioSession()
        let shared = AVAudioSession.sharedInstance()
        if let id = microphone, let port = shared.availableInputs?.first(where: { $0.uid == id }) {
            try shared.setPreferredInput(port)
        } else {
            try shared.setPreferredInput(nil)
        }
        guard let device = AVCaptureDevice.default(for: .audio) else {
            throw NSError(domain: "PDFBoard", code: 2, userInfo: [NSLocalizedDescriptionKey: "No microphone was found."])
        }
        let session = AVCaptureSession()
        session.automaticallyConfiguresApplicationAudioSession = false
        let input = try AVCaptureDeviceInput(device: device)
        let output = AVCaptureAudioDataOutput()
        guard session.canAddInput(input), session.canAddOutput(output) else {
            throw NSError(domain: "PDFBoard", code: 3, userInfo: [NSLocalizedDescriptionKey: "The microphone could not be used."])
        }
        session.addInput(input)
        session.addOutput(output)
        output.setSampleBufferDelegate(self, queue: queue)
        return session
    }

    func pause() {
        guard state == .recording else { return }
        state = .paused
        pausedAt = CACurrentMediaTime()
        link?.isPaused = true
        queue.async { self.accepting = false }
    }

    func resume() {
        guard state == .paused else { return }
        let gap = CACurrentMediaTime() - pausedAt
        pausedTotal += gap
        state = .recording
        lastDrawn = ""
        link?.isPaused = false
        queue.async {
            self.offset = CMTimeAdd(self.offset, CMTime(seconds: gap, preferredTimescale: 1_000_000))
            self.accepting = true
        }
    }

    func stop() {
        guard state != .idle else { return }
        // One closing frame gives the video its full length.
        if state == .recording {
            lastDrawn = ""
            painting = false
            tick()
        }
        state = .idle
        link?.invalidate()
        link = nil
        UIApplication.shared.isIdleTimerDisabled = false
        let session = capture
        capture = nil

        // Finishing takes a moment; ask for that time in case the app is leaving the screen.
        var task = UIBackgroundTaskIdentifier.invalid
        task = UIApplication.shared.beginBackgroundTask {
            UIApplication.shared.endBackgroundTask(task)
            task = .invalid
        }
        let report: (Result<URL, Error>) -> Void = { result in
            DispatchQueue.main.async {
                self.onFinish?(result)
                UIApplication.shared.endBackgroundTask(task)
                task = .invalid
            }
        }
        // Behind the painter, so the last frame is in before the file is closed.
        painter.async { self.queue.async {
            session?.stopRunning()
            self.soundSession = nil
            self.accepting = false
            guard let writer = self.writer else { return }
            let url = writer.outputURL
            self.writer = nil
            self.adaptor = nil
            guard self.firstTime.isValid, writer.status == .writing else {
                writer.cancelWriting()
                report(.failure(writer.error ?? NSError(domain: "PDFBoard", code: 4, userInfo: [NSLocalizedDescriptionKey: "Nothing was recorded."])))
                return
            }
            self.videoInput?.markAsFinished()
            self.audioInput?.markAsFinished()
            writer.finishWriting {
                if writer.status == .completed {
                    report(.success(url))
                } else {
                    report(.failure(writer.error ?? NSError(domain: "PDFBoard", code: 5, userInfo: [NSLocalizedDescriptionKey: "The video could not be finished."])))
                }
            }
        } }
    }

    // MARK: Frames

    /// Where the page lands in the video. A page of another shape is centred on white.
    private func place(_ page: Page) -> CGRect {
        let scale = min(size.width / page.width, size.height / page.height)
        var w = page.width * scale, h = page.height * scale
        if size.width - w < 4 { w = size.width }
        if size.height - h < 4 { h = size.height }
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    private func enterPage(_ page: Page, _ c: CGContext) {
        let area = place(page)
        c.translateBy(x: 0, y: size.height)
        c.scaleBy(x: 1, y: -1)
        c.clip(to: area)
        c.translateBy(x: area.minX, y: area.minY)
        c.scaleBy(x: area.width / page.width, y: area.height / page.height)
    }

    private static let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    @objc private func tick() {
        guard state == .recording, !painting, let now = source?() else { return }
        let time = CACurrentMediaTime()
        // A still page needs only two frames a second.
        if now.key == lastDrawn && time - lastFrame < 0.5 { return }
        lastDrawn = now.key
        lastFrame = time
        painting = true
        let stamp = CMClockGetTime(CMClockGetHostTimeClock())
        painter.async {
            autoreleasepool {
                if let buffer = self.paint(now) { self.queue.async { self.append(buffer, at: stamp) } }
            }
            DispatchQueue.main.async { self.painting = false }
        }
    }

    /// Page and finished ink. A new stroke is added to what is there; anything else starts again.
    private func updateBackground(_ now: Source) -> CGContext? {
        if background == nil {
            background = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                                   bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: Recorder.bitmapInfo)
        }
        guard let c = background else { return nil }
        let old = backgroundPage
        if old?.id == now.page.id && old?.inkID == now.page.inkID && backgroundPaper === now.paper { return c }
        var fresh = now.page.strokes[...]
        if let before = old, before.id == now.page.id, backgroundPaper === now.paper,
           fresh.count >= before.strokes.count, fresh.prefix(before.strokes.count) == before.strokes[...] {
            fresh = fresh.dropFirst(before.strokes.count)
        } else {
            c.setFillColor(UIColor.white.cgColor)
            c.fill(CGRect(origin: .zero, size: size))
            if let paper = now.paper {
                c.interpolationQuality = .high
                let area = place(now.page)
                c.draw(paper, in: CGRect(x: area.minX, y: size.height - area.maxY, width: area.width, height: area.height))
            }
        }
        c.saveGState()
        enterPage(now.page, c)
        for stroke in fresh { Drawing.stroke(stroke, in: c) }
        c.restoreGState()
        backgroundPage = now.page
        backgroundPaper = now.paper
        return c
    }

    private func paint(_ now: Source) -> CVPixelBuffer? {
        guard let base = updateBackground(now), let from = base.data, let pool = pool else { return nil }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let buffer = made else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let to = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let rowTo = CVPixelBufferGetBytesPerRow(buffer), rowFrom = base.bytesPerRow
        let bytes = min(rowTo, rowFrom)
        for y in 0..<Int(size.height) {
            memcpy(to + y * rowTo, from + y * rowFrom, bytes)
        }
        if now.current != nil || !now.laser.isEmpty,
           let c = CGContext(data: to, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8,
                             bytesPerRow: rowTo, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: Recorder.bitmapInfo) {
            enterPage(now.page, c)
            if let stroke = now.current { Drawing.stroke(stroke, in: c) }
            for stroke in now.laser {
                if now.laserIsDot {
                    Drawing.dot(stroke, in: c, alpha: now.laserStrength)
                } else {
                    Drawing.stroke(stroke, in: c, alpha: now.laserStrength)
                }
            }
        }
        return buffer
    }

    private func append(_ buffer: CVPixelBuffer, at stamp: CMTime) {
        guard accepting, let writer = writer, let input = videoInput, writer.status == .writing else { return }
        let time = CMTimeSubtract(stamp, offset)
        if !firstTime.isValid {
            writer.startSession(atSourceTime: time)
            firstTime = time
        } else if CMTimeCompare(time, lastTime) <= 0 {
            return
        }
        guard input.isReadyForMoreMediaData else { return }
        if adaptor?.append(buffer, withPresentationTime: time) == true { lastTime = time }
    }
}

extension Recorder: AVCaptureAudioDataOutputSampleBufferDelegate {
    /// Runs on `queue`. Sound is moved to the video's clock and shifted by the paused time.
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard accepting, firstTime.isValid, let writer = writer, writer.status == .writing,
              let input = audioInput, input.isReadyForMoreMediaData else { return }
        var stamp = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        let host = CMClockGetHostTimeClock()
        if let clock = soundSession?.synchronizationClock {
            stamp = CMSyncConvertTime(stamp, from: clock, to: host)
        }
        let time = CMTimeSubtract(stamp, offset)
        guard CMTimeCompare(time, firstTime) >= 0 else { return }

        var timing = CMSampleTimingInfo()
        guard CMSampleBufferGetSampleTimingInfo(sampleBuffer, at: 0, timingInfoOut: &timing) == noErr else { return }
        timing.presentationTimeStamp = time
        timing.decodeTimeStamp = .invalid
        var moved: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(allocator: kCFAllocatorDefault, sampleBuffer: sampleBuffer,
                                                           sampleTimingEntryCount: 1, sampleTimingArray: &timing,
                                                           sampleBufferOut: &moved)
        if status == noErr, let ready = moved { _ = input.append(ready) }
    }
}
