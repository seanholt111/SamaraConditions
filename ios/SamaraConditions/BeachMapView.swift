// BeachMapView.swift
//
// GLO-30 / GEBCO comparison map (spec section 6). The relief image is stretched to fill the
// frame (non-uniform), so the equirectangular projection in `UILogicMap.project` is exact at any
// size: Day 386×108 / 363×78, Week 386×96 / 363×72.
//
// Canvas draws reef outlines, the shore line, the kJ glow and the leader lines. Pins, chips,
// dump glyphs/rings, the wind pill and the legend are real views so XCUITest can see them.

import SamaraCore
import SwiftUI

enum BeachMapMode {
    case day(DayVM, hour: Int)
    case week([DayVM])
    case plain

    /// The day whose `Example data` flags the map badge follows; nil (Week / plain) = the
    /// forecast file as a whole.
    var badgeDay: DayVM? {
        if case .day(let day, _) = self { return day }
        return nil
    }

    var isWeek: Bool {
        switch self {
        case .week: return true
        case .day, .plain: return false
        }
    }

    var isPlain: Bool {
        switch self {
        case .plain: return true
        case .day, .week: return false
        }
    }
}

struct BeachMapView: View {
    let mode: BeachMapMode

    @EnvironmentObject var model: AppModel
    @Environment(\.layoutMetrics) var metrics

