import SwiftUI

struct ExposureInfoView: View {
    @ObservedObject var viewModel: MeteringViewModel
    let onApertureTap: () -> Void
    let onShutterTap: () -> Void

    var body: some View {
        let point = viewModel.selectedPoint?.exposureParams
        let hasReading = !viewModel.meteringPoints.isEmpty
        let aperture = viewModel.lockedAperture.map(ExposureCalculator.formatAperture)
            ?? point?.formattedAperture ?? (hasReading ? viewModel.currentExposure.formattedAperture : "—")
        let shutter = viewModel.lockedShutter.map(ExposureCalculator.formatShutterSpeed)
            ?? point?.formattedShutterSpeed ?? (hasReading ? viewModel.currentExposure.formattedShutterSpeed : "—")
        HStack(spacing: 0) {
            readout(String(localized: "光圈"), value: aperture, locked: viewModel.isApertureLocked, action: onApertureTap)
            Rectangle().fill(MeterStyle.line).frame(width: 1, height: 40)
            readout(String(localized: "快门"), value: shutter, locked: viewModel.lockedShutter != nil, action: onShutterTap)
        }
        .overlay(alignment: .top) { MeterRule() }
        .padding(.horizontal, MeterStyle.inset)
    }

    private func readout(_ title: String, value: String, locked: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                HStack(spacing: 4) {
                    Text(title)
                    Image(systemName: locked ? "lock.fill" : "chevron.up").font(.caption2)
                        .foregroundStyle(locked ? MeterStyle.vermilion : MeterStyle.secondary)
                }
                .font(MeterStyle.label).foregroundStyle(locked ? MeterStyle.paper : MeterStyle.secondary)
                Text(value).font(MeterStyle.readout)
                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
            }
            .foregroundStyle(locked ? MeterStyle.paperWhite : MeterStyle.paper)
            .frame(maxWidth: .infinity, minHeight: 72)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(locked ? String(localized: "锁定\(title)") : String(localized: "自动\(title)"))
        .accessibilityValue(value)
    }
}
