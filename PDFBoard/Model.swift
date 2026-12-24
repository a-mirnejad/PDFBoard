import UIKit

enum Tool: String, Codable, CaseIterable {
    case pen, highlighter, laser, eraser
}

enum LaserMode: String, Codable {
    case dot, trail
}

enum PaperStyle: String, Codable, CaseIterable {
    case white, lines, grid, board

    var title: String {
        switch self {
        case .white: return "Blank"
        case .lines: return "Lined"
        case .grid: return "Grid"
        case .board: return "Dark board"
        }
    }
}

/// One point of a stroke, in page units. `m` scales the pen width (pressure).
struct InkPoint: Codable, Equatable {
    var x: CGFloat
    var y: CGFloat
    var m: CGFloat
    var cg: CGPoint { CGPoint(x: x, y: y) }
}

struct Stroke: Codable, Equatable {
    var tool: Tool
    var color: String
    var width: CGFloat
    var neon: Bool
    var points: [InkPoint]

    /// How far the painted stroke reaches from its centre line.
    var reach: CGFloat { neon ? width * 2 : width }
}

struct Page: Codable, Equatable {
    var id: String = UUID().uuidString
    /// File name inside the document folder; nil for an added page.
    var source: String?
    var index: Int = 0
    var width: CGFloat
    var height: CGFloat
    var paper: PaperStyle = .white
    /// Every change gives the page a new `inkID`, so painted ink and saved files can be reused by name.
    var strokes: [Stroke] = [] { didSet { inkID = UUID().uuidString } }
    private(set) var inkID: String = ""

    var size: CGSize { CGSize(width: width, height: height) }
}

extension Page {
    /// Fills in saved ink without counting as a change.
    func with(strokes: [Stroke], inkID: String) -> Page {
        var page = self
        page.strokes = strokes
        page.inkID = strokes.isEmpty ? "" : inkID
        return page
    }

    /// The same page for the index file: the name of its ink stays, the strokes go to their own file.
    func withoutInk() -> Page {
        let id = inkID
        var page = self
        page.strokes = []
        page.inkID = id
        return page
    }
}

struct Document: Codable {
    var id: String = UUID().uuidString
    var name: String
    var pages: [Page]
    var current: Int = 0
    var modified: Date = Date()
}

struct ToolStyle: Codable {
    var color: String
    var width: CGFloat
    var neon: Bool = false
}

struct Settings: Codable {
    var tool: Tool = .pen
    var pen = ToolStyle(color: "#2563EB", width: 2.5)
    var highlighter = ToolStyle(color: "#FFD400", width: 16)
    var laser = ToolStyle(color: "#FF1744", width: 5, neon: true)
    var eraserWidth: CGFloat = 14
    var laserMode: LaserMode = .trail
    /// Seconds the pointer stays after the Pencil is lifted.
    var laserHold: Double = 3
    var recordAudio = true
    /// Port UID of the chosen microphone; nil lets iPadOS decide.
    var microphone: String?
    var fingerDraws = false

    static let normalColors = ["#17181C", "#E5342A", "#2563EB", "#12905A", "#F08A00", "#7C3AED", "#FFFFFF"]
    static let neonColors = ["#FF1744", "#00E676", "#00B0FF", "#D500F9", "#FF9100", "#FFEA00"]
    static let highlighterColors = ["#FFD400", "#7EE04A", "#5CC8FF", "#FF8AC2", "#FFAB4A"]

    static func load() -> Settings {
        guard let data = UserDefaults.standard.data(forKey: "settings"),
              let value = try? JSONDecoder().decode(Settings.self, from: data) else { return Settings() }
        return value
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "settings")
        }
    }

    /// Style of the active tool. The eraser has no colour.
    var style: ToolStyle {
        get {
            switch tool {
            case .pen: return pen
            case .highlighter: return highlighter
            case .laser: return laser
            case .eraser: return ToolStyle(color: "#56646B", width: eraserWidth)
            }
        }
        set {
            switch tool {
            case .pen: pen = newValue
            case .highlighter: highlighter = newValue
            case .laser: laser = newValue
            case .eraser: eraserWidth = newValue.width
            }
        }
    }
}

extension UIColor {
    convenience init(hex: String) {
        let value = UInt32(hex.dropFirst(), radix: 16) ?? 0
        self.init(red: CGFloat((value >> 16) & 255) / 255,
                  green: CGFloat((value >> 8) & 255) / 255,
                  blue: CGFloat(value & 255) / 255,
                  alpha: 1)
    }

    var hex: String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getRed(&r, green: &g, blue: &b, alpha: &a)
        func byte(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", byte(r), byte(g), byte(b))
    }
}