    var body: some View {
        GeometryReader { proxy in
            MapContent(
                layout: makeLayout(width: proxy.size.width, height: proxy.size.height),
                selectedID: model.selectedPinID,
                showBadge: model.isExample(.map, day: mode.badgeDay) || model.isExample(.wind, day: mode.badgeDay),
                compactBadge: metrics.isCompact,
                onSelect: { id in model.selectedPinID = id }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(MapStyle.frameBorder, lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("beach-map")
    }

    // MARK: Layout

    private func windPill() -> UILogicMap.WindPill? {
        switch mode {
        case .day(let day, hour: let hour):
            let bay = day.bayHour(hour)
            return UILogicMap.dayWind(fromDeg: bay.windFromDeg, kmh: bay.windKmh, gustKmh: bay.windGustKmh)
        case .week:
            guard let range = model.snapshot?.weekWind(now: model.now) else { return nil }
            return UILogicMap.weekWind(fromDeg: range.fromDeg, minKmh: range.minKmh, maxKmh: range.maxKmh)
        case .plain:
            return nil
        }
    }

    private func makeLayout(width: CGFloat, height: CGFloat) -> MapLayout {
        let fonts = MapFonts(metrics: metrics)
        let states = MapPinStates.make(mode: mode, pins: model.pins)
        let w = Double(width)
        let h = Double(height)
        let compactOffsets = metrics.isCompact || w < 380
        let pinRadius: Double = compactOffsets ? 5.3 : 6.2
        let wind = windPill()

        var avoid: [UILogicMap.MapRect] = []
        var windRect: UILogicMap.MapRect?
        if let wind {
            let pillW = UILogicMap.estimatedTextWidth(wind.text, fontSize: Double(fonts.pill)) + 26
            let rect = UILogicMap.MapRect(x: w - pillW - 6, y: 5, width: pillW, height: 18)
            windRect = rect
            avoid.append(rect)
        }

        var placed: [PlacedPin] = []
        for state in states {
            let point = UILogicMap.project(lat: state.lat, lon: state.lon, width: w, height: h)
            let size = UILogicMap.estimatedChipSize(text: state.chipText, fontSize: Double(fonts.chip))
            let offset = UILogicMap.chipOffset(pin: state.id, week: mode.isWeek, compact: compactOffsets)
            let chip = UILogicMap.chipCenter(pin: point, offset: offset, chipWidth: size.width,
                                             chipHeight: size.height, width: w, height: h, avoid: avoid)
            let chipRect = UILogicMap.MapRect(x: chip.x - size.width / 2, y: chip.y - size.height / 2,
                                              width: size.width, height: size.height)
            placed.append(PlacedPin(state: state, point: point, chip: chip, chipRect: chipRect))
        }

        // Legend band at the bottom-left; keep it left of whatever chip or pin shares that band.
        let legendH = Double(fonts.legend) * 1.25 + 5
        let legendBottom = h - 4
        var obstacles: [UILogicMap.MapRect] = []
        for pin in placed {
            if !pin.state.isPlain { obstacles.append(pin.chipRect) }
            let r = pinRadius + 2
            obstacles.append(UILogicMap.MapRect(x: pin.point.x - r, y: pin.point.y - r, width: 2 * r, height: 2 * r))
        }
        let legendMax = UILogicMap.legendMaxWidth(obstacles: obstacles, legendX: 6,
                                                  legendTop: legendBottom - legendH,
                                                  legendBottom: legendBottom, mapWidth: w)

        let geometry = MapGeometry.shared
        let coast = geometry.mainland.map { line in
            line.map { UILogicMap.project(lat: $0.lat, lon: $0.lon, width: w, height: h) }
        }
        let trace = UILogicMap.glowTrace(coast: coast)
        var glows: [GlowRun] = []
        if !mode.isPlain {
            for pin in placed {
                for run in UILogicMap.glowSegments(trace: trace, pin: pin.point) {
                    let points: [CGPoint] = run.map { cg($0) }
                    glows.append(GlowRun(points: points, color: Palette.kjSequential(pin.state.kj)))
                }
            }
        }

        func projectLines(_ lines: [[UILogicMap.LatLon]]) -> [[CGPoint]] {
            lines.map { line in
                line.map { cg(UILogicMap.project(lat: $0.lat, lon: $0.lon, width: w, height: h)) }
            }
        }

        let mainlineLines: [[CGPoint]] = coast.map { line in line.map { cg($0) } }
        let islandLines: [[CGPoint]] = projectLines(geometry.islands)

        return MapLayout(
            width: width,
            height: height,
            isWeek: mode.isWeek,
            isPlain: mode.isPlain,
            fonts: fonts,
            pinRadius: CGFloat(pinRadius),
            pins: placed,
            coastLines: mainlineLines + islandLines,
            reefLines: projectLines(geometry.reefLines),
            reefLoops: projectLines(geometry.reefLoops),
            glows: glows,
            wind: wind,
            windRect: windRect,
            legendMaxWidth: CGFloat(legendMax)
        )
    }
}

// MARK: - Layout values

private func cg(_ point: UILogicMap.MapPoint) -> CGPoint {
    CGPoint(x: CGFloat(point.x), y: CGFloat(point.y))
}

private enum MapStyle {
    static let frameBorder = Color(hex: 0x24384E)
    static let shore = Color(hex: 0x9DB584)
    static let leader = Color(hex: 0xDCE8F0)
    static let chipFill = Color(hex: 0x08101A)
    static let chipBorder = Color(hex: 0x2C4257)
    static let chipText = Color(hex: 0xE2EEF7)
    static let pinNumber = Color(hex: 0x070B10)
    static let windArrow = Color(hex: 0x9AD4F5)
    static let windText = Color(hex: 0xDCE9F5)
    static let legendText = Color(hex: 0xA6B7C6)
    static let legendDump = Color(hex: 0xF2B8BA)
    static let legendReef = Color(hex: 0xDEC09A)
    static let legendBorder = Color(hex: 0x1E3144)
    static let placeName = Color(hex: 0x9EB9CE)
}

/// Map type sizes. The map keeps its height at accessibility sizes, so text is capped.
private struct MapFonts {
    var chip: CGFloat
    var pill: CGFloat
    var legend: CGFloat
    var pinNumber: CGFloat

    init(metrics: LayoutMetrics) {
        let chipSize: CGFloat = min(metrics.chipFont, 11)
        chip = chipSize
        pill = chipSize - 1.4
        legend = chipSize - 1.4
        pinNumber = metrics.isCompact ? 7.6 : 8.6
    }
}

private struct PlacedPin: Identifiable {
    var state: MapPinState
    var point: UILogicMap.MapPoint
    var chip: UILogicMap.MapPoint
    var chipRect: UILogicMap.MapRect
    var id: Int { state.id }
}

private struct GlowRun {
    var points: [CGPoint]
    var color: Color
}

private struct MapLayout {
    var width: CGFloat
    var height: CGFloat
    var isWeek: Bool
    var isPlain: Bool
    var fonts: MapFonts
    var pinRadius: CGFloat
    var pins: [PlacedPin]
    var coastLines: [[CGPoint]]
    var reefLines: [[CGPoint]]
    var reefLoops: [[CGPoint]]
    var glows: [GlowRun]
    var wind: UILogicMap.WindPill?
    var windRect: UILogicMap.MapRect?
    var legendMaxWidth: CGFloat

    var pinPoints: [UILogicMap.PinPoint] {
        pins.map { UILogicMap.PinPoint(id: $0.id, point: $0.point) }
    }
}

// MARK: - Content

private struct MapContent: View {
    let layout: MapLayout
    let selectedID: Int
    let showBadge: Bool
    let compactBadge: Bool
    let onSelect: (Int) -> Void

    var body: some View {
        ZStack(alignment: .topLeading) {
            Image("MapRelief")
                .resizable()
                .frame(width: layout.width, height: layout.height)
                .accessibilityHidden(true)

            MapLinesCanvas(layout: layout)
                .frame(width: layout.width, height: layout.height)
                .allowsHitTesting(false)
                .accessibilityHidden(true)

            if !layout.isWeek && !layout.isPlain {
                MapPlaceNames(layout: layout)
            }

            // Taps anywhere on the map go to the nearest pin within 44 pt.
            Color.clear
                .frame(width: layout.width, height: layout.height)
                .contentShape(Rectangle())
                .gesture(
                    SpatialTapGesture()
                        .onEnded { value in
                            let tap = UILogicMap.MapPoint(x: Double(value.location.x), y: Double(value.location.y))
                            if let id = UILogicMap.nearestPin(tap: tap, pins: layout.pinPoints) {
                                onSelect(id)
                            }
                        }
                )
                .accessibilityHidden(true)

            ForEach(layout.pins) { pin in
                MapPinMarks(pin: pin, layout: layout, isSelected: pin.id == selectedID, onSelect: onSelect)
            }

            if let wind = layout.wind {
                MapWindPill(wind: wind, fontSize: layout.fonts.pill)
                    .padding(.top, 5)
                    .padding(.trailing, 6)
                    .frame(width: layout.width, height: layout.height, alignment: .topTrailing)
                    .allowsHitTesting(false)
            }

            if !layout.isPlain {
                MapLegend(isWeek: layout.isWeek, fontSize: layout.fonts.legend)
                    .frame(maxWidth: layout.legendMaxWidth, alignment: .leading)
                    .padding(.leading, 6)
                    .padding(.bottom, 4)
                    .frame(width: layout.width, height: layout.height, alignment: .bottomLeading)
                    .allowsHitTesting(false)
            }

            if showBadge {
                ExampleBadge(compact: compactBadge)
                    .padding(.top, 5)
                    .padding(.leading, 5)
                    .allowsHitTesting(false)
            }
        }
        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
    }
}

// MARK: - Canvas layers

private struct MapLinesCanvas: View {
    let layout: MapLayout

    var body: some View {
        Canvas { context, _ in
            MapLinesCanvas.draw(layout: layout, in: &context)
        }
    }

    static func path(_ points: [CGPoint], closed: Bool) -> Path {
        var path = Path()
        guard points.count >= 2 else { return path }
        path.addLines(points)
        if closed { path.closeSubpath() }
        return path
    }

    static func draw(layout: MapLayout, in context: inout GraphicsContext) {
        let reefColor = Palette.reefEst
        let reefStyle = StrokeStyle(lineWidth: 1.25, lineCap: .butt, lineJoin: .round, dash: [3, 2.2])
        for loop in layout.reefLoops {
            let shape = path(loop, closed: true)
            context.fill(shape, with: .color(reefColor.opacity(0.15)))
            context.stroke(shape, with: .color(reefColor.opacity(0.6)), style: reefStyle)
        }
        for line in layout.reefLines {
            context.stroke(path(line, closed: false), with: .color(reefColor.opacity(0.6)), style: reefStyle)
        }

        let shoreStyle = StrokeStyle(lineWidth: 0.9, lineCap: .round, lineJoin: .round)
        for line in layout.coastLines {
            context.stroke(path(line, closed: false), with: .color(MapStyle.shore.opacity(0.72)), style: shoreStyle)
        }

        let outer = StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round)
        let inner = StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round)
        for glow in layout.glows {
            let shape = path(glow.points, closed: false)
            context.stroke(shape, with: .color(glow.color.opacity(0.38)), style: outer)
            context.stroke(shape, with: .color(glow.color.opacity(0.96)), style: inner)
        }

        guard !layout.isPlain else { return }
        let leaderStyle = StrokeStyle(lineWidth: 0.9, lineCap: .round)
        for pin in layout.pins {
            var leader = Path()
            leader.move(to: cg(pin.point))
            leader.addLine(to: cg(pin.chip))
            context.stroke(leader, with: .color(MapStyle.leader.opacity(0.65)), style: leaderStyle)
        }
    }
}

// MARK: - Pins, glyphs, chips

private struct MapPinMarks: View {
    let pin: PlacedPin
    let layout: MapLayout
    let isSelected: Bool
    let onSelect: (Int) -> Void

