#if DEBUG
import Foundation
import CoreGraphics

/// Rolling window of delivered frames. No pixel buffers or identifiers are retained.
final class CameraMetrics: @unchecked Sendable {
    struct Snapshot {
        var fps = 0.0
        var filmFPS = 0.0
        var renderMS: Double?
        var width = 0
        var height = 0
        var lens = "—"
        var fov = 0.0
        var zoom = 1.0

        func angles(crop: CGAffineTransform?) -> (Double, Double)? {
            guard let crop, fov > 0, fov < 180, zoom > 0, width > 0 else { return nil }
            let halfSpan = tan(fov * .pi / 360) / zoom
            func angle(_ x: Double, _ y: Double) -> Double {
                360 / .pi * atan(halfSpan * hypot(x, y * Double(height) / Double(width)))
            }
            return (angle(crop.a, crop.b), angle(crop.c, crop.d))
        }
    }

    private let lock = NSLock()
    private var frames: [Double] = []
    private var renders: [(time: Double, ms: Double)] = []
    private var format = Snapshot()
    private var generation: Int?
    private var lastFormat = -Double.infinity

    func frame(at time: Double, generation: Int, describe: () -> Snapshot) {
        lock.withLock {
            if self.generation != generation {
                self.generation = generation
                frames.removeAll()
                renders.removeAll()
                lastFormat = -.infinity
            }
            if time - lastFormat >= 1 {
                format = describe()
                lastFormat = time
            }
            frames.removeAll { $0 <= time - 1 }
            frames.append(time)
        }
    }

    func rendered(at time: Double, generation: Int, ms: Double) {
        lock.withLock {
            guard self.generation == generation, ms.isFinite, ms >= 0 else { return }
            renders.removeAll { $0.time <= time - 1 }
            renders.append((time, ms))
        }
    }

    func snapshot(at time: Double) -> Snapshot {
        lock.withLock {
            var result = format
            result.fps = Double(frames.filter { $0 > time - 1 }.count)
            let active = renders.filter { $0.time > time - 1 }
            result.filmFPS = Double(active.count)
            if !active.isEmpty { result.renderMS = active.reduce(0) { $0 + $1.ms } / Double(active.count) }
            return result
        }
    }
}
#endif
