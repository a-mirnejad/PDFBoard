#if DEBUG
import UIKit
import AVFoundation

/// Started with the launch argument `-selftest`. Times the parts that must feel instant, records a short video,
/// exports a PDF, and writes the results to Documents/selftest.txt. It is not in the Release build.
extension MainViewController {
    static func sampleStroke(_ seed: Int, points: Int, tool: Tool = .pen, neon: Bool = false) -> Stroke {
        let x0 = CGFloat(60 + (seed * 137) % 700), y0 = CGFloat(60 + (seed * 71) % 560)
        let list = (0..<points).map { i -> InkPoint in
            let t = CGFloat(i)
            return InkPoint(x: x0 + t * 1.6, y: y0 + sin(t / 6 + CGFloat(seed)) * 14, m: 0.8 + 0.3 * sin(t / 9))
        }
        return Stroke(tool: tool, color: tool == .highlighter ? "#FFD400" : "#2563EB", width: tool == .highlighter ? 16 : 2.5, neon: neon, points: list)
    }
}

final class SelfTest {
    private var lines: [String] = []

    func note(_ name: String, _ values: [TimeInterval]) {
        let ms = values.map { $0 * 1000 }.sorted()
        guard let last = ms.last else { return }
        lines.append(String(format: "%@: median %.2f ms, worst %.2f ms, n %d", name, ms[ms.count / 2], last, ms.count))
    }

    func note(_ text: String) { lines.append(text) }

    func finish() {
        let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        try? (lines.joined(separator: "\n") + "\n").write(to: folder.appendingPathComponent("selftest.txt"), atomically: true, encoding: .utf8)
    }

    static func measure(_ work: () -> Void) -> TimeInterval {
        let start = CACurrentMediaTime()
        work()
        return CACurrentMediaTime() - start
    }

    static func wait(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
    }
}
#endif
