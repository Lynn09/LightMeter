import Foundation

@main
enum FrameGeometryTests {
    static func main() {
        let normal = FilmGate.small.angles(mm: 50, portrait: false)
        precondition(abs(normal.horizontal - 39.598) < 0.001)
        precondition(abs(normal.vertical - 26.991) < 0.001)
        for gate in FilmGate.allCases {
            let p = gate.angles(mm: 50, portrait: true)
            let l = gate.angles(mm: 50, portrait: false)
            precondition(p.horizontal == l.vertical && p.vertical == l.horizontal)
            precondition(abs(gate.aspect(portrait: true) * gate.aspect(portrait: false) - 1) < 1e-8)
            precondition((p.horizontal == p.vertical) == (gate == .square))
        }
        print("FrameGeometryTests passed")
    }
}
