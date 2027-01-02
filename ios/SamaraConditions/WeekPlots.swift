import SamaraCore
import SwiftUI

// Static per-row Week plots (spec section 3). Each is an Equatable view drawn in one Canvas, so a
// scrub change (which re-renders WeekView) skips these entirely; the hairline and pills live in
// WeekScrubLayer.swift.

/// Shared drawing helpers for the Week Canvas plots.
enum WeekPlotInk {
    static let gridColor = Color.white.opacity(0.08)
    static let baselineColor = Color(hex: 0x8A7B64).opacity(0.55)

    static func tickText(_ text: String, size: CGFloat, color: Color) -> Text {
        Text(text).font(SamaraFont.num(size, .semibold)).foregroundColor(color)
    }

    static func hLine(_ context: inout GraphicsContext, y: CGFloat, from x0: CGFloat, to x1: CGFloat,
                      color: Color, width: CGFloat) {
        var path = Path()
        path.move(to: CGPoint(x: x0, y: y))
        path.addLine(to: CGPoint(x: x1, y: y))
        context.stroke(path, with: .color(color), lineWidth: width)
    }

    /// Sunset mark: 1 pt dashed gold, ~60% opacity. No sunrise line, no now line (spec section 3).
    static func sunset(_ context: inout GraphicsContext, hour: Double, left: CGFloat, width: CGFloat,
                       top: CGFloat, bottom: CGFloat) {
        guard hour > 0, hour < 24 else { return }
        let x = left + width * CGFloat(hour / 24)
        var path = Path()
        path.move(to: CGPoint(x: x, y: top))
        path.addLine(to: CGPoint(x: x, y: bottom))
        let style = StrokeStyle(lineWidth: 1, lineCap: .butt, dash: [2.5, 2])
        context.stroke(path, with: .color(Palette.nowGold.opacity(0.6)), style: style)
    }

    /// Top and bottom tick labels of one gutter. `trailingAt` draws right-aligned (left gutter);
    /// otherwise left-aligned from `x` (right gutter).
    static func ticks(_ context: inout GraphicsContext, top: String, bottom: String, x: CGFloat,
                      topY: CGFloat, bottomY: CGFloat, height: CGFloat, size: CGFloat, color: Color,
                      rightAligned: Bool) {
        let half = size * 0.62
        let yTop = max(topY, half)
        let yBottom = min(bottomY, height - half)
        let anchor: UnitPoint = rightAligned ? .trailing : .leading
        context.draw(tickText(top, size: size, color: color), at: CGPoint(x: x, y: yTop), anchor: anchor)
        context.draw(tickText(bottom, size: size, color: color), at: CGPoint(x: x, y: yBottom), anchor: anchor)
    }

    /// Polyline through hourly values at hour-column centers; breaks at missing hours.
    static func hourlyPath(_ values: [Double?], left: CGFloat, width: CGFloat,
                           y: (Double) -> CGFloat) -> Path {
        var path = Path()
        var open = false
        let count = min(values.count, 24)
        for index in 0..<count {
            guard let value = values[index] else {
                open = false
                continue
            }
            let x = left + width * (CGFloat(index) + 0.5) / 24
            let point = CGPoint(x: x, y: y(value))
            if open {
                path.addLine(to: point)
            } else {
                path.move(to: point)
                open = true
            }
        }
        return path
    }
}

// MARK: - Waves

struct WeekWavesPlot: View, Equatable {
    let blocks: [WeekBlockVM]
    /// 24 hourly kJ values (true values; drawing clamps to the fixed scale).
    let kjHours: [Double?]
    let sunsetHour: Double
    let feetTop: Double
    let padL: CGFloat
    let padR: CGFloat
    let tickFont: CGFloat

