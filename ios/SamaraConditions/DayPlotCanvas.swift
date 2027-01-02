// DayPlotCanvas.swift
//
// Canvas layers of the Day plot stack (Job B, loop 5.01b). Static layers are Equatable views
// fed plain view-model values, so a scrub change only redraws the cheap scrub overlays.
// All geometry comes from `UILogicDayPlot` (unit tested in SamaraCore).

import SamaraCore
import SwiftUI

// MARK: - Shared geometry

/// One x geometry for every plot and the time axis (same gutters → 1:1 scrub alignment).
struct DayPlotGeometry: Equatable {
    var width: CGFloat
    var padL: CGFloat
    var padR: CGFloat

    func x(_ hour: Double) -> CGFloat {
        CGFloat(UILogicDayPlot.x(hour: hour, totalWidth: Double(width), padL: Double(padL), padR: Double(padR)))
    }

    /// Centre of hour slot `hour` (h + 0.5).
    func slotCenter(_ hour: Int) -> CGFloat {
        CGFloat(UILogicDayPlot.slotCenterX(hour: hour, totalWidth: Double(width), padL: Double(padL), padR: Double(padR)))
    }

    var slotWidth: CGFloat {
        CGFloat(UILogicDayPlot.slotWidth(totalWidth: Double(width), padL: Double(padL), padR: Double(padR)))
    }

    var plotMinX: CGFloat { padL }
    var plotMaxX: CGFloat { max(padL, width - padR) }

    func hour(atX x: CGFloat) -> Int {
        UILogicDayPlot.hour(x: Double(x), totalWidth: Double(width), padL: Double(padL), padR: Double(padR))
    }
}

// MARK: - Drawing helpers

enum DayPlotDraw {
    enum Side { case left, right }

    static let gridColor = Color.white
    static let waterlineColor = Color(hex: 0x8A7B64)

    static var top: CGFloat { CGFloat(UILogicDayPlot.plotInsetTop) }

    static func bottom(_ height: CGFloat) -> CGFloat {
        height - CGFloat(UILogicDayPlot.plotInsetBottom)
    }

    static func y(_ value: Double, axis: UILogicDayPlot.Axis, height: CGFloat) -> CGFloat {
        CGFloat(UILogicDayPlot.y(value: value, lower: axis.lower, upper: axis.upper, height: Double(height)))
    }

    static func tickText(_ string: String, size: CGFloat, color: Color) -> Text {
        Text(string).font(SamaraFont.num(size, .semibold)).foregroundColor(color)
    }

    /// Sunrise–sunset shading, gold at 6 %.
    static func daylight(_ context: inout GraphicsContext, geo: DayPlotGeometry, size: CGSize, sunrise: Double, sunset: Double) {
        guard sunrise.isFinite, sunset.isFinite, sunset > sunrise else { return }
        let x0: CGFloat = geo.x(max(0, sunrise))
        let x1: CGFloat = geo.x(min(24, sunset))
        let rect = CGRect(x: x0, y: 0, width: max(0, x1 - x0), height: size.height)
        context.fill(Path(rect), with: .color(Palette.nowGold.opacity(0.06)))
    }

    static func hLine(_ context: inout GraphicsContext, y: CGFloat, from x0: CGFloat, to x1: CGFloat, color: Color, width: CGFloat) {
        var path = Path()
        path.move(to: CGPoint(x: x0, y: y))
        path.addLine(to: CGPoint(x: x1, y: y))
        context.stroke(path, with: .color(color), lineWidth: width)
    }

    static func vLine(_ context: inout GraphicsContext, x: CGFloat, height: CGFloat, color: Color, width: CGFloat) {
        var path = Path()
        path.move(to: CGPoint(x: x, y: 0))
        path.addLine(to: CGPoint(x: x, y: height))
        context.stroke(path, with: .color(color), lineWidth: width)
    }

