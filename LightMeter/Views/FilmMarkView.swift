import SwiftUI

/// The adjacent text supplies the stock name to VoiceOver.
struct FilmMarkView: View {
    let film: FilmPreset

    private struct Mark {
        let series: String
        let body: Color
        let isFuji: Bool
        var isGold: Bool { series == "Gold" }

        init(_ series: String, _ hex: String, fuji: Bool = false) {
            self.series = series
            self.body = Color(hex: hex) ?? .black
            self.isFuji = fuji
        }
    }

    private var mark: Mark {
        switch film.packagingImageName {
        case "film_pack_velvia_50":    Mark("Velvia", "1047AB", fuji: true)
        case "film_pack_velvia_100":   Mark("Velvia", "092F84", fuji: true)
        case "film_pack_provia_100f":  Mark("Provia", "071A47", fuji: true)
        case "film_pack_ektachrome":   Mark("Ektachrome", "223F99")
        case "film_pack_portra_160":   Mark("Portra", "72639A")
        case "film_pack_portra_400":   Mark("Portra", "753D79")
        case "film_pack_gold_200":     Mark("Gold", "FFBB1D")
        case "film_pack_ultramax_400": Mark("Ultramax", "3673A6")
        default:                       Mark(film.name, "34413B")
        }
    }

    var body: some View {
        let stock = mark
        let speed = film.packagingImageName == "film_pack_provia_100f" ? "100F" : String(film.iso)
        Canvas { context, size in
            let scale = min(size.width / 124, size.height / 160)
            context.translateBy(x: (size.width - 124 * scale) / 2, y: (size.height - 160 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            let frame = Path(roundedRect: CGRect(x: 0, y: 0, width: 124, height: 160), cornerRadius: 10)
            context.clip(to: frame)
            context.fill(frame, with: .color(stock.body))

            func band(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ color: Color) {
                context.fill(Path(CGRect(x: x, y: y, width: width, height: height)), with: .color(color))
            }
            func label(_ value: String, _ y: CGFloat, _ size: CGFloat, _ weight: Font.Weight, _ color: Color) {
                let text = Text(verbatim: value).font(.system(size: size, weight: weight))
                    .tracking(size > 30 ? -1.5 : 0).foregroundColor(color)
                context.draw(text, at: CGPoint(x: 9, y: y), anchor: .leading)
            }

            let header = stock.isFuji ? Color(hex: "008333") : Color(hex: "FFCA12")
            let brandInk = stock.isFuji ? Color.white : Color(hex: "A51E13") ?? .black
            band(0, 0, 124, 38, header ?? .yellow)
            label(stock.isFuji ? "FUJIFILM" : "KODAK", 19, 17, .bold, brandInk)
            if stock.isFuji {
                for x: CGFloat in [104, 111] { band(x, 14, 3, 10, brandInk) }
            } else {
                context.fill(Path(ellipseIn: CGRect(x: 104, y: 14, width: 10, height: 10)), with: .color(brandInk))
            }

            let ink = stock.isGold ? Color.black : Color.white
            let speedInk = stock.isFuji ? Color(hex: "FFDA74") ?? .yellow : ink
            label(stock.series, 74, stock.series.count > 8 ? 17 : 21, .medium, ink)
            label(speed, 111, speed.count == 4 ? 41 : 50, .bold, speedInk)
            if stock.isGold { band(0, 143, 124, 17, Color(hex: "B02B8A") ?? .purple) }
        }
        .accessibilityHidden(true)
    }
}
