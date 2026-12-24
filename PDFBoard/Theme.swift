import UIKit

/// Graphite and white, so the page stays the brightest thing on screen.
/// Vermilion marks only the pointer in the logo, the current page and recording.
enum Theme {
    private static func pair(_ light: String, _ dark: String) -> UIColor {
        let l = UIColor(hex: light), d = UIColor(hex: dark)
        return UIColor { $0.userInterfaceStyle == .dark ? d : l }
    }

    static let stage = pair("#DFE1E6", "#0B0C0E")
    static let bar = pair("#FFFFFF", "#17181C")
    static let ink = pair("#17181C", "#F2F3F5")
    static let onInk = pair("#FFFFFF", "#17181C")
    static let soft = pair("#F1F2F4", "#24262C")
    static let line = pair("#E4E5E9", "#2B2D34")
    static let muted = pair("#646772", "#9A9DA8")
    static let hot = UIColor(hex: "#FF4F2E")

    enum Weight: String { case regular = "Geist-Regular", medium = "Geist-Medium", semibold = "Geist-SemiBold" }

    /// Geist with digits of equal width, so clocks and page numbers do not shake.
    static func font(_ size: CGFloat, _ weight: Weight = .medium) -> UIFont {
        guard let base = UIFont(name: weight.rawValue, size: size) else { return .systemFont(ofSize: size) }
        let digits: [UIFontDescriptor.FeatureKey: Int] = [.type: kNumberSpacingType, .selector: kMonospacedNumbersSelector]
        return UIFont(descriptor: base.fontDescriptor.addingAttributes([.featureSettings: [digits]]), size: size)
    }

    /// The app's mark: a page with a round bite, and the pointer sitting in it.
    static func logo(_ side: CGFloat) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let c = context.cgContext
            c.scaleBy(x: side / 1024, y: side / 1024)
            let graphite = UIColor(hex: "#17181C")
            graphite.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0, y: 0, width: 1024, height: 1024), cornerRadius: 230).fill()
            UIColor.white.setFill()
            UIBezierPath(roundedRect: CGRect(x: 272, y: 222, width: 430, height: 560), cornerRadius: 84).fill()
            graphite.setFill()
            UIBezierPath(ovalIn: CGRect(x: 510, y: 550, width: 332, height: 332)).fill()
            hot.setFill()
            UIBezierPath(ovalIn: CGRect(x: 564, y: 604, width: 224, height: 224)).fill()
        }
    }

    static func symbol(_ name: String, _ size: CGFloat = 17) -> UIImage? {
        UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .medium))
    }
}