    /// Tick labels (unit on the top tick, from `UILogicUnits` via `UILogicDayPlot`), optionally
    /// with gridlines. Left labels right-align in the left gutter, right labels left-align.
    static func ticks(
        _ context: inout GraphicsContext, geo: DayPlotGeometry, size: CGSize,
        axis: UILogicDayPlot.Axis, side: Side, color: Color, fontSize: CGFloat, grid: Bool
    ) {
        for (index, value) in axis.ticks.enumerated() {
            let yValue: CGFloat = y(value, axis: axis, height: size.height)
            if grid {
                let opacity: Double = index == 0 ? 0.15 : 0.09
                hLine(&context, y: yValue, from: geo.plotMinX, to: geo.plotMaxX,
                      color: gridColor.opacity(opacity), width: 0.8)
            }
            guard axis.labels.indices.contains(index) else { continue }
            let text = tickText(axis.labels[index], size: fontSize, color: color)
            switch side {
            case .left:
                context.draw(text, at: CGPoint(x: geo.plotMinX - 3, y: yValue), anchor: .trailing)
            case .right:
                context.draw(text, at: CGPoint(x: geo.plotMaxX + 3, y: yValue), anchor: .leading)
            }
        }
    }

    /// Gold 1 pt 48 % now pinstripe (Today only; caller passes nil otherwise).
    static func nowLine(_ context: inout GraphicsContext, geo: DayPlotGeometry, size: CGSize, hour: Double?) {
        guard let hour, hour.isFinite else { return }
        vLine(&context, x: geo.x(min(max(hour, 0), 24)), height: size.height,
              color: Palette.nowGold.opacity(0.48), width: 1)
    }

    static func dot(_ context: inout GraphicsContext, center: CGPoint, radius: CGFloat, fill: Color, stroke: Color, lineWidth: CGFloat) {
        let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
        let path = Path(ellipseIn: rect)
        context.fill(path, with: .color(fill))
        context.stroke(path, with: .color(stroke), lineWidth: lineWidth)
    }

    /// Consecutive runs of non-nil values.
    static func runs(_ values: [Double?]) -> [Range<Int>] {
        var result: [Range<Int>] = []
        var start: Int?
        for index in values.indices {
            if values[index] != nil {
                if start == nil { start = index }
            } else if let begin = start {
                result.append(begin..<index)
                start = nil
            }
        }
        if let begin = start { result.append(begin..<values.count) }
        return result
    }

    /// Line through the slot centres of one run, extended flat to the run's outer slot edges
    /// (matches the WBGT columns exactly).
    static func slotLinePoints(_ values: [Double?], run: Range<Int>, geo: DayPlotGeometry, axis: UILogicDayPlot.Axis, height: CGFloat) -> [CGPoint] {
        var points: [CGPoint] = []
        for index in run {
            guard let value = values[index] else { continue }
            let yValue: CGFloat = y(value, axis: axis, height: height)
            if index == run.lowerBound {
                points.append(CGPoint(x: geo.x(Double(index)), y: yValue))
            }
            points.append(CGPoint(x: geo.slotCenter(index), y: yValue))
            if index == run.upperBound - 1 {
                points.append(CGPoint(x: geo.x(Double(index + 1)), y: yValue))
            }
        }
        return points
    }

    static func polyline(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        for point in points.dropFirst() { path.addLine(to: point) }
        return path
    }

    /// Catmull-Rom through the points; control points are clamped to each segment's y-span so
    /// the curve never overshoots (no UV dips under 0, no phantom tide peaks).
    static func smooth(_ points: [CGPoint]) -> Path {
        var path = Path()
        guard let first = points.first else { return path }
        path.move(to: first)
        guard points.count > 1 else { return path }
        for index in 0..<(points.count - 1) {
            let p0: CGPoint = points[max(index - 1, 0)]
            let p1: CGPoint = points[index]
            let p2: CGPoint = points[index + 1]
            let p3: CGPoint = points[min(index + 2, points.count - 1)]
            let low: CGFloat = min(p1.y, p2.y)
            let high: CGFloat = max(p1.y, p2.y)
            let c1y: CGFloat = min(max(p1.y + (p2.y - p0.y) / 6, low), high)
            let c2y: CGFloat = min(max(p2.y - (p3.y - p1.y) / 6, low), high)
            let c1 = CGPoint(x: p1.x + (p2.x - p0.x) / 6, y: c1y)
            let c2 = CGPoint(x: p2.x - (p3.x - p1.x) / 6, y: c2y)
            path.addCurve(to: p2, control1: c1, control2: c2)
        }
        return path
    }