    private var center: CGPoint { cg(pin.point) }
    private var radius: CGFloat { layout.pinRadius }

    var body: some View {
        ZStack(alignment: .topLeading) {
            if pin.state.glyph == .ring {
                MapDumpRing(radius: radius + 2.4)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Pin \(pin.id), shore dump at another hour today")
                    .accessibilityIdentifier("dump-ring-\(pin.id)")
                    .position(center)
                    .allowsHitTesting(false)
            }

            MapPinButton(pin: pin, radius: radius, numberFont: layout.fonts.pinNumber,
                         isSelected: isSelected, onSelect: onSelect)
                .position(center)

            if pin.state.glyph == .solid {
                MapDumpGlyph()
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Pin \(pin.id), shore dump")
                    .accessibilityIdentifier("dump-glyph-\(pin.id)")
                    .position(x: center.x + radius + 5.5, y: center.y - radius - 2.5)
                    .allowsHitTesting(false)
            }

            if !pin.state.isPlain {
                MapChip(text: pin.state.chipText, fontSize: layout.fonts.chip,
                        isSelected: isSelected, isDumping: pin.state.glyph == .solid)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(pin.state.kj.map { UILogicUnits.spokenKj($0) } ?? "wave energy not available")
                    .accessibilityValue(pin.state.chipText)
                    .accessibilityIdentifier("map-chip-\(pin.id)")
                    .position(cg(pin.chip))
                    .allowsHitTesting(false)
            }
        }
        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
    }
}

private struct MapPinButton: View {
    let pin: PlacedPin
    let radius: CGFloat
    let numberFont: CGFloat
    let isSelected: Bool
    let onSelect: (Int) -> Void

