import SwiftUI

/// A miniature contact-sheet label. The full stock name is read by the adjacent button text.
struct FilmMarkView: View {
    let film: FilmPreset

    private var mark: (maker: String, code: String, band: String, stripe: String) {
        switch film.packagingImageName {
        case "film_pack_velvia_50":     ("FUJIFILM", "VEL", "B7CFA1", "316953")
        case "film_pack_velvia_100":    ("FUJIFILM", "VEL", "E6A1AE", "824669")
        case "film_pack_provia_100f":   ("FUJIFILM", "PRO", "94CDC5", "2C626B")
        case "film_pack_ektachrome":    ("KODAK", "EKT", "A6BFE8", "405589")
        case "film_pack_portra_160":    ("KODAK", "POR", "EDC8B2", "AF796B")
        case "film_pack_portra_400":    ("KODAK", "POR", "E3B18D", "965345")
        case "film_pack_gold_200":      ("KODAK", "GLD", "E9CA78", "A07131")
        case "film_pack_ultramax_400":  ("KODAK", "ULT", "BEB2DA", "654F8B")
        default:                        ("FILM", "—", "C5C6BF", "66695E")
        }
    }

    var body: some View {
        let label = mark
        Canvas { context, size in
            let unit = min(size.width / 32, size.height / 40)
            context.translateBy(x: (size.width - unit * 32) / 2, y: (size.height - unit * 40) / 2)
            context.scaleBy(x: unit, y: unit)

            let ink = MeterStyle.body
            var stock = Path(roundedRect: CGRect(x: 0, y: 0, width: 32, height: 40), cornerRadius: 2)
            for row in [1.5, 36.5] {
                for index in 0..<6 {
                    let hole = CGRect(x: 2 + 5 * CGFloat(index), y: row, width: 3, height: 2)
                    stock.addRoundedRect(in: hole, cornerSize: CGSize(width: 0.6, height: 0.6))
                }
            }
            context.fill(stock, with: .color(MeterStyle.paper), style: FillStyle(eoFill: true))
            let band = CGRect(x: 0, y: 11, width: 32, height: 12)
            context.fill(Path(band), with: .color(Color(hex: label.band) ?? MeterStyle.secondary))
            var stripe = Path()
            stripe.move(to: CGPoint(x: 27, y: 11))
            stripe.addLine(to: CGPoint(x: 32, y: 11))
            stripe.addLine(to: CGPoint(x: 28, y: 23))
            stripe.addLine(to: CGPoint(x: 23, y: 23))
            stripe.closeSubpath()
            context.fill(stripe, with: .color(Color(hex: label.stripe) ?? ink))

            func text(_ string: String, size: CGFloat, x: CGFloat, y: CGFloat, weight: Font.Weight) {
                let glyphs = Text(verbatim: string)
                    .font(.system(size: size, weight: weight).monospacedDigit())
                    .foregroundColor(ink)
                context.draw(glyphs, at: CGPoint(x: x, y: y))
            }
            text(label.maker, size: 5.5, x: 16, y: 7.3, weight: .semibold)
            text(label.code, size: 8.5, x: 12.5, y: 17, weight: .bold)
            text("ISO", size: 4.0, x: 5.4, y: 30, weight: .semibold)
            text(String(film.iso), size: 9.6, x: 20.5, y: 29.5, weight: .bold)
        }
        .accessibilityHidden(true)
    }
}