    var body: some View {
        Canvas { context, size in
            draw(&context, size: size)
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        let left = padL
        let right = size.width - padR
        let top: CGFloat = 4
        let bottom = size.height - 6
        let width = max(right - left, 1)
        let height = max(bottom - top, 1)
        let kjTop = UILogicKjScale.scaleMax

        WeekPlotInk.hLine(&context, y: top + height / 2, from: left, to: right,
                          color: WeekPlotInk.gridColor, width: 0.7)

        // Eight 3-hour break-distance bars from the 0 ft line.
        let slot = width / 8
        for (index, block) in blocks.prefix(8).enumerated() {
            let x = left + CGFloat(index) * slot + 1.5
            let barWidth = max(slot - 3, 1)
            drawBar(&context, block: block, x: x, barWidth: barWidth, bottom: bottom, height: height)
        }

        WeekPlotInk.hLine(&context, y: bottom, from: left, to: right,
                          color: WeekPlotInk.baselineColor, width: 1)

        WeekPlotInk.sunset(&context, hour: sunsetHour, left: left, width: width, top: top - 2, bottom: bottom)

        // Plain kJ line on the fixed right scale; values above it run flat along the top edge.
        let line = WeekPlotInk.hourlyPath(kjHours, left: left, width: width) { value in
            bottom - height * CGFloat(UILogicKjScale.fraction(value, top: kjTop))
        }
        let lineStyle = StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
        context.stroke(line, with: .color(Palette.weekKjLine), style: lineStyle)

        // Cap label with the true value at the peak hour (never silently clipped).
        if let cap = UILogicKjScale.capHour(values: kjHours, top: kjTop),
           let label = UILogicKjScale.capLabel(peak: cap.value, top: kjTop) {
            let rawX = left + width * (CGFloat(cap.hour) + 0.5) / 24
            let capX = min(max(rawX, left + 24), right - 24)
            let text = WeekPlotInk.tickText(label, size: tickFont, color: Palette.weekKjLine)
            context.draw(text, at: CGPoint(x: capX, y: top + tickFont * 0.62), anchor: .center)
        }

        WeekPlotInk.ticks(&context, top: UILogicWeekReadout.feetTopTick(feetTop),
                          bottom: UILogicWeekReadout.bottomTick, x: left - 4, topY: top + 4,
                          bottomY: bottom, height: size.height, size: tickFont,
                          color: Palette.axisBreak, rightAligned: true)
        WeekPlotInk.ticks(&context, top: UILogicKjScale.weekTopTickLabel,
                          bottom: UILogicWeekReadout.bottomTick, x: right + 4, topY: top + 4,
                          bottomY: bottom, height: size.height, size: tickFont,
                          color: Palette.weekKjLine, rightAligned: false)
    }

    private func drawBar(_ context: inout GraphicsContext, block: WeekBlockVM, x: CGFloat,
                         barWidth: CGFloat, bottom: CGFloat, height: CGFloat) {
        guard let kind = block.breaker else {
            guard let feet = block.breakFt else { return }
            let rect = barRect(feet: feet, x: x, barWidth: barWidth, bottom: bottom, height: height)
            context.fill(Path(roundedRect: rect, cornerRadius: 1.8), with: .color(Palette.breaker(nil)))
            return
        }
        switch kind {
        case .flat:
            // No bar: a thin 2 pt tick on the 0 ft line.
            let tick = CGRect(x: x, y: bottom - 2, width: barWidth, height: 2)
            context.fill(Path(tick), with: .color(Palette.breaker(.flat)))
        case .spilling, .plunging, .shoreDump, .surging:
            guard let feet = block.breakFt else { return }
            let rect = barRect(feet: feet, x: x, barWidth: barWidth, bottom: bottom, height: height)
            let shape = Path(roundedRect: rect, cornerRadius: 1.8)
            context.fill(shape, with: .color(Palette.breaker(kind).opacity(0.72)))
            if kind == .surging { hatch(&context, clip: shape, rect: rect) }
        }
    }

    private func barRect(feet: Double, x: CGFloat, barWidth: CGFloat, bottom: CGFloat, height: CGFloat) -> CGRect {
        let fraction = min(max(feet, 0), feetTop) / max(feetTop, 1)
        let barHeight = height * CGFloat(fraction)
        return CGRect(x: x, y: bottom - barHeight, width: barWidth, height: barHeight)
    }

    /// 45° diagonal hatch for surging bars.
    private func hatch(_ context: inout GraphicsContext, clip: Path, rect: CGRect) {
        var inner = context
        inner.clip(to: clip)
        var lines = Path()
        var offset: CGFloat = -rect.height
        while offset < rect.width {
            lines.move(to: CGPoint(x: rect.minX + offset, y: rect.maxY))
            lines.addLine(to: CGPoint(x: rect.minX + offset + rect.height, y: rect.minY))
            offset += 5
        }
        inner.stroke(lines, with: .color(Palette.night.opacity(0.45)), lineWidth: 1)
    }
}

// MARK: - Heat

struct WeekHeatPlot: View, Equatable {
    let sun: [Double?]
    let shade: [Double?]
    let sunsetHour: Double
    let domainTop: Double
    let padL: CGFloat
    let padR: CGFloat
    let tickFont: CGFloat

