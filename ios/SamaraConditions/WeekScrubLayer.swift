import SamaraCore
import SwiftUI
import UIKit

// The cheap scrub layer (spec section 4): one cream hairline segment per row plus that row's
// readout pill, and the floating time chip above row 1. Only these views change while dragging.

/// What one row shows while the shared Week scrub is active.
struct WeekRowScrub: Equatable {
    /// Snapped hour (3-hour block start on Waves).
    var hour: Int
    var step: Int
    /// The row under the thumb gets the full pill; the other six get the compact pill.
    var touched: Bool
    var readout: UILogicWeekReadout.Readout
}

/// Measures pill text with the same font the pill draws with (bold, tabular digits).
enum WeekTextMeasure {
    static func size(_ text: String, fontSize: CGFloat) -> CGSize {
        let font = UIFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .bold)
        let lines = text.components(separatedBy: "\n")
        var width: CGFloat = 0
        for line in lines {
            let measured = (line as NSString).size(withAttributes: [NSAttributedString.Key.font: font])
            width = max(width, ceil(measured.width))
        }
        let lineHeight = ceil(font.lineHeight)
        return CGSize(width: width, height: lineHeight * CGFloat(max(lines.count, 1)))
    }
}

struct WeekScrubOverlay: View {
    let scrub: WeekRowScrub
    let rowWidth: CGFloat
    let rowHeight: CGFloat
    /// Plot edges in row coordinates (after the gutters).
    let plotLeft: CGFloat
    let plotRight: CGFloat
    let fontSize: CGFloat
    let allowStacked: Bool

    private static let padH: CGFloat = 6
    private static let padV: CGFloat = 2
    private static let pillTop: CGFloat = 1.5

    var body: some View {
        let hairX = CGFloat(UILogicWeekGesture.hairlineX(
            hour: scrub.hour, step: scrub.step, plotLeft: Double(plotLeft), plotRight: Double(plotRight)
        ))
        let layout = pillLayout(hairX: hairX)
        ZStack(alignment: .topLeading) {
            Rectangle()
                .fill(Palette.cream)
                .frame(width: 1.35, height: rowHeight)
                .offset(x: hairX - 0.675, y: 0)
            pill(text: layout.text, size: layout.size)
                .offset(x: layout.originX, y: WeekScrubOverlay.pillTop)
        }
        .frame(width: rowWidth, height: rowHeight, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    private struct PillLayout {
        var text: String
        var size: CGSize
        var originX: CGFloat
    }

    private func pillSize(_ text: String) -> CGSize {
        let measured = WeekTextMeasure.size(text, fontSize: fontSize)
        return CGSize(width: measured.width + WeekScrubOverlay.padH * 2,
                      height: measured.height + WeekScrubOverlay.padV * 2)
    }

    private func pillLayout(hairX: CGFloat) -> PillLayout {
        let readout = scrub.readout
        let normal = pillSize(readout.text(.normal))
        let tight = pillSize(readout.text(.tight))
        let stacked: CGSize? = allowStacked ? pillSize(readout.text(.stacked)) : nil
        let placement = UILogicWeekReadout.placePill(
            hairlineX: Double(hairX),
            normalWidth: Double(normal.width),
            tightWidth: Double(tight.width),
            stackedWidth: stacked.map { Double($0.width) },
            plotLeft: Double(plotLeft),
            plotRight: Double(plotRight)
        )
        let size: CGSize
        switch placement.variant {
        case .normal: size = normal
        case .tight: size = tight
        case .stacked: size = stacked ?? tight
        }
        return PillLayout(text: readout.text(placement.variant), size: size, originX: CGFloat(placement.originX))
    }

    private var textColor: Color {
        if scrub.touched && scrub.readout.isDump { return Palette.breakerDump }
        return scrub.touched ? Palette.cream : Palette.text
    }

    private func pill(text: String, size: CGSize) -> some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        let fill = Palette.readoutGlass.opacity(scrub.touched ? 0.95 : 0.9)
        let border = scrub.touched ? Palette.cream : Palette.glassBorder
        return Text(text)
            .font(SamaraFont.num(fontSize, .bold))
            .foregroundColor(textColor)
            .multilineTextAlignment(.center)
            .lineLimit(nil)
            .fixedSize()
            .frame(width: size.width, height: size.height)
            .background(shape.fill(fill))
            .overlay(shape.stroke(border, lineWidth: scrub.touched ? 1 : 0.7))
    }
}

/// Floating cream time chip above row 1, centered on the hairline and kept 30 pt from the edges.
struct WeekTimeChipRow: View {
    let leftWidth: CGFloat
    let padL: CGFloat
    let padR: CGFloat
    let step: Int

    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        GeometryReader { geo in
            if let scrub = model.weekScrub {
                chip(hour: UILogicWeekGesture.snap(hour: scrub.hour, step: step), width: geo.size.width)
                    .position(x: chipX(hour: scrub.hour, width: geo.size.width), y: geo.size.height / 2)
            }
        }
        .frame(height: metrics.timeChipH)
        .contentShape(Rectangle())
        .onTapGesture { model.clearWeekScrub() }
    }

    private func chipX(hour: Int, width: CGFloat) -> CGFloat {
        let hairX = UILogicWeekGesture.hairlineX(
            hour: hour, step: step,
            plotLeft: Double(leftWidth + padL), plotRight: Double(width - padR)
        )
        return CGFloat(UILogicWeekReadout.chipCenterX(hairlineX: hairX, totalWidth: Double(width)))
    }

    /// Shows the snapped hour (the START of the 3-hour block on Waves; a range such as
    /// "3:00–6:00p" does not fit the chip). Label = visible text, value = spoken hour.
    private func chip(hour: Int, width: CGFloat) -> some View {
        let visible = UILogicUnits.chipClock(hour: hour)
        return Text(visible)
            .font(SamaraFont.num(metrics.readoutFont, .bold))
            .foregroundColor(Palette.night)
            .fixedSize()
            .padding(.horizontal, 7)
            .padding(.vertical, 1)
            .background(Capsule().fill(Palette.cream))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(visible)
            .accessibilityValue(UILogicUnits.spokenHour(hour))
            .accessibilityIdentifier("week-time-chip")
    }
}
