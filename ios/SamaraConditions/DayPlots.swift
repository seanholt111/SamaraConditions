// DayPlots.swift
//
// Day screen plot stack (Job B, loop 5.01b; spec sections 2, 4, 5, 10, 11):
// time chip · Clouds · Rain · UV · WBGT · Energy · Break + tide · shared time axis.
// Reads only view-model values (DayVM, PinVM, …) and AppModel. Every visible and spoken
// string comes from UILogicUnits / UILogicDayPlot / UILogicKjScale.

import SamaraCore
import SwiftUI
import UIKit

struct DayPlotsStack: View {
    let day: DayVM
    let pin: PinVM
    let kind: DayKind
    /// Clouds · Rain · UV, WBGT, Energy, Break + tide.
    let plotHeights: [CGFloat]

    @EnvironmentObject var model: AppModel
    @Environment(\.layoutMetrics) var metrics

    @State private var dragAxis: DragAxis = .undecided

    private enum DragAxis { case undecided, horizontal, vertical }
    private enum BadgeStyle { case none, full, compact }

    // MARK: Sizes

    private func plotHeight(_ index: Int) -> CGFloat {
        if plotHeights.indices.contains(index) { return max(0, plotHeights[index]) }
        let fallback: [CGFloat] = metrics.plotH
        return fallback.indices.contains(index) ? fallback[index] : 0
    }

    /// timeChipH + timeChipGap + 4 × plotHeaderH + Σ plotHeights + timeAxisH, no extra spacing.
    private var totalHeight: CGFloat {
        let plots: CGFloat = plotHeight(0) + plotHeight(1) + plotHeight(2) + plotHeight(3)
        let headers: CGFloat = metrics.plotHeaderH * 4
        return metrics.timeChipH + metrics.timeChipGap + headers + plots + metrics.timeAxisH
    }

    private var nowHour: Double? { kind == .today ? model.nowFractionalHour : nil }
    private var pinDay: PinDayVM { day.pin(pin.id) }
    private var waveDown: Bool { model.waveFeedDown }

    // MARK: Body

    var body: some View {
        GeometryReader { proxy in
            stack(geo: DayPlotGeometry(width: proxy.size.width, padL: metrics.padL, padR: metrics.padR))
        }
        .frame(maxWidth: .infinity)
        .frame(height: totalHeight)
        .sensoryFeedback(.selection, trigger: model.scrubHour)
    }

    private func stack(geo: DayPlotGeometry) -> some View {
        let hour: Int = model.effectiveHour
        return VStack(spacing: 0) {
            timeChip(geo: geo, hour: hour)
            Color.clear.frame(height: metrics.timeChipGap)
            scrubbable(plots(geo: geo, hour: hour), geo: geo)
            timeAxis(geo: geo, hour: hour)
        }
        .frame(width: geo.width, height: totalHeight, alignment: .top)
    }

    private func plots(geo: DayPlotGeometry, hour: Int) -> some View {
        VStack(spacing: 0) {
            cloudsRow(geo: geo, hour: hour)
            wbgtRow(geo: geo, hour: hour)
            energyRow(geo: geo, hour: hour)
            breakRow(geo: geo, hour: hour)
        }
    }

    // MARK: Time chip and axis