    private var fill: Color {
        pin.state.isPlain ? Palette.muted : Palette.kjSequential(pin.state.kj)
    }

    var body: some View {
        Button {
            onSelect(pin.id)
        } label: {
            ZStack {
                if isSelected {
                    Circle()
                        .stroke(Palette.cream.opacity(0.95), lineWidth: 1.8)
                        .frame(width: 2 * (radius + 4.2), height: 2 * (radius + 4.2))
                }
                Circle()
                    .fill(fill)
                    .frame(width: 2 * radius, height: 2 * radius)
                Circle()
                    .stroke(isSelected ? Palette.cream : Palette.night, lineWidth: 1.4)
                    .frame(width: 2 * radius, height: 2 * radius)
                Text("\(pin.id)")
                    .font(.system(size: numberFont, weight: .heavy))
                    .foregroundStyle(MapStyle.pinNumber)
            }
            // 20 pt keeps P1 and P2 (about 21 pt apart on SE) from overlapping; taps that miss
            // go to the map's nearest-pin resolver.
            .frame(width: 20, height: 20)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pin.state.spoken)
        .accessibilityIdentifier("map-pin-\(pin.id)")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct MapTriangle: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

private struct MapDumpGlyph: View {
    var body: some View {
        ZStack {
            MapTriangle()
                .fill(Palette.breakerDump)
            MapTriangle()
                .stroke(Palette.night, lineWidth: 1.1)
            Text("!")
                .font(.system(size: 8.2, weight: .black))
                .foregroundStyle(Color.white)
                .offset(y: 1.5)
        }
        .frame(width: 12, height: 11)
    }
}

private struct MapDumpRing: View {
    let radius: CGFloat

    var body: some View {
        Circle()
            .stroke(Palette.breakerDump.opacity(0.85), style: StrokeStyle(lineWidth: 1.2, dash: [2.5, 2]))
            .frame(width: 2 * radius, height: 2 * radius)
    }
}

private struct MapChip: View {
    let text: String
    let fontSize: CGFloat
    let isSelected: Bool
    let isDumping: Bool

    private var border: Color {
        if isSelected { return Palette.cream }
        if isDumping { return Palette.breakerDump }
        return MapStyle.chipBorder
    }

    var body: some View {
        Text(text)
            .font(SamaraFont.num(fontSize, .bold))
            .foregroundStyle(isSelected ? Palette.cream : MapStyle.chipText)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
            .frame(height: fontSize + 4)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(MapStyle.chipFill.opacity(0.93))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .stroke(border, lineWidth: (isSelected || isDumping) ? 1.2 : 0.8)
            )
    }
}

// MARK: - Place names (Day only)

private struct MapPlaceNames: View {
    let layout: MapLayout