    /// Cloud (or rain) bar of slot `hour`, from the 0 % line up to `pct`.
    static func percentBarRect(hour: Int, pct: Double, geo: DayPlotGeometry, axis: UILogicDayPlot.Axis, height: CGFloat) -> CGRect {
        let bottomY: CGFloat = y(axis.lower, axis: axis, height: height)
        let topY: CGFloat = y(pct, axis: axis, height: height)
        let barHeight: CGFloat = max(2.5, bottomY - topY)
        let barWidth: CGFloat = max(2.5, geo.slotWidth - 2.4)
        return CGRect(x: geo.x(Double(hour)) + 1.2, y: bottomY - barHeight, width: barWidth, height: barHeight)
    }

    /// Break bar of slot `hour`, from the 0 ft waterline up to `feet`.
    static func breakBarRect(hour: Int, feet: Double, geo: DayPlotGeometry, axis: UILogicDayPlot.Axis, height: CGFloat) -> CGRect {
        let bottomY: CGFloat = y(0, axis: axis, height: height)
        let topY: CGFloat = y(feet, axis: axis, height: height)
        let barHeight: CGFloat = max(3, bottomY - topY)
        let barWidth: CGFloat = max(2.8, geo.slotWidth - 2.8)
        return CGRect(x: geo.x(Double(hour)) + 1.4, y: bottomY - barHeight, width: barWidth, height: barHeight)
    }

    /// Hourly tide points at the true clock time (h:00), with the H/L marks merged in so the
    /// curve peaks where the pills say.
    static func tidePoints(_ tides: [Double?], marks: [TideMarkVM], run: Range<Int>, geo: DayPlotGeometry, axis: UILogicDayPlot.Axis, height: CGFloat) -> [CGPoint] {
        var samples: [(hour: Double, ft: Double)] = []
        for index in run {
            if let value = tides[index] { samples.append((hour: Double(index), ft: value)) }
        }
        let first = Double(run.lowerBound)
        let last = Double(run.upperBound - 1)
        for mark in marks where mark.hour > first && mark.hour < last && mark.ft.isFinite {
            let tooClose = samples.contains { abs($0.hour - mark.hour) < 0.05 }
            if !tooClose { samples.append((hour: mark.hour, ft: mark.ft)) }
        }
        samples.sort { $0.hour < $1.hour }
        return samples.map { sample in
            CGPoint(x: geo.x(sample.hour), y: y(sample.ft, axis: axis, height: height))
        }
    }
}

// MARK: - Static layers (Equatable: skipped while only the scrub changes)

struct DayPlotCloudsLayer: View, Equatable {
    let geo: DayPlotGeometry
    let cloud: [Double?]
    let rain: [Double?]
    let uv: [Double?]
    let cloudAxis: UILogicDayPlot.Axis
    let uvAxis: UILogicDayPlot.Axis
    let sunrise: Double
    let sunset: Double
    let nowHour: Double?
    let tickFont: CGFloat