    private func timeChip(geo: DayPlotGeometry, hour: Int) -> some View {
        let centerX = CGFloat(UILogicDayPlot.chipCenterX(scrubX: Double(geo.slotCenter(hour)), totalWidth: Double(geo.width)))
        let chip: String = UILogicUnits.chipClock(hour: hour)
        return ZStack {
            Text(chip)
                .font(SamaraFont.num(metrics.pillFont, .heavy))
                .foregroundStyle(Palette.night)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 7)
                .frame(height: metrics.timeChipH)
                .background(Capsule().fill(Palette.cream))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text(chip))
                .accessibilityValue(Text(UILogicUnits.spokenHour(hour)))
                .accessibilityIdentifier("time-chip")
                .position(x: centerX, y: metrics.timeChipH / 2)
        }
        .frame(width: geo.width, height: metrics.timeChipH)
    }

    private func timeAxis(geo: DayPlotGeometry, hour: Int) -> some View {
        DayPlotTimeAxis(
            geo: geo, sunrise: day.sunriseHour, sunset: day.sunsetHour,
            nowHour: nowHour, scrubHour: hour, fontSize: metrics.timeAxisFont
        )
        .frame(width: geo.width, height: metrics.timeAxisH)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Time axis, midnight to midnight"))
        .accessibilityIdentifier("time-axis")
    }

    // MARK: Scrub gesture

    /// Default layout: one DragGesture(minimumDistance: 0) over the four plots (drags and taps).
    /// Accessibility layout (inside TodayView's vertical ScrollView): the drag only scrubs once the
    /// movement is mostly horizontal (|dx| > 1.2·|dy|, `UILogicDayLayout.dragScrubs`), and a
    /// vertical swipe must reach the ScrollView. On iOS 18+ a SwiftUI DragGesture on scroll
    /// content (even `.simultaneousGesture`) swallows the ScrollView's pan, which froze the AX3
    /// Day at the plots; there the scrub uses UIKit recognizers whose pan refuses to begin on a
    /// vertical movement, so UIScrollView's own pan takes the touch.
    @ViewBuilder
    private func scrubbable<Content: View>(_ content: Content, geo: DayPlotGeometry) -> some View {
        if metrics.isAccessibility {
            if #available(iOS 18.0, *) {
                content
                    .contentShape(Rectangle())
                    .gesture(DayScrubPanRecognizer { x in setScrub(x: x, geo: geo) })
                    .gesture(DayScrubTapRecognizer { x in setScrub(x: x, geo: geo) })
            } else {
                content
                    .contentShape(Rectangle())
                    .simultaneousGesture(axisLockedDrag(geo: geo))
                    .simultaneousGesture(tapToScrub(geo: geo))
            }
        } else {
            content
                .contentShape(Rectangle())
                .gesture(plainDrag(geo: geo))
        }
    }

    private func plainDrag(geo: DayPlotGeometry) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                setScrub(x: value.location.x, geo: geo)
            }
    }

    private func axisLockedDrag(geo: DayPlotGeometry) -> some Gesture {
        DragGesture(minimumDistance: 10)
            .onChanged { value in
                if dragAxis == .undecided {
                    let dx: CGFloat = abs(value.translation.width)
                    let dy: CGFloat = abs(value.translation.height)
                    dragAxis = UILogicDayLayout.dragScrubs(dx: Double(dx), dy: Double(dy)) ? .horizontal : .vertical
                }
                if dragAxis == .horizontal {
                    setScrub(x: value.location.x, geo: geo)
                }
            }
            .onEnded { _ in
                dragAxis = .undecided
            }
    }

    private func tapToScrub(geo: DayPlotGeometry) -> some Gesture {
        SpatialTapGesture()
            .onEnded { value in
                setScrub(x: value.location.x, geo: geo)
            }
    }

    private func setScrub(x: CGFloat, geo: DayPlotGeometry) {
        let hour: Int = geo.hour(atX: x)
        if model.scrubHour != hour { model.scrubHour = hour }
    }

    private func adjust(_ direction: AccessibilityAdjustmentDirection) {
        switch direction {
        case .increment:
            model.scrubHour = UILogicDayPlot.steppedHour(model.effectiveHour, by: 1)
        case .decrement:
            model.scrubHour = UILogicDayPlot.steppedHour(model.effectiveHour, by: -1)
        @unknown default:
            break
        }
    }

    // MARK: Row scaffolding

    private func spokenLabel(_ parts: [String]) -> String {
        parts.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Header + plot as ONE accessibility element: label = spoken summary, value = the visible
    /// header readout (so UI tests can read it), adjustable = scrub ±1 h.
    private func plotRow<Header: View, Plot: View>(
        id: String, label: String, value: String,
        @ViewBuilder header: () -> Header,
        @ViewBuilder plot: () -> Plot
    ) -> some View {
        VStack(spacing: 0) {
            header()
                .frame(height: metrics.plotHeaderH)
            plot()
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(value))
        .accessibilityIdentifier(id)
        .accessibilityAdjustableAction { direction in
            adjust(direction)
        }
    }

    /// Header line; falls back to the compact badge, then to a squeezed trailing part, rather
    /// than clipping.
    private func header<Trailing: View>(
        title: String, readout: Text, example: Bool,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        let trailingView: Trailing = trailing()
        let full: BadgeStyle = example ? .full : .none
        let compact: BadgeStyle = example ? .compact : .none
        return ViewThatFits(in: .horizontal) {
            headerLine(title: title, readout: readout, trailing: trailingView, badge: full, squeeze: false)
            headerLine(title: title, readout: readout, trailing: trailingView, badge: compact, squeeze: false)
            headerLine(title: title, readout: readout, trailing: trailingView, badge: compact, squeeze: true)
        }
    }

    private func headerLine<Trailing: View>(
        title: String, readout: Text, trailing: Trailing, badge: BadgeStyle, squeeze: Bool
    ) -> some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.system(size: metrics.plotHeaderFont, weight: .semibold))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .fixedSize()
            readout
                .font(SamaraFont.num(metrics.plotValueFont, .bold))
                .lineLimit(1)
                .fixedSize()
            Spacer(minLength: 4)
            trailing
                .lineLimit(1)
                .minimumScaleFactor(squeeze ? 0.7 : 1)
                .fixedSize(horizontal: !squeeze, vertical: false)
            badgeView(badge)
        }
        .padding(.leading, 4)
        .padding(.trailing, 2)
    }

    @ViewBuilder
    private func badgeView(_ style: BadgeStyle) -> some View {
        switch style {
        case .none:
            EmptyView()
        case .full:
            ExampleBadge(scale: metrics.scale)
        case .compact:
            ExampleBadge(compact: true, scale: metrics.scale)
        }
    }

    private var waveFeedNotice: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: metrics.plotHeaderH)
            Text(UILogicDayPlot.waveFeedUnavailable)
                .font(.system(size: metrics.readoutFont, weight: .semibold))
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(RoundedRectangle(cornerRadius: 6).fill(Palette.readoutGlass.opacity(0.9)))
                .accessibilityIdentifier("wave-feed-unavailable")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
    }

    // MARK: Plot 1 · Clouds · Rain · UV

    private func cloudsRow(geo: DayPlotGeometry, hour: Int) -> some View {
        let height: CGFloat = plotHeight(0)
        let now: BayHourVM = day.bayHour(hour)
        let cloudAxis = UILogicDayPlot.cloudAxis()
        let uvAxis = UILogicDayPlot.uvAxis(dataMax: day.bay.compactMap(\.uv).max())
        let example: Bool = model.isExample(.cloudsRainUV, day: day)
        let peak = day.peakUV
        let summary = UILogicDayPlot.cloudsSummary(
            cloudPct: now.cloudPct, rainPct: now.rainProbPct, uv: now.uv, hour: hour,
            peakUV: peak?.value, peakUVHour: peak?.hour
        )
        let label = spokenLabel([summary, UILogicDayPlot.cloudsAxisSummary(uvTop: uvAxis.topTick), example ? "Example data." : ""])
        let value = UILogicDayPlot.cloudsReadout(cloudPct: now.cloudPct, rainPct: now.rainProbPct, uv: now.uv)
        let cloudRainPart: String = UILogicDayPlot.cloudRainText(cloudPct: now.cloudPct, rainPct: now.rainProbPct) + " · "
        let cloudRainText: Text = Text(cloudRainPart).foregroundColor(Palette.text)
        let uvText: Text = Text(UILogicDayPlot.uvText(now.uv)).foregroundColor(Palette.uv)
        let readout: Text = cloudRainText + uvText
        let centerX: CGFloat = geo.slotCenter(hour)
        var highlight: CGRect?
        if let pct = now.cloudPct {
            highlight = DayPlotDraw.percentBarRect(hour: hour, pct: max(pct, now.rainProbPct ?? 0), geo: geo, axis: cloudAxis, height: height)
        }
        var dot: CGPoint?
        if let uv = now.uv {
            dot = CGPoint(x: centerX, y: DayPlotDraw.y(uv, axis: uvAxis, height: height))
        }
        return plotRow(id: "plot-clouds", label: label, value: value) {
            header(title: "Clouds · Rain", readout: readout, example: example) { EmptyView() }
        } plot: {
            ZStack {
                DayPlotCloudsLayer(
                    geo: geo, cloud: day.bay.map(\.cloudPct), rain: day.bay.map(\.rainProbPct),
                    uv: day.bay.map(\.uv), cloudAxis: cloudAxis, uvAxis: uvAxis,
                    sunrise: day.sunriseHour, sunset: day.sunsetHour, nowHour: nowHour,
                    tickFont: metrics.tickFont
                )
                .equatable()
                DayPlotScrubLayer(
                    x: centerX, highlightRect: highlight, highlightFill: nil, highlightCorner: 1.6,
                    dot: dot, dotRadius: 3.6, dotFill: Palette.uv, dotStroke: Palette.cream, dotLineWidth: 1.3
                )
            }
            .frame(width: geo.width, height: height)
        }
    }

    // MARK: Plot 2 · WBGT

    private func wbgtRow(geo: DayPlotGeometry, hour: Int) -> some View {
        let height: CGFloat = plotHeight(1)
        let now: BayHourVM = day.bayHour(hour)
        let sunValues: [Double] = day.bay.compactMap { $0.wbgtSunC }
        let shadeValues: [Double] = day.bay.compactMap { $0.wbgtShadeC }
        let all: [Double] = sunValues + shadeValues
        let axis = UILogicDayPlot.wbgtAxis(dataMin: all.min(), dataMax: all.max())
        let example: Bool = model.isExample(.wbgt, day: day)
        let spans: [UILogicDayPlot.HourSpan] = day.coolWindows.map { UILogicDayPlot.HourSpan(start: $0.start, end: $0.end) }
        let summary = UILogicDayPlot.heatSummary(sunC: now.wbgtSunC, shadeC: now.wbgtShadeC, hour: hour, coolWindows: spans)
        let axisSummary = UILogicDayPlot.heatAxisSummary(bottomTick: axis.bottomTick, topTick: axis.topTick)
        let label = spokenLabel([summary, axisSummary, example ? "Example data." : ""])
        let value = UILogicDayPlot.wbgtReadout(sunC: now.wbgtSunC, shadeC: now.wbgtShadeC)
        let readout: Text = Text(value).foregroundColor(Palette.text)
        let windows: String = day.coolWindows.map(\.text).joined(separator: " · ")
        let centerX: CGFloat = geo.slotCenter(hour)
        var dot: CGPoint?
        if let sun = now.wbgtSunC {
            dot = CGPoint(x: centerX, y: DayPlotDraw.y(sun, axis: axis, height: height))
        }
        return plotRow(id: "plot-wbgt", label: label, value: value) {
            header(title: "WBGT", readout: readout, example: example) {
                Text(windows)
                    .font(SamaraFont.num(metrics.chipFont, .medium))
                    .foregroundStyle(Palette.muted)
            }
        } plot: {
            ZStack {
                DayPlotWBGTLayer(
                    geo: geo, sun: day.bay.map(\.wbgtSunC), shade: day.bay.map(\.wbgtShadeC), axis: axis,
                    sunrise: day.sunriseHour, sunset: day.sunsetHour, nowHour: nowHour,
                    tickFont: metrics.tickFont
                )
                .equatable()
                DayPlotScrubLayer(
                    x: centerX, highlightRect: nil, highlightFill: nil, highlightCorner: 0,
                    dot: dot, dotRadius: 3.4, dotFill: Palette.cream, dotStroke: Palette.night, dotLineWidth: 1.3
                )
            }
            .frame(width: geo.width, height: height)
        }
    }

    // MARK: Plot 3 · Energy

    private func energyRow(geo: DayPlotGeometry, hour: Int) -> some View {
        let height: CGFloat = plotHeight(2)
        let down: Bool = waveDown
        let kjNow: Double? = down ? nil : pinDay.hour(hour).kj
        let hourly: [Double?] = pinDay.hours.map(\.kj)
        let blank: [Double?] = Array(repeating: nil, count: 24)
        let axis = UILogicDayPlot.kjAxis()
        let cap: UILogicDayPlot.KjCap? = down ? nil : UILogicDayPlot.kjCap(hourly: hourly)
        let example: Bool = model.isExample(.energy, pin: pin.id, day: day)
        let summary: String
        if down {
            summary = "Wave energy at \(pin.name). \(UILogicDayPlot.waveFeedUnavailable)."
        } else {
            summary = UILogicDayPlot.energySummary(pinName: pin.name, kj: kjNow, hour: hour, minKj: pinDay.minKj, maxKj: pinDay.peakKj)
        }
        let label = spokenLabel([summary, UILogicDayPlot.energyAxisSummary(), example ? "Example data." : ""])
        let value = UILogicDayPlot.energyReadout(kj: kjNow)
        let readout: Text = Text(value).foregroundColor(Palette.text)
        let centerX: CGFloat = geo.slotCenter(hour)
        var dot: CGPoint?
        if let kj = kjNow {
            // The y mapping clamps, so an off-scale hour's dot rides the top edge like the line.
            dot = CGPoint(x: centerX, y: DayPlotDraw.y(kj, axis: axis, height: height))
        }
        return plotRow(id: "plot-energy", label: label, value: value) {
            header(title: "Energy", readout: readout, example: example) { EmptyView() }
        } plot: {
            ZStack {
                DayPlotEnergyLayer(
                    geo: geo, kj: down ? blank : hourly, axis: axis, cap: cap,
                    waveFeedDown: down, sunrise: day.sunriseHour, sunset: day.sunsetHour,
                    nowHour: nowHour, tickFont: metrics.tickFont
                )
                .equatable()
                DayPlotScrubLayer(
                    x: centerX, highlightRect: nil, highlightFill: nil, highlightCorner: 0,
                    dot: dot, dotRadius: 3.8, dotFill: Palette.cream, dotStroke: Palette.night, dotLineWidth: 1.4
                )
            }
            .frame(width: geo.width, height: height)
        }
        .overlay {
            if down { waveFeedNotice }
        }
    }

    // MARK: Plot 4 · Break + tide

    private struct PillLayout: Identifiable {
        var id: String
        var text: String
        var centerX: CGFloat
        var topY: CGFloat
        var width: CGFloat
        var height: CGFloat
        var dodge: UILogicDayPlot.PillDodge
    }

    /// Readable header color for the breaker word; the danger hue stays on shore dump only.
    private func breakerTextColor(_ kind: BreakerKind?) -> Color {
        guard let kind else { return Palette.text }
        switch kind {
        case .spilling, .plunging, .shoreDump:
            return Palette.breaker(kind)
        case .surging, .flat:
            return Palette.text
        }
    }

    private func whiskerFor(entry: PinHourVM, hour: Int, geo: DayPlotGeometry, axis: UILogicDayPlot.Axis, height: CGFloat) -> DayPlotWhisker? {
        guard entry.breaker != .flat,
              let p10 = entry.breakP10, let p90 = entry.breakP90,
              let text = UILogicDayPlot.whiskerLabel(p10: p10, p90: p90) else { return nil }
        let x: CGFloat = geo.slotCenter(hour)
        let topY: CGFloat = DayPlotDraw.y(max(p10, p90), axis: axis, height: height)
        let bottomY: CGFloat = DayPlotDraw.y(min(p10, p90), axis: axis, height: height)
        let font: CGFloat = metrics.tickFont
        let labelWidth: CGFloat = CGFloat(text.count) * font * 0.6 + 8
        let labelHeight: CGFloat = font + 3
        let labelX = CGFloat(UILogicDayPlot.whiskerLabelX(
            whiskerX: Double(x), labelWidth: Double(labelWidth),
            plotMinX: Double(geo.plotMinX), plotMaxX: Double(geo.plotMaxX)
        ))
        let labelY = CGFloat(UILogicDayPlot.whiskerLabelY(
            whiskerTopY: Double(topY), labelHeight: Double(labelHeight), plotHeight: Double(height)
        ))
        let rect = CGRect(x: labelX, y: labelY, width: labelWidth, height: labelHeight)
        return DayPlotWhisker(x: x, topY: topY, bottomY: bottomY, label: text, labelRect: rect, fontSize: font)
    }

    private func pillLayouts(hour: Int, geo: DayPlotGeometry, tideAxis: UILogicDayPlot.Axis, height: CGFloat, whisker: DayPlotWhisker?) -> [PillLayout] {
        let font: CGFloat = metrics.chipFont
        let pillHeight: CGFloat = font + 4
        var result: [PillLayout] = []
        for mark in day.tides where mark.hour.isFinite && mark.ft.isFinite {
            let text: String = mark.label
            let width: CGFloat = CGFloat(text.count) * font * 0.6 + 10
            let centerX = CGFloat(UILogicDayPlot.clampedCenterX(
                Double(geo.x(mark.hour)), width: Double(width),
                minX: Double(geo.plotMinX), maxX: Double(geo.plotMaxX)
            ))
            let peakY: CGFloat = DayPlotDraw.y(mark.ft, axis: tideAxis, height: height)
            let topY: CGFloat = max(1, peakY - 6 - pillHeight)
            var dodge: UILogicDayPlot.PillDodge = .normal
            if let whisker {
                let label = whisker.labelRect
                let overlapsLabel = UILogicDayPlot.overlaps(
                    x1: Double(centerX - width / 2), y1: Double(topY), w1: Double(width), h1: Double(pillHeight),
                    x2: Double(label.minX), y2: Double(label.minY), w2: Double(label.width), h2: Double(label.height)
                )
                dodge = UILogicDayPlot.pillDodge(
                    scrubHourCenter: Double(hour) + 0.5, extremumHour: mark.hour,
                    pillTopY: Double(topY), plotTop: 0, force: overlapsLabel
                )
            }
            result.append(PillLayout(id: mark.id, text: text, centerX: centerX, topY: topY,
                                     width: width, height: pillHeight, dodge: dodge))
        }
        return result
    }

    private func pillView(_ pill: PillLayout) -> some View {
        Text(pill.text)
            .font(SamaraFont.num(metrics.chipFont, .bold))
            .foregroundStyle(Palette.tide)
            .lineLimit(1)
            .fixedSize()
            .frame(width: pill.width, height: pill.height)
            .background(RoundedRectangle(cornerRadius: 3).fill(Palette.glass.opacity(0.88)))
            .overlay(RoundedRectangle(cornerRadius: 3).stroke(Palette.glassBorder, lineWidth: 0.6))
            .position(x: pill.centerX, y: pill.topY + pill.height / 2)
            .offset(y: CGFloat(pill.dodge.yOffset))
            .opacity(pill.dodge.opacity)
            .animation(.easeInOut(duration: 0.2), value: pill.dodge)
    }

    private var breakLegend: some View {
        let hasSurging: Bool = pinDay.hours.contains { $0.breaker == .surging }
        return HStack(spacing: 5) {
            legendItem(.spilling)
            legendItem(.plunging)
            legendItem(.shoreDump)
            if hasSurging { legendItem(.surging) }
        }
    }

    private func legendItem(_ kind: BreakerKind) -> some View {
        (Text("■ ").foregroundColor(Palette.breaker(kind)) + Text(kind.word).foregroundColor(Palette.text.opacity(0.85)))
            .font(.system(size: metrics.chipFont, weight: .semibold))
    }

    private func breakRow(geo: DayPlotGeometry, hour: Int) -> some View {
        let height: CGFloat = plotHeight(3)
        let down: Bool = waveDown
        let entry: PinHourVM = down ? .empty : pinDay.hour(hour)
        let tideNow: Double? = day.bayHour(hour).tideFt
        let tides: [Double?] = day.bay.map(\.tideFt)
        let hourlyTideValues: [Double] = tides.compactMap { $0 }
        let markTideValues: [Double] = day.tides.map { $0.ft }
        let tideValues: [Double] = hourlyTideValues + markTideValues
        let blankHours: [PinHourVM] = Array(repeating: PinHourVM.empty, count: 24)
        let breakMax: Double? = down ? nil : pinDay.hours.compactMap(\.breakP50).max()
        let breakAxis = UILogicDayPlot.breakAxis(dataMax: breakMax)
        let tideAxis = UILogicDayPlot.tideAxis(dataMin: tideValues.min(), dataMax: tideValues.max())
        let example: Bool = model.isExample(.breakTide, pin: pin.id, day: day)
        let word: String? = entry.breaker?.word
        let whisker: DayPlotWhisker? = whiskerFor(entry: entry, hour: hour, geo: geo, axis: breakAxis, height: height)
        let pills: [PillLayout] = pillLayouts(hour: hour, geo: geo, tideAxis: tideAxis, height: height, whisker: whisker)

        var tideMark: String?
        if let index = UILogicDayPlot.nearestIndex(of: day.tides.map(\.hour), to: Double(hour) + 0.5),
           day.tides.indices.contains(index) {
            tideMark = day.tides[index].spoken
        }
        let summary = UILogicDayPlot.breakSummary(
            breakFt: entry.breakP50, breakerSpoken: entry.breaker?.spoken,
            p10: entry.breakP10, p90: entry.breakP90, tideFt: tideNow, hour: hour, tideMark: tideMark
        )
        let axisSummary = UILogicDayPlot.breakAxisSummary(breakTop: breakAxis.topTick, tideTop: tideAxis.topTick)
        let feedLine: String = down ? "\(UILogicDayPlot.waveFeedUnavailable)." : ""
        let label = spokenLabel([feedLine, summary, axisSummary, example ? "Example data." : ""])
        let readoutString = UILogicDayPlot.breakReadout(breakFt: entry.breakP50, breakerWord: word, tideFt: tideNow)
        let value = UILogicDayPlot.breakAccessibilityValue(readout: readoutString, whisker: whisker?.label)
        let feetPart: String = UILogicDayPlot.breakFeetText(entry.breakP50) + " · "
        let feetText: Text = Text(feetPart).foregroundColor(Palette.text)
        let wordText: Text = Text(word ?? UILogicUnits.missing).foregroundColor(breakerTextColor(entry.breaker))
        let separatorText: Text = Text(verbatim: " · ").foregroundColor(Palette.text)
        let tideText: Text = Text(UILogicDayPlot.tideText(tideNow)).foregroundColor(Palette.tide)
        let readout: Text = feetText + wordText + separatorText + tideText

        var highlight: CGRect?
        var highlightFill: Color?
        if let feet = entry.breakP50, entry.breaker != .flat {
            highlight = DayPlotDraw.breakBarRect(hour: hour, feet: feet, geo: geo, axis: breakAxis, height: height)
            // Surging keeps its hatch from the static layer (outline only).
            highlightFill = entry.breaker == .surging ? nil : Palette.breaker(entry.breaker)
        }
        let centerX: CGFloat = geo.slotCenter(hour)

        return plotRow(id: "plot-break", label: label, value: value) {
            header(title: "Break", readout: readout, example: example) { breakLegend }
        } plot: {
            ZStack {
                DayPlotBreakLayer(
                    geo: geo, hours: down ? blankHours : pinDay.hours,
                    tides: tides, marks: day.tides, breakAxis: breakAxis, tideAxis: tideAxis,
                    waveFeedDown: down, sunrise: day.sunriseHour, sunset: day.sunsetHour,
                    nowHour: nowHour, tickFont: metrics.tickFont
                )
                .equatable()
                ForEach(pills) { pill in
                    pillView(pill)
                }
                .allowsHitTesting(false)
                DayPlotScrubLayer(
                    x: centerX, highlightRect: highlight, highlightFill: highlightFill, highlightCorner: 2,
                    dot: nil, dotRadius: 0, dotFill: Palette.cream, dotStroke: Palette.night, dotLineWidth: 0,
                    whisker: whisker
                )
            }
            .frame(width: geo.width, height: height)
        }
        .overlay {
            if down { waveFeedNotice }
        }
    }
}