    private func point(lat: Double, lon: Double) -> CGPoint {
        cg(UILogicMap.project(lat: lat, lon: lon, width: Double(layout.width), height: Double(layout.height)))
    }

    var body: some View {
        let samara = point(lat: 9.8655, lon: -85.5205)
        let carrillo = point(lat: 9.8622, lon: -85.4945)
        return ZStack(alignment: .topLeading) {
            placeName("SÁMARA", baselineLeft: samara)
            placeName("CARRILLO", baselineLeft: CGPoint(x: carrillo.x - 14, y: carrillo.y))
        }
        .frame(width: layout.width, height: layout.height, alignment: .topLeading)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `baselineLeft` is the text's left end on its baseline (same anchor as the design renderer).
    /// The baseline sits about one font size below the top of the line box.
    private func placeName(_ text: String, baselineLeft: CGPoint) -> some View {
        let size: CGFloat = layout.fonts.pill
        return Text(text)
            .font(.system(size: size, weight: .bold))
            .tracking(1.4)
            .foregroundStyle(MapStyle.placeName.opacity(0.82))
            .fixedSize()
            .offset(x: baselineLeft.x, y: baselineLeft.y - size)
            .frame(width: layout.width, height: layout.height, alignment: .topLeading)
    }
}

// MARK: - Wind pill

private struct MapWindPill: View {
    let wind: UILogicMap.WindPill
    let fontSize: CGFloat

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "arrow.up")
                .font(.system(size: fontSize, weight: .bold))
                .foregroundStyle(MapStyle.windArrow)
                .rotationEffect(.degrees(wind.arrowRotation))
                .frame(width: fontSize + 3, height: fontSize + 3)
            Text(wind.text)
                .font(SamaraFont.num(fontSize, .bold))
                .foregroundStyle(MapStyle.windText)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 6)
        .frame(height: 18)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Palette.glass.opacity(0.86))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .stroke(Palette.glassBorder, lineWidth: 0.8)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(wind.spoken)
        .accessibilityIdentifier("wind-pill")
    }
}

// MARK: - Legend

private struct MapDashLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

private struct MapLegend: View {
    let isWeek: Bool
    let fontSize: CGFloat

    var body: some View {
        // Full legend when it fits; on narrow maps the reef key goes first, never a unit.
        ViewThatFits(in: .horizontal) {
            legendRow(showDump: true, showReef: true)
            legendRow(showDump: true, showReef: false)
            legendRow(showDump: false, showReef: false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(UILogicMap.legendSpoken(week: isWeek))
        .accessibilityIdentifier("map-legend")
    }

    private func label(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.system(size: fontSize, weight: .bold))
            .foregroundStyle(color)
            .lineLimit(1)
            .fixedSize()
    }

    private func legendRow(showDump: Bool, showReef: Bool) -> some View {
        HStack(spacing: 3) {
            label(UILogicMap.legendLow(week: isWeek), MapStyle.legendText)
            Capsule()
                .fill(LinearGradient(colors: Palette.kjSeq, startPoint: .leading, endPoint: .trailing))
                .frame(width: 26, height: 4.4)
            label(UILogicMap.legendHigh(), MapStyle.legendText)
            if showDump {
                label("·", MapStyle.legendText)
                MapTriangle()
                    .fill(Palette.breakerDump)
                    .frame(width: 8, height: 7)
                label(UILogicMap.legendDumpWord(week: isWeek), MapStyle.legendDump)
            }
            if showReef {
                label("·", MapStyle.legendText)
                MapDashLine()
                    .stroke(Palette.reefEst, style: StrokeStyle(lineWidth: 1.4, dash: [3, 2.2]))
                    .frame(width: 12, height: 3)
                label(UILogicMap.legendReefWord, MapStyle.legendReef)
            }
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 2.5)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Palette.glass.opacity(0.86))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .stroke(MapStyle.legendBorder, lineWidth: 0.7)
        )
        .fixedSize()
    }
}
