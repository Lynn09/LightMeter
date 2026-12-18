import Foundation

enum FilmGate: String, CaseIterable, Sendable {
    case small = "135", medium = "645", square = "6×6", sixSeven = "6×7", large = "4×5"

    var dimensions: (width: Double, height: Double, circle: Double) {
        switch self {
        case .small: (36, 24, 0.03)
        case .medium: (56, 41.5, 0.045)
        case .square: (56, 56, 0.05)
        case .sixSeven: (70, 56, 0.06)
        case .large: (120, 96, 0.10)
        }
    }

    func aspect(portrait: Bool) -> Double {
        let ratio = dimensions.width / dimensions.height
        return portrait ? 1 / ratio : ratio
    }

    func angles(mm: Double, portrait: Bool) -> (horizontal: Double, vertical: Double) {
        let x = 360 / Double.pi * atan(dimensions.width / (2 * mm))
        let y = 360 / Double.pi * atan(dimensions.height / (2 * mm))
        return portrait ? (y, x) : (x, y)
    }
}