// MARK: - AX3 scrub recognizers (iOS 18+)

/// Horizontal scrub pan for the accessibility layout. It refuses to begin unless the movement is
/// mostly horizontal (`UILogicDayLayout.dragScrubs`), so a vertical swipe fails this recognizer
/// immediately and the enclosing ScrollView's UIKit pan scrolls the Day.
@available(iOS 18.0, *)
struct DayScrubPanRecognizer: UIGestureRecognizerRepresentable {
    /// Called with the touch x in the plots' local coordinates.
    let onScrub: (CGFloat) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator()
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            onScrub(context.converter.localLocation.x)
        default:
            break
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer else { return true }
            var motion: CGPoint = pan.translation(in: pan.view)
            if motion.x == 0 && motion.y == 0 {
                motion = pan.velocity(in: pan.view)
            }
            return UILogicDayLayout.dragScrubs(dx: Double(motion.x), dy: Double(motion.y))
        }

        /// A horizontal scrub never has to win a race against the ScrollView's own pan.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }
    }
}

/// Tap-to-scrub for the accessibility layout (a tap never blocks the ScrollView's pan).
@available(iOS 18.0, *)
struct DayScrubTapRecognizer: UIGestureRecognizerRepresentable {
    /// Called with the tap x in the plots' local coordinates.
    let onTap: (CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        UITapGestureRecognizer()
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended {
            onTap(context.converter.localLocation.x)
        }
    }
}