    var body: some View {
        Canvas { context, size in
            draw(&context, size: size)
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        let left = padL
        let right = size.width - padR
        let top: CGFloat = 3
        let bottom = size.height - 5
        let width = max(right - left, 1)
        let height = max(bottom - top, 1)
        let low = UILogicWeekReadout.heatDomainLow
        let span = max(domainTop - low, 1)

        func y(_ value: Double) -> CGFloat {
            let clamped = min(max(value, low), domainTop)
            return bottom - height * CGFloat((clamped - low) / span)
        }

        WeekPlotInk.hLine(&context, y: y(28), from: left, to: right, color: WeekPlotInk.gridColor, width: 0.7)

        // Sun WBGT dome: one column per hour, each column split at the band edges and colored by band.
        let slot = width / 24
        let count = min(sun.count, 24)
        for index in 0..<count {
            guard let value = sun[index] else { continue }
            let x = left + CGFloat(index) * slot
            drawColumn(&context, value: value, x: x, columnWidth: max(slot - 0.4, 0.5), y: y)
        }

        WeekPlotInk.hLine(&context, y: bottom, from: left, to: right, color: WeekPlotInk.baselineColor, width: 1)
        WeekPlotInk.sunset(&context, hour: sunsetHour, left: left, width: width, top: top - 1, bottom: bottom)

        // Shade WBGT as a dashed line.
        let shadePath = WeekPlotInk.hourlyPath(shade, left: left, width: width, y: y)
        let dashed = StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round, dash: [3, 2])
        context.stroke(shadePath, with: .color(Palette.wbgtShade.opacity(0.9)), style: dashed)

        WeekPlotInk.ticks(&context, top: UILogicWeekReadout.heatTick(UILogicWeekReadout.heatTickHigh),
                          bottom: UILogicWeekReadout.heatTick(UILogicWeekReadout.heatTickLow),
                          x: left - 3, topY: y(UILogicWeekReadout.heatTickHigh),
                          bottomY: y(UILogicWeekReadout.heatTickLow), height: size.height,
                          size: tickFont, color: Palette.axisBreak, rightAligned: true)
    }

    private func drawColumn(_ context: inout GraphicsContext, value: Double, x: CGFloat, columnWidth: CGFloat,
                            y: (Double) -> CGFloat) {
        let edges = UILogicWeekReadout.wbgtBandEdges
        var lower = UILogicWeekReadout.heatDomainLow
        for band in 0..<Palette.wbgt.count {
            let upperEdge = band < edges.count ? edges[band] : domainTop
            let segmentTop = min(value, upperEdge)
            if segmentTop > lower {
                let yTop = y(segmentTop)
                let yBottom = y(lower)
                let rect = CGRect(x: x, y: yTop, width: columnWidth, height: max(yBottom - yTop, 0))
                context.fill(Path(rect), with: .color(Palette.wbgt[band].opacity(0.92)))
            }
            if value <= upperEdge { break }
            lower = upperEdge
        }
    }
}

// MARK: - Rain · UV

struct WeekRainPlot: View, Equatable {
    let cloud: [Double?]
    let rain: [Double?]
    let uv: [Double?]
    let sunsetHour: Double
    let uvTop: Double
    let padL: CGFloat
    let padR: CGFloat
    let tickFont: CGFloat

    var body: some View {
        Canvas { context, size in
            draw(&context, size: size)
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        let left = padL
        let right = size.width - padR
        let top: CGFloat = 4
        let bottom = size.height - 5
        let width = max(right - left, 1)
        let height = max(bottom - top, 1)

        func yPercent(_ value: Double) -> CGFloat {
            bottom - height * CGFloat(min(max(value, 0), 100) / 100)
        }

        WeekPlotInk.hLine(&context, y: yPercent(50), from: left, to: right, color: WeekPlotInk.gridColor, width: 0.7)

        // 24 cloud bars with the rain-chance share drawn over them.
        let slot = width / 24
        let barWidth = max(slot - 1.6, 0.5)
        for index in 0..<24 {
            let x = left + CGFloat(index) * slot + 0.8
            if index < cloud.count, let value = cloud[index] {
                let yTop = yPercent(value)
                let rect = CGRect(x: x, y: yTop, width: barWidth, height: bottom - yTop)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.2), with: .color(Palette.cloudBar.opacity(0.8)))
            }
            if index < rain.count, let value = rain[index], value > 0 {
                let yTop = yPercent(value)
                let rect = CGRect(x: x, y: yTop, width: barWidth, height: bottom - yTop)
                context.fill(Path(roundedRect: rect, cornerRadius: 1.2), with: .color(Palette.rainBar.opacity(0.9)))
            }
        }

        WeekPlotInk.hLine(&context, y: bottom, from: left, to: right, color: WeekPlotInk.baselineColor, width: 1)
        WeekPlotInk.sunset(&context, hour: sunsetHour, left: left, width: width, top: top - 2, bottom: bottom)

        let scaleTop = max(uvTop, 1)
        let uvPath = WeekPlotInk.hourlyPath(uv, left: left, width: width) { value in
            bottom - height * CGFloat(min(max(value, 0), scaleTop) / scaleTop)
        }
        let uvStyle = StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round)
        context.stroke(uvPath, with: .color(Palette.uv), style: uvStyle)

        WeekPlotInk.ticks(&context, top: UILogicWeekReadout.percentTopTick, bottom: UILogicWeekReadout.bottomTick,
                          x: left - 4, topY: top + 4, bottomY: bottom, height: size.height, size: tickFont,
                          color: Palette.axisBreak, rightAligned: true)
        WeekPlotInk.ticks(&context, top: UILogicWeekReadout.uvTopTick(uvTop), bottom: UILogicWeekReadout.bottomTick,
                          x: right + 4, topY: top + 4, bottomY: bottom, height: size.height, size: tickFont,
                          color: Palette.uv, rightAligned: false)
    }
}
