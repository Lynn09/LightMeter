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

struct FinderLens: Sendable, Identifiable, Equatable {
    let id: String
    let name: String
    let width: Int
    let height: Int
    let horizontalFOV: Double
    let maxZoom: Double

    // Aspect fill already crops one axis. Only the smaller remaining ratio is zoom.
    func zoom(gate: FilmGate, mm: Int) -> Double {
        let span = 2 * Double(mm) * tan(horizontalFOV * .pi / 360)
        return min(span / gate.dimensions.width,
                   span * Double(height) / Double(width) / gate.dimensions.height)
    }

    static func choose(_ lenses: [Self], gate: FilmGate, mm: Int, preferred: String) -> Self? {
        let valid = lenses.filter { $0.width > 0 && $0.height > 0 && $0.horizontalFOV > 0 && $0.horizontalFOV < 180 }
        if let manual = valid.first(where: { $0.id == preferred }) { return manual }
        func score(_ lens: Self) -> Double {
            let z = lens.zoom(gate: gate, mm: mm)
            if z < 1 { return z - 1 }
            if z > lens.maxZoom { return lens.maxZoom / z - 1 }
            return min(Double(lens.width) / gate.dimensions.width,
                       Double(lens.height) / gate.dimensions.height) / z
        }
        return valid.max { score($0) < score($1) }
    }
}

struct FinderRequest: Equatable, Sendable {
    let gate: FilmGate
    let mm: Int
    let preferred: String
}
