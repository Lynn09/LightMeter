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
        let lenses = [110.0, 70, 30].map {
            FinderLens(id: String(Int($0)), name: "", width: 1920, height: 1080, horizontalFOV: $0, maxZoom: 8)
        }
        func pick(_ mm: Int, _ manual: String = "") -> String? {
            FinderLens.choose(lenses, gate: .small, mm: mm, preferred: manual)?.id
        }
        precondition(pick(21) == "110" && pick(50) == "70" && pick(100) == "30")
        precondition(pick(50, "110") == "110" && pick(50, "missing") == "70")
        precondition(FinderLens.choose([], gate: .small, mm: 50, preferred: "") == nil)
        precondition(lenses[1].zoom(gate: .square, mm: 50) < 1)
        precondition(abs(lenses[1].zoom(gate: .small, mm: 50) - 1.6411) < 0.001)
        print("FrameGeometryTests passed")
    }
}