    var body: some View {
        Canvas { context, size in
            draw(&context, size: size)
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        DayPlotDraw.daylight(&context, geo: geo, size: size, sunrise: sunrise, sunset: sunset)
        DayPlotDraw.ticks(&context, geo: geo, size: size, axis: cloudAxis, side: .left,
                          color: Palette.tick, fontSize: tickFont, grid: true)
        DayPlotDraw.ticks(&context, geo: geo, size: size, axis: uvAxis, side: .right,
                          color: Palette.uv, fontSize: tickFont, grid: false)
        for hour in 0..<min(24, cloud.count) {
            guard let pct = cloud[hour] else { continue }
            let rect = DayPlotDraw.percentBarRect(hour: hour, pct: pct, geo: geo, axis: cloudAxis, height: size.height)
            context.fill(Path(roundedRect: rect, cornerRadius: 1.6), with: .color(Palette.cloudBar.opacity(0.72)))
        }
        for hour in 0..<min(24, rain.count) {
            guard let pct = rain[hour], pct > 0 else { continue }
            let rect = DayPlotDraw.percentBarRect(hour: hour, pct: pct, geo: geo, axis: cloudAxis, height: size.height)
            context.fill(Path(roundedRect: rect, cornerRadius: 1.6), with: .color(Palette.rainBar.opacity(0.8)))
        }
        for run in DayPlotDraw.runs(uv) {
            let points = DayPlotDraw.slotLinePoints(uv, run: run, geo: geo, axis: uvAxis, height: size.height)
            context.stroke(DayPlotDraw.smooth(points), with: .color(Palette.uv),
                           style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
        }
        DayPlotDraw.nowLine(&context, geo: geo, size: size, hour: nowHour)
    }
}

struct DayPlotWBGTLayer: View, Equatable {
    let geo: DayPlotGeometry
    let sun: [Double?]
    let shade: [Double?]
    let axis: UILogicDayPlot.Axis
    let sunrise: Double
    let sunset: Double
    let nowHour: Double?
    let tickFont: CGFloat

    var body: some View {
        Canvas { context, size in
            draw(&context, size: size)
        }
    }

    private func bandColor(_ value: Double) -> Color {
        let index = UILogicDayPlot.wbgtBandIndex(sunC: value)
        return Palette.wbgt.indices.contains(index) ? Palette.wbgt[index] : Palette.muted
    }

    /// Value at the left edge of slot `hour`: midpoint with the previous slot when it exists.
    private func edgeValue(_ hour: Int, own: Double) -> Double {
        guard hour > 0, hour - 1 < sun.count, let previous = sun[hour - 1] else { return own }
        return (previous + own) / 2
    }

    private func rightEdgeValue(_ hour: Int, own: Double) -> Double {
        guard hour + 1 < sun.count, let next = sun[hour + 1] else { return own }
        return (next + own) / 2
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        DayPlotDraw.daylight(&context, geo: geo, size: size, sunrise: sunrise, sunset: sunset)
        DayPlotDraw.ticks(&context, geo: geo, size: size, axis: axis, side: .left,
                          color: Palette.tick, fontSize: tickFont, grid: true)
        let bottomY: CGFloat = DayPlotDraw.bottom(size.height)
        for hour in 0..<min(24, sun.count) {
            guard let value = sun[hour] else { continue }
            let left: CGFloat = geo.x(Double(hour))
            let right: CGFloat = geo.x(Double(hour + 1))
            let center: CGFloat = geo.slotCenter(hour)
            var column = Path()
            column.move(to: CGPoint(x: left, y: bottomY))
            column.addLine(to: CGPoint(x: left, y: DayPlotDraw.y(edgeValue(hour, own: value), axis: axis, height: size.height)))
            column.addLine(to: CGPoint(x: center, y: DayPlotDraw.y(value, axis: axis, height: size.height)))
            column.addLine(to: CGPoint(x: right, y: DayPlotDraw.y(rightEdgeValue(hour, own: value), axis: axis, height: size.height)))
            column.addLine(to: CGPoint(x: right, y: bottomY))
            column.closeSubpath()
            context.fill(column, with: .color(bandColor(value).opacity(0.9)))
        }
        for run in DayPlotDraw.runs(sun) {
            let points = DayPlotDraw.slotLinePoints(sun, run: run, geo: geo, axis: axis, height: size.height)
            context.stroke(DayPlotDraw.polyline(points), with: .color(Palette.wbgtSun),
                           style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
        }
        for run in DayPlotDraw.runs(shade) {
            let points = DayPlotDraw.slotLinePoints(shade, run: run, geo: geo, axis: axis, height: size.height)
            context.stroke(DayPlotDraw.polyline(points), with: .color(Palette.wbgtShade.opacity(0.9)),
                           style: StrokeStyle(lineWidth: 1.1, dash: [3, 2.5]))
        }
        DayPlotDraw.nowLine(&context, geo: geo, size: size, hour: nowHour)
    }
}

struct DayPlotEnergyLayer: View, Equatable {
    let geo: DayPlotGeometry
    let kj: [Double?]
    let axis: UILogicDayPlot.Axis
    let cap: UILogicDayPlot.KjCap?
    let waveFeedDown: Bool
    let sunrise: Double
    let sunset: Double
    let nowHour: Double?
    let tickFont: CGFloat

    var body: some View {
        Canvas { context, size in
            draw(&context, size: size)
        }
        .opacity(waveFeedDown ? 0.45 : 1)
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        DayPlotDraw.daylight(&context, geo: geo, size: size, sunrise: sunrise, sunset: sunset)
        let tickColor: Color = waveFeedDown ? Palette.muted : Palette.kjLine
        DayPlotDraw.ticks(&context, geo: geo, size: size, axis: axis, side: .left,
                          color: tickColor, fontSize: tickFont, grid: true)
        DayPlotDraw.nowLine(&context, geo: geo, size: size, hour: nowHour)
        guard !waveFeedDown else { return }
        let bottomY: CGFloat = DayPlotDraw.bottom(size.height)
        let fill = Gradient(colors: [Palette.kjLine.opacity(0.22), Palette.kjLine.opacity(0.01)])
        for run in DayPlotDraw.runs(kj) {
            let points = DayPlotDraw.slotLinePoints(kj, run: run, geo: geo, axis: axis, height: size.height)
            guard let first = points.first, let last = points.last else { continue }
            var area = DayPlotDraw.polyline(points)
            area.addLine(to: CGPoint(x: last.x, y: bottomY))
            area.addLine(to: CGPoint(x: first.x, y: bottomY))
            area.closeSubpath()
            context.fill(area, with: .linearGradient(fill, startPoint: CGPoint(x: 0, y: DayPlotDraw.top),
                                                     endPoint: CGPoint(x: 0, y: bottomY)))
            context.stroke(DayPlotDraw.polyline(points), with: .color(Palette.kjLine),
                           style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
        }
        if let cap {
            // Rev 2b: values above UILogicKjScale.scaleMax clamp to the top edge (the y mapping
            // clamps); the true peak is written here in the kJ cap color, never a danger hue.
            let text = DayPlotDraw.tickText(cap.label, size: tickFont, color: Palette.weekKjLine)
            let width: CGFloat = CGFloat(cap.label.count) * tickFont * 0.62 + 4
            let centerX = CGFloat(UILogicDayPlot.clampedCenterX(
                Double(geo.slotCenter(cap.hour)), width: Double(width),
                minX: Double(geo.plotMinX), maxX: Double(geo.plotMaxX)
            ))
            context.draw(text, at: CGPoint(x: centerX, y: DayPlotDraw.top + 2), anchor: .top)
        }
    }
}

struct DayPlotBreakLayer: View, Equatable {
    let geo: DayPlotGeometry
    let hours: [PinHourVM]
    let tides: [Double?]
    let marks: [TideMarkVM]
    let breakAxis: UILogicDayPlot.Axis
    let tideAxis: UILogicDayPlot.Axis
    let waveFeedDown: Bool
    let sunrise: Double
    let sunset: Double
    let nowHour: Double?
    let tickFont: CGFloat

    var body: some View {
        Canvas { context, size in
            draw(&context, size: size)
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        DayPlotDraw.daylight(&context, geo: geo, size: size, sunrise: sunrise, sunset: sunset)
        let breakTickColor: Color = waveFeedDown ? Palette.muted.opacity(0.6) : Palette.axisBreak
        DayPlotDraw.ticks(&context, geo: geo, size: size, axis: breakAxis, side: .left,
                          color: breakTickColor, fontSize: tickFont, grid: true)
        DayPlotDraw.hLine(&context, y: DayPlotDraw.y(0, axis: breakAxis, height: size.height),
                          from: geo.plotMinX, to: geo.plotMaxX,
                          color: DayPlotDraw.waterlineColor.opacity(waveFeedDown ? 0.3 : 0.65), width: 1.2)
        DayPlotDraw.ticks(&context, geo: geo, size: size, axis: tideAxis, side: .right,
                          color: Palette.tide, fontSize: tickFont, grid: false)
        if !waveFeedDown {
            for hour in 0..<min(24, hours.count) {
                let entry = hours[hour]
                guard let feet = entry.breakP50 else { continue }
                drawBar(&context, hour: hour, feet: feet, breaker: entry.breaker, height: size.height)
            }
        }
        for run in DayPlotDraw.runs(tides) {
            let points = DayPlotDraw.tidePoints(tides, marks: marks, run: run, geo: geo, axis: tideAxis, height: size.height)
            context.stroke(DayPlotDraw.smooth(points), with: .color(Palette.tide.opacity(0.68)),
                           style: StrokeStyle(lineWidth: 1.6, dash: [4, 3]))
        }
        DayPlotDraw.nowLine(&context, geo: geo, size: size, hour: nowHour)
    }

    /// Spill / plunge / dump: solid bar. Surging: slate bar with a 45° hatch. Flat: no bar, a
    /// thin 2 pt tick on the 0 ft line.
    private func drawBar(_ context: inout GraphicsContext, hour: Int, feet: Double, breaker: BreakerKind?, height: CGFloat) {
        let color: Color = Palette.breaker(breaker)
        if breaker == .flat {
            DayPlotDraw.flatTick(&context, hour: hour, geo: geo, axis: breakAxis, height: height)
            return
        }
        let rect = DayPlotDraw.breakBarRect(hour: hour, feet: feet, geo: geo, axis: breakAxis, height: height)
        let opacity: Double = breaker == .shoreDump ? 0.92 : 0.74
        let path = Path(roundedRect: rect, cornerRadius: 2)
        context.fill(path, with: .color(color.opacity(opacity)))
        if breaker == .surging {
            DayPlotDraw.hatch(&context, clip: path, rect: rect)
        }
    }
}

extension DayPlotDraw {
    /// Flat hour: 2 pt tick on the 0 ft line, slot-wide.
    static func flatTick(_ context: inout GraphicsContext, hour: Int, geo: DayPlotGeometry, axis: UILogicDayPlot.Axis, height: CGFloat) {
        let zeroY: CGFloat = y(0, axis: axis, height: height)
        let x0: CGFloat = geo.x(Double(hour)) + 1.4
        let x1: CGFloat = x0 + max(2.8, geo.slotWidth - 2.8)
        hLine(&context, y: zeroY - 1, from: x0, to: x1, color: Palette.breakerFlat, width: 2)
    }

    /// Diagonal 45° hatch inside `clip` (surging bars).
    static func hatch(_ context: inout GraphicsContext, clip: Path, rect: CGRect) {
        var inner = context
        inner.clip(to: clip)
        var lines = Path()
        let spacing: CGFloat = 4
        var offset: CGFloat = -rect.height
        while offset < rect.width {
            lines.move(to: CGPoint(x: rect.minX + offset, y: rect.maxY))
            lines.addLine(to: CGPoint(x: rect.minX + offset + rect.height, y: rect.minY))
            offset += spacing
        }
        inner.stroke(lines, with: .color(Palette.night.opacity(0.55)), lineWidth: 1)
    }
}

// MARK: - Scrub overlay (redrawn on every hour change; a few strokes only)

struct DayPlotWhisker: Equatable {
    var x: CGFloat
    var topY: CGFloat
    var bottomY: CGFloat
    var label: String
    var labelRect: CGRect
    var fontSize: CGFloat
}

struct DayPlotScrubLayer: View {
    let x: CGFloat
    var highlightRect: CGRect? = nil
    /// When set, the highlighted bar is refilled at full opacity in this color.
    var highlightFill: Color? = nil
    var highlightCorner: CGFloat = 1.6
    var dot: CGPoint? = nil
    var dotRadius: CGFloat = 3.6
    var dotFill: Color = Palette.cream
    var dotStroke: Color = Palette.night
    var dotLineWidth: CGFloat = 1.3
    var whisker: DayPlotWhisker? = nil

    var body: some View {
        Canvas { context, size in
            draw(&context, size: size)
        }
        .allowsHitTesting(false)
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        if let rect = highlightRect {
            let path = Path(roundedRect: rect, cornerRadius: highlightCorner)
            if let fill = highlightFill { context.fill(path, with: .color(fill)) }
            context.stroke(path, with: .color(Palette.cream), lineWidth: 1.3)
        }
        if let whisker {
            drawWhisker(&context, whisker)
        }
        DayPlotDraw.vLine(&context, x: x, height: size.height, color: Palette.cream, width: 1.35)
        if let dot {
            DayPlotDraw.dot(&context, center: dot, radius: dotRadius, fill: dotFill, stroke: dotStroke, lineWidth: dotLineWidth)
        }
        if let whisker {
            let backing = Path(roundedRect: whisker.labelRect, cornerRadius: 3)
            context.fill(backing, with: .color(Palette.readoutGlass.opacity(0.93)))
            let text = DayPlotDraw.tickText(whisker.label, size: whisker.fontSize, color: Palette.cream)
            let center = CGPoint(x: whisker.labelRect.midX, y: whisker.labelRect.midY)
            context.draw(text, at: center, anchor: .center)
        }
    }

    private func drawWhisker(_ context: inout GraphicsContext, _ whisker: DayPlotWhisker) {
        let half: CGFloat = 3.2
        var path = Path()
        path.move(to: CGPoint(x: whisker.x, y: whisker.topY))
        path.addLine(to: CGPoint(x: whisker.x, y: whisker.bottomY))
        path.move(to: CGPoint(x: whisker.x - half, y: whisker.topY))
        path.addLine(to: CGPoint(x: whisker.x + half, y: whisker.topY))
        path.move(to: CGPoint(x: whisker.x - half, y: whisker.bottomY))
        path.addLine(to: CGPoint(x: whisker.x + half, y: whisker.bottomY))
        context.stroke(path, with: .color(Palette.cream), lineWidth: 1.4)
    }
}

// MARK: - Shared time axis

struct DayPlotTimeAxis: View {
    let geo: DayPlotGeometry
    let sunrise: Double
    let sunset: Double
    let nowHour: Double?
    let scrubHour: Int
    let fontSize: CGFloat

    var body: some View {
        Canvas { context, size in
            draw(&context, size: size)
        }
    }

    private func draw(_ context: inout GraphicsContext, size: CGSize) {
        let barY: CGFloat = size.height - 3.2
        let labelY: CGFloat = max(fontSize / 2, (barY - 3) / 2)
        for hour in stride(from: 0, through: 24, by: 3) {
            let text = Text(UILogicUnits.axisClock(hour: hour))
                .font(SamaraFont.num(fontSize, .medium))
                .foregroundColor(Palette.tick)
            let anchor: UnitPoint
            if hour == 0 {
                anchor = .leading
            } else if hour == 24 {
                anchor = .trailing
            } else {
                anchor = .center
            }
            context.draw(text, at: CGPoint(x: geo.x(Double(hour)), y: labelY), anchor: anchor)
        }
        let track = CGRect(x: geo.plotMinX, y: barY - 0.7, width: geo.plotMaxX - geo.plotMinX, height: 1.4)
        context.fill(Path(roundedRect: track, cornerRadius: 0.7), with: .color(Color(hex: 0x1E2B38)))
        if sunrise.isFinite, sunset.isFinite, sunset > sunrise {
            let x0: CGFloat = geo.x(max(0, sunrise))
            let x1: CGFloat = geo.x(min(24, sunset))
            let bar = CGRect(x: x0, y: barY - 1.15, width: max(0, x1 - x0), height: 2.3)
            context.fill(Path(roundedRect: bar, cornerRadius: 1.15), with: .color(Palette.nowGold))
        }
        if let nowHour, nowHour.isFinite {
            DayPlotDraw.dot(&context, center: CGPoint(x: geo.x(min(max(nowHour, 0), 24)), y: barY),
                            radius: 2.7, fill: Palette.nowGold, stroke: Palette.night, lineWidth: 1)
        }
        DayPlotDraw.dot(&context, center: CGPoint(x: geo.slotCenter(scrubHour), y: barY),
                        radius: 2.9, fill: Palette.cream, stroke: Palette.night, lineWidth: 1)
    }
}
