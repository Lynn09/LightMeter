import SwiftUI

/// The adjacent text supplies the stock name to VoiceOver.
struct FilmMarkView: View {
    let film: FilmPreset

    private var mark: (brand: String, name: String, body: String, band: String, edge: String) {
        switch film.packagingImageName {
        case "film_pack_velvia_50":    ("FUJIFILM", "VELVIA", "71234C", "D54879", "FF9781")
        case "film_pack_velvia_100":   ("FUJIFILM", "VELVIA", "AE333F", "F47755", "FFD3A1")
        case "film_pack_provia_100f":  ("FUJIFILM", "PROVIA", "134A68", "269EB1", "80DFCD")
        case "film_pack_ektachrome":   ("KODAK", "EKTACHROME", "23356B", "4E70CD", "BAD8F8")
        case "film_pack_portra_160":   ("KODAK", "PORTRA", "783F56", "DA877D", "FFD3AE")
        case "film_pack_portra_400":   ("KODAK", "PORTRA", "713424", "D86637", "FFAF56")
        case "film_pack_gold_200":     ("KODAK", "GOLD", "8A4F0B", "EFA521", "FFE682")
        case "film_pack_ultramax_400": ("KODAK", "ULTRAMAX", "302663", "7060C6", "F69158")
        default: ("FILM", film.name.uppercased(), "34413B", "60796D", "B5BCB8")
        }
    }

    var body: some View {
        let stock = mark
        let speed = film.packagingImageName == "film_pack_provia_100f" ? "100F" : String(film.iso)
        Canvas { context, size in
            let scale = min(size.width / 124, size.height / 160)
            context.translateBy(x: (size.width - 124 * scale) / 2, y: (size.height - 160 * scale) / 2)
            context.scaleBy(x: scale, y: scale)
            let frame = Path(roundedRect: CGRect(x: 0, y: 0, width: 124, height: 160), cornerRadius: 7)
            context.clip(to: frame)
            let paper = Color(hex: "F8F1DF") ?? MeterStyle.paper
            let dark = Color(hex: "161B19") ?? MeterStyle.body
            let fuji = stock.brand == "FUJIFILM"
            let ink = fuji ? Color.white : dark
            let header = Color(hex: fuji ? "119569" : "F5BB46") ?? MeterStyle.amber
            context.fill(frame, with: .color(Color(hex: stock.body) ?? dark))
            context.fill(Path(CGRect(x: 0, y: 0, width: 124, height: 29)), with: .color(header))
            for i in 0..<2 {
                let tab = CGRect(x: 102 + i * 8, y: 9, width: 5, height: 11)
                context.fill(Path(roundedRect: tab, cornerRadius: 1), with: .color(ink.opacity(0.85)))
            }
            for (dy, tint) in [(0.0, stock.edge), (8.0, stock.band)] {
                var curve = Path()
                curve.move(to: CGPoint(x: 0, y: 116 + dy))
                curve.addCurve(to: CGPoint(x: 124, y: 80 + dy),
                               control1: CGPoint(x: 62, y: 116 + dy),
                               control2: CGPoint(x: 95, y: 110 + dy))
                curve.addLine(to: CGPoint(x: 124, y: 160))
                curve.addLine(to: CGPoint(x: 0, y: 160))
                curve.closeSubpath()
                context.fill(curve, with: .color(Color(hex: tint) ?? MeterStyle.secondary))
            }
            for i in 0..<7 {
                let hole = CGRect(x: 9 + i * 16, y: 145, width: 10, height: 7)
                context.fill(Path(roundedRect: hole, cornerRadius: 1.5), with: .color(dark))
            }
            func label(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                       _ weight: Font.Weight, _ color: Color, _ tracking: CGFloat) {
                let text = Text(verbatim: value).font(.system(size: size, weight: weight))
                    .tracking(tracking).foregroundColor(color)
                context.draw(text, at: CGPoint(x: x, y: y), anchor: .leading)
            }
            label(stock.brand, 10, 15, 15, .bold, ink, 0.9)
            label(stock.name, 9, 49, stock.name.count > 8 ? 14 : 17, .semibold, paper, 0.4)
            label(speed, 7, 83, speed.count == 4 ? 36 : 46, .bold, paper, -1.8)
        }
        .accessibilityHidden(true)
    }
}
