import Foundation
import CoreGraphics

/// A clean preview crop. SwiftUI controls, focus marks and zebra layers never enter the image.
struct PreviewPhoto: Sendable {
    let source: CGImage
    let viewToSensor: CGAffineTransform
    let compensation: Double
    var simulationKey: String? = nil
    var effects = FilmEffects()

    func render() throws -> CGImage {
        let w = CGFloat(source.width), h = CGFloat(source.height)
        let m = viewToSensor
        let width = hypot(m.a * w, m.b * h).rounded()
        let height = hypot(m.c * w, m.d * h).rounded()
        guard width >= 1, height >= 1, width <= max(w, h), height <= max(w, h),
              abs(m.a * m.d - m.b * m.c) > 0.000001,
              let canvas = CGContext(data: nil, width: Int(width), height: Int(height),
                                     bitsPerComponent: 8, bytesPerRow: 0,
                                     space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                     bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw CocoaError(.fileWriteUnknown) }

        // Preview points use a top-left origin. Core Graphics draws images from the bottom left.
        canvas.saveGState()
        canvas.translateBy(x: 0, y: height)
        canvas.scaleBy(x: width, y: -height)
        canvas.concatenate(m.inverted())
        canvas.translateBy(x: 0, y: 1)
        canvas.scaleBy(x: 1, y: -1)
        // Spatial effects need pixels outside the crop and a common sensor-space noise origin.
        let spatial = effects.grain || effects.halation
        let input: CGImage
        if let simulationKey, spatial {
            guard let rendered = FilmRenderer.render(source, key: simulationKey, compensation: compensation,
                                                     effects: effects.framed(source, crop: m))
            else { throw CocoaError(.fileWriteUnknown) }
            input = rendered
        } else {
            input = source
        }
        canvas.draw(input, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        canvas.restoreGState()
        if let simulationKey {
            guard let crop = canvas.makeImage() else { throw CocoaError(.fileWriteUnknown) }
            if spatial { return crop }
            guard let rendered = FilmRenderer.render(crop, key: simulationKey, compensation: compensation, effects: effects)
            else { throw CocoaError(.fileWriteUnknown) }
            return rendered
        }
        let opacity = ExposureCalculator.previewOverlayOpacity(stops: compensation)
        if opacity > 0 {
            canvas.setFillColor(gray: compensation > 0 ? 1 : 0, alpha: opacity)
            canvas.fill(CGRect(x: 0, y: 0, width: width, height: height))
        }
        guard let result = canvas.makeImage() else { throw CocoaError(.fileWriteUnknown) }
        return result
    }
}
