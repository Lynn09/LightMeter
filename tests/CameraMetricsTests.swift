import Foundation
import CoreGraphics

@main enum CameraMetricsTests {
    static func main() {
        let stats = CameraMetrics()
        for i in 1...30 {
            stats.frame(at: Double(i) / 30, generation: 2) {
                .init(width: 1920, height: 1080, lens: "wide", fov: 90, zoom: 2)
            }
        }
        stats.rendered(at: 0.5, generation: 2, ms: 5)
        stats.rendered(at: 1, generation: 2, ms: 9)
        stats.rendered(at: 1, generation: 1, ms: 99)
        let current = stats.snapshot(at: 1)
        precondition(current.fps == 30 && current.filmFPS == 2 && current.renderMS == 7)
        let landscape = current.angles(crop: .identity)!
        precondition(abs(landscape.0 - 53.1301) < 0.001)
        let vertical = current.angles(crop: CGAffineTransform(a: 0, b: -1, c: 0.5, d: 0, tx: 0.25, ty: 1))!
        precondition(vertical.0 == landscape.1 && abs(vertical.1 - 28.0725) < 0.001)
        precondition(current.angles(crop: nil) == nil)
        stats.frame(at: 1.1, generation: 3) { .init(lens: "tele") }
        let switched = stats.snapshot(at: 1.1)
        precondition(switched.fps == 1 && switched.lens == "tele" && switched.renderMS == nil)
        precondition(stats.snapshot(at: 2.2).fps == 0)
        print("CameraMetricsTests passed")
    }
}
