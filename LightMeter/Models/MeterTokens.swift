import Foundation

struct SRGBColor: Equatable, Sendable {
    let r: Double
    let g: Double
    let b: Double

    static func linearize(_ channel: Double) -> Double {
        channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    var relativeLuminance: Double {
        0.2126 * Self.linearize(r) + 0.7152 * Self.linearize(g) + 0.0722 * Self.linearize(b)
    }

    func contrastRatio(against other: SRGBColor) -> Double {
        let l1 = max(relativeLuminance, other.relativeLuminance)
        let l2 = min(relativeLuminance, other.relativeLuminance)
        return (l1 + 0.05) / (l2 + 0.05)
    }
}

enum MeterTokens {
    /// Deep Graphite #1B1C1E
    static let body = SRGBColor(r: 0.106, g: 0.110, b: 0.118)
    /// Warm Ivory #EFECE2 — primary text and marks.
    static let paper = SRGBColor(r: 0.937, g: 0.925, b: 0.886)
    /// Warm Paper #F3EFE6 — emphasised readouts and selected labels.
    static let paperWhite = SRGBColor(r: 0.953, g: 0.937, b: 0.902)
    /// Dial Vermilion #E04624 — only for fine selection marks and pointers, never body text.
    static let vermilion = SRGBColor(r: 0.878, g: 0.275, b: 0.141)
    /// Highlight semantic (zebra, brightest zone, warnings). Kept distinct from the accent.
    static let amber = SRGBColor(r: 0.871, g: 0.710, b: 0.478)
    /// Muted Stone #8A8984 — secondary text, >=4.5:1 on Deep Graphite.
    static let secondary = SRGBColor(r: 0.541, g: 0.537, b: 0.518)
    static let line = SRGBColor(r: 0.224, g: 0.227, b: 0.239)
    /// Shadow semantic (darkest zone).
    static let shadow = SRGBColor(r: 0.644, g: 0.796, b: 0.816)

    static let inset: Double = 16
    static let gap: Double = 8
    static let target: Double = 44
    static let corner: Double = 5
}
