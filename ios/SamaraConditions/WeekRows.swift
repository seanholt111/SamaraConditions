import SamaraCore
import SwiftUI

// Week rows (spec sections 3 and 4): one shell handles geometry, the tap / scrub / scroll gesture,
// the scrub layer and accessibility; each tab supplies its left column and Canvas plot.

// MARK: - Row shell

struct WeekRowShell<Left: View, Plot: View>: View {
    let index: Int
    let dayID: String
    let rowHeight: CGFloat
    let leftWidth: CGFloat
    let padL: CGFloat
    let padR: CGFloat
    let step: Int
    let scrub: WeekRowScrub?
    let a11yLabel: String
    let a11yValue: String
    let left: Left
    let plot: Plot

    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics
    @State private var tracker = UILogicWeekGesture.State()
    /// `model.weekScrubGate.token` when the current touch went down (UILogicWeekScrubRule).
    @State private var touchToken = 0

    init(index: Int, dayID: String, rowHeight: CGFloat, leftWidth: CGFloat, padL: CGFloat, padR: CGFloat,
         step: Int, scrub: WeekRowScrub?, a11yLabel: String, a11yValue: String,
         @ViewBuilder left: () -> Left, @ViewBuilder plot: () -> Plot) {
        self.index = index
        self.dayID = dayID
        self.rowHeight = rowHeight
        self.leftWidth = leftWidth
        self.padL = padL
        self.padR = padR
        self.step = step
        self.scrub = scrub
        self.a11yLabel = a11yLabel
        self.a11yValue = a11yValue
        self.left = left()
        self.plot = plot()
    }

    var body: some View {
        GeometryReader { geo in
            rowContent(width: geo.size.width)
                .contentShape(Rectangle())
                // Simultaneous so the accessibility ScrollView keeps its own vertical pan; the
                // state machine simply ignores a touch once it has yielded.
                .simultaneousGesture(dragGesture(width: geo.size.width))
        }
        .frame(height: rowHeight)
        .background(rowBackground)
        .overlay(alignment: .bottom) {
            Rectangle().fill(Palette.border).frame(height: 0.5)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(a11yLabel)
        .accessibilityValue(a11yValue)
        .accessibilityIdentifier("week-row-\(index)")
        .accessibilityAction(.default) { openDay(hour: scrub?.hour) }
        .accessibilityAdjustableAction { direction in adjust(direction) }
        // A row that leaves the screen (tab switch) forgets its touch; any late event from it
        // starts a new touch whose token is checked again by the gate.
        .onDisappear { tracker.cancel() }
    }

    @ViewBuilder private var rowBackground: some View {
        if scrub?.touched == true {
            RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.surface)
        } else {
            Color.clear
        }
    }

    private func plotLeft() -> CGFloat { leftWidth + padL }
    private func plotRight(width: CGFloat) -> CGFloat { width - padR }

    private func rowContent(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            HStack(spacing: 0) {
                left
                    .frame(width: leftWidth, height: rowHeight, alignment: .leading)
                plot
                    .frame(width: max(width - leftWidth, 0), height: rowHeight)
            }
            if let scrub {
                WeekScrubOverlay(
                    scrub: scrub,
                    rowWidth: width,
                    rowHeight: rowHeight,
                    plotLeft: plotLeft(),
                    plotRight: plotRight(width: width),
                    fontSize: metrics.readoutFont,
                    allowStacked: metrics.isAccessibility
                )
            }
        }
        .frame(width: width, height: rowHeight, alignment: .topLeading)
    }

    // MARK: Gesture (UILogicWeekGesture state machine)

    private func dragGesture(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in changed(value, width: width) }
            .onEnded { value in ended(value, width: width) }
    }

    private func changed(_ value: DragGesture.Value, width: CGFloat) {
        let startX = Double(value.startLocation.x)
        let startY = Double(value.startLocation.y)
        let time = value.time.timeIntervalSinceReferenceDate
        if !tracker.isTracking(startX: startX, startY: startY) {
            _ = tracker.began(x: startX, y: startY, t: time)
            touchToken = model.weekScrubGate.token
        }
        let action = tracker.moved(x: Double(value.location.x), y: Double(value.location.y), t: time)
        perform(action, width: width)
    }

    private func ended(_ value: DragGesture.Value, width: CGFloat) {
        let time = value.time.timeIntervalSinceReferenceDate
        let action = tracker.ended(x: Double(value.location.x), y: Double(value.location.y), t: time)
        perform(action, width: width)
    }

    private func perform(_ action: UILogicWeekGesture.Action, width: CGFloat) {
        switch action {
        case .none, .yieldToScroll:
            break
        case .scrub(let x):
            let hour = UILogicWeekGesture.scrubHour(
                atX: x, plotLeft: Double(plotLeft()), plotRight: Double(plotRight(width: width)), step: step
            )
            model.scrubWeek(row: index, hour: hour, token: touchToken)
        case .tap(let x):
            let hour = UILogicWeekGesture.tapHour(
                atX: x, labelColumnWidth: Double(leftWidth),
                plotLeft: Double(plotLeft()), plotRight: Double(plotRight(width: width))
            )
            openDay(hour: hour)
        }
    }

    private func openDay(hour: Int?) {
        model.openDayFromWeek(dayID, hour: hour)
    }

    private func adjust(_ direction: AccessibilityAdjustmentDirection) {
        let up: Bool
        switch direction {
        case .increment: up = true
        case .decrement: up = false
        @unknown default: return
        }
        let hour = UILogicWeekGesture.stepped(model.weekScrub?.hour, step: step, up: up)
        model.weekScrub = AppModel.WeekScrub(row: index, hour: hour)
    }
}

// MARK: - Left column pieces

struct WeekDayLabel: View {
    let text: String
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        HStack(spacing: 2) {
            Text(text)
                .font(.system(size: metrics.plotValueFont + 1.2, weight: .bold))
                .foregroundColor(Palette.text)
            Text("›")
                .font(.system(size: metrics.plotValueFont, weight: .semibold))
                .foregroundColor(Palette.muted)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// One left-column value line at tick size (11 pt). Never truncated, and never wider than the
/// left column: the plot's y-axis gutter (e.g. Heat's `24°C` tick) starts right after the
/// column, so a long value such as `6:00–8:30a` shrinks slightly to fit instead of running
/// into the axis labels. Values that fit keep the full tick size.
struct WeekLeftValue: View {
    let text: String
    let color: Color
    var bold = false
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        Text(text)
            .font(SamaraFont.num(metrics.tickFont, bold ? .bold : .semibold))
            .foregroundColor(color)
            .lineLimit(1)
            .allowsTightening(true)
            .minimumScaleFactor(WeekLeftValue.minimumScale)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// 60 pt column ÷ 0.8 = 75 pt of natural width, more than any `10:15–11:45a` needs, so
    /// the text scales and never reaches the ellipsis.
    static let minimumScale: CGFloat = 0.8
}

struct WeekDumpBadge: View {
    let text: String
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        Text(text)
            .font(SamaraFont.num(metrics.tickFont, .bold))
            .foregroundColor(.white)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 3.5, style: .continuous).fill(Palette.breakerDump))
    }
}

// MARK: - Waves

struct WeekWavesRows: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        let days = model.week
        let pinID = model.selectedPinID
        let feetTop = UILogicWeekReadout.feetAxisTop(maxFeet: WeekWavesRows.maxFeet(days, pin: pinID))
        VStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { pair in
                WeekWavesRow(
                    index: pair.offset,
                    day: pair.element,
                    pinID: pinID,
                    weekScrub: model.weekScrub,
                    feetTop: feetTop,
                    grayed: model.waveFeedDown
                )
            }
        }
    }

    static func maxFeet(_ days: [DayVM], pin: Int) -> Double? {
        var best: Double?
        for day in days {
            for block in day.blocks3h(pin: pin) {
                guard let feet = block.breakFt else { continue }
                if best == nil || feet > (best ?? 0) { best = feet }
            }
        }
        return best
    }
}

struct WeekWavesRow: View {
    let index: Int
    let day: DayVM
    let pinID: Int
    let weekScrub: AppModel.WeekScrub?
    let feetTop: Double
    let grayed: Bool

    @Environment(\.layoutMetrics) private var metrics

    private static let step = AppModel.WeekTab.waves.scrubStepHours

    var body: some View {
        let pinDay = day.pin(pinID)
        let blocks = day.blocks3h(pin: pinID)
        let rowScrub = makeScrub(blocks: blocks)
        let a11yLabel: String = label(pinDay: pinDay, blocks: blocks)
        let daily: String = UILogicWeekReadout.wavesDailyText(minKj: pinDay.minKj, peakKj: pinDay.peakKj,
                                                              dumpHours: pinDay.dumpHours)
        let a11yValue: String = rowScrub?.readout.text(.normal) ?? daily
        WeekRowShell(
            index: index,
            dayID: day.id,
            rowHeight: metrics.weekWavesRowH,
            leftWidth: metrics.weekWavesLeftW,
            padL: metrics.weekWavesPadL,
            padR: metrics.weekWavesPadR,
            step: WeekWavesRow.step,
            scrub: rowScrub,
            a11yLabel: a11yLabel,
            a11yValue: a11yValue
        ) {
            leftColumn(pinDay: pinDay)
        } plot: {
            plot(pinDay: pinDay, blocks: blocks)
        }
    }

    private func block(_ blocks: [WeekBlockVM], hour: Int) -> WeekBlockVM? {
        let slot = hour / 3
        return blocks.indices.contains(slot) ? blocks[slot] : nil
    }

    private func makeScrub(blocks: [WeekBlockVM]) -> WeekRowScrub? {
        guard let weekScrub else { return nil }
        let hour = UILogicWeekGesture.snap(hour: weekScrub.hour, step: WeekWavesRow.step)
        let touched = weekScrub.row == index
        let current = block(blocks, hour: hour)
        let readout = UILogicWeekReadout.waves(
            kj: current?.kj, feet: current?.breakFt, breaker: current?.breaker?.rawValue, touched: touched
        )
        return WeekRowScrub(hour: hour, step: WeekWavesRow.step, touched: touched, readout: readout)
    }

    private func label(pinDay: PinDayVM, blocks: [WeekBlockVM]) -> String {
        let axis = UILogicWeekReadout.wavesAxisSummary(feetTop: feetTop)
        var sentence: String
        if let weekScrub {
            let hour = UILogicWeekGesture.snap(hour: weekScrub.hour, step: WeekWavesRow.step)
            let current = block(blocks, hour: hour)
            sentence = UILogicWeekReadout.spokenWaves(
                day: day.spoken, hour: hour, kj: current?.kj, feet: current?.breakFt,
                breaker: current?.breaker?.rawValue
            )
        } else {
            let daily = UILogicWeekReadout.wavesDailySpoken(
                minKj: pinDay.minKj, peakKj: pinDay.peakKj, dumpHours: pinDay.dumpHours
            )
            sentence = "\(day.spoken), \(daily)"
        }
        if grayed { sentence += ", wave feed unavailable" }
        return UILogicWeekReadout.rowLabel(sentence: sentence, axisSummary: axis)
    }

    private func leftColumn(pinDay: PinDayVM) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            WeekDayLabel(text: day.chipLong)
            WeekLeftValue(
                text: UILogicWeekReadout.kjRangeText(min: pinDay.minKj, max: pinDay.peakKj),
                color: Palette.weekKjLine
            )
            if let badge = UILogicWeekReadout.dumpBadge(hours: pinDay.dumpHours) {
                WeekDumpBadge(text: badge)
            }
        }
        .padding(.leading, 4)
    }

    @ViewBuilder
    private func plot(pinDay: PinDayVM, blocks: [WeekBlockVM]) -> some View {
        let canvas = WeekWavesPlot(
            blocks: blocks,
            kjHours: pinDay.hours.map(\.kj),
            sunsetHour: day.sunsetHour,
            feetTop: feetTop,
            padL: metrics.weekWavesPadL,
            padR: metrics.weekWavesPadR,
            tickFont: metrics.tickFont
        )
        if grayed {
            ZStack {
                canvas.equatable()
                    .grayscale(1)
                    .opacity(0.35)
                Text("Wave feed unavailable")
                    .font(.system(size: metrics.tickFont, weight: .semibold))
                    .foregroundColor(Palette.muted)
                    .fixedSize()
            }
        } else {
            canvas.equatable()
        }
    }
}

// MARK: - Heat

struct WeekHeatRows: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let days = model.week
        let domainTop = UILogicWeekReadout.heatDomainTop(maxC: WeekHeatRows.maxC(days))
        VStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { pair in
                WeekHeatRow(index: pair.offset, day: pair.element, weekScrub: model.weekScrub, domainTop: domainTop)
            }
        }
    }

    static func maxC(_ days: [DayVM]) -> Double? {
        var values: [Double] = []
        for day in days {
            values.append(contentsOf: day.bay.compactMap(\.wbgtSunC))
            values.append(contentsOf: day.bay.compactMap(\.wbgtShadeC))
        }
        return values.max()
    }
}

struct WeekHeatRow: View {
    let index: Int
    let day: DayVM
    let weekScrub: AppModel.WeekScrub?
    let domainTop: Double

    @Environment(\.layoutMetrics) private var metrics

    private static let step = AppModel.WeekTab.heat.scrubStepHours

    var body: some View {
        let rowScrub = makeScrub()
        let cool = day.coolWindows.first
        let a11yLabel: String = label(cool: cool)
        let daily: String = UILogicWeekReadout.heatDailyText(peakSun: day.peakSunWBGT, coolStart: cool?.start,
                                                             coolEnd: cool?.end)
        let a11yValue: String = rowScrub?.readout.text(.normal) ?? daily
        WeekRowShell(
            index: index,
            dayID: day.id,
            rowHeight: metrics.weekWideRowH,
            leftWidth: metrics.weekWideLeftW,
            padL: metrics.weekHeatPadL,
            padR: metrics.weekHeatPadR,
            step: WeekHeatRow.step,
            scrub: rowScrub,
            a11yLabel: a11yLabel,
            a11yValue: a11yValue
        ) {
            leftColumn(cool: cool)
        } plot: {
            WeekHeatPlot(
                sun: day.bay.map(\.wbgtSunC),
                shade: day.bay.map(\.wbgtShadeC),
                sunsetHour: day.sunsetHour,
                domainTop: domainTop,
                padL: metrics.weekHeatPadL,
                padR: metrics.weekHeatPadR,
                tickFont: metrics.tickFont
            )
            .equatable()
        }
    }

    private func makeScrub() -> WeekRowScrub? {
        guard let weekScrub else { return nil }
        let hour = UILogicWeekGesture.snap(hour: weekScrub.hour, step: WeekHeatRow.step)
        let bay = day.bayHour(hour)
        let readout = UILogicWeekReadout.heat(sun: bay.wbgtSunC, shade: bay.wbgtShadeC)
        return WeekRowScrub(hour: hour, step: WeekHeatRow.step, touched: weekScrub.row == index, readout: readout)
    }

    private func label(cool: HourSpanVM?) -> String {
        let sentence: String
        if let weekScrub {
            let hour = UILogicWeekGesture.snap(hour: weekScrub.hour, step: WeekHeatRow.step)
            let bay = day.bayHour(hour)
            sentence = UILogicWeekReadout.spokenHeat(day: day.spoken, hour: hour, sun: bay.wbgtSunC,
                                                     shade: bay.wbgtShadeC)
        } else {
            let daily = UILogicWeekReadout.heatDailySpoken(peakSun: day.peakSunWBGT, coolStart: cool?.start,
                                                           coolEnd: cool?.end)
            sentence = "\(day.spoken), \(daily)"
        }
        return UILogicWeekReadout.rowLabel(sentence: sentence, axisSummary: UILogicWeekReadout.heatAxisSummary())
    }

    private var peakColor: Color {
        guard let peak = day.peakSunWBGT else { return Palette.muted }
        let band = UILogicWeekReadout.wbgtBand(peak)
        return Palette.wbgt.indices.contains(band) ? Palette.wbgt[band] : Palette.text
    }

    private func leftColumn(cool: HourSpanVM?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            WeekDayLabel(text: day.chipLong)
            WeekLeftValue(
                text: day.peakSunWBGT.map(UILogicUnits.degreesC) ?? UILogicUnits.missing,
                color: peakColor,
                bold: true
            )
            if let cool {
                WeekLeftValue(text: cool.text, color: Palette.tick)
            }
        }
        .padding(.leading, 4)
    }
}

// MARK: - Rain · UV

struct WeekRainRows: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let days = model.week
        let uvTop = UILogicWeekReadout.uvAxisTop(maxUV: WeekRainRows.maxUV(days))
        VStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.id) { pair in
                WeekRainRow(index: pair.offset, day: pair.element, weekScrub: model.weekScrub, uvTop: uvTop)
            }
        }
    }

    static func maxUV(_ days: [DayVM]) -> Double? {
        days.compactMap { $0.peakUV?.value }.max()
    }
}

struct WeekRainRow: View {
    let index: Int
    let day: DayVM
    let weekScrub: AppModel.WeekScrub?
    let uvTop: Double

    @Environment(\.layoutMetrics) private var metrics

    private static let step = AppModel.WeekTab.rainUV.scrubStepHours

    var body: some View {
        let rowScrub = makeScrub()
        let peakUV: Double? = day.peakUV?.value
        let a11yLabel: String = label(peakUV: peakUV)
        let daily: String = UILogicWeekReadout.rainDailyText(peakCloud: day.peakCloudPct,
                                                             peakRain: day.peakRainProbPct, peakUV: peakUV)
        let a11yValue: String = rowScrub?.readout.text(.normal) ?? daily
        WeekRowShell(
            index: index,
            dayID: day.id,
            rowHeight: metrics.weekWideRowH,
            leftWidth: metrics.weekWideLeftW,
            padL: metrics.weekRainPadL,
            padR: metrics.weekRainPadR,
            step: WeekRainRow.step,
            scrub: rowScrub,
            a11yLabel: a11yLabel,
            a11yValue: a11yValue
        ) {
            leftColumn(peakUV: peakUV)
        } plot: {
            WeekRainPlot(
                cloud: day.bay.map(\.cloudPct),
                rain: day.bay.map(\.rainProbPct),
                uv: day.bay.map(\.uv),
                sunsetHour: day.sunsetHour,
                uvTop: uvTop,
                padL: metrics.weekRainPadL,
                padR: metrics.weekRainPadR,
                tickFont: metrics.tickFont
            )
            .equatable()
        }
    }

    private func makeScrub() -> WeekRowScrub? {
        guard let weekScrub else { return nil }
        let hour = UILogicWeekGesture.snap(hour: weekScrub.hour, step: WeekRainRow.step)
        let bay = day.bayHour(hour)
        let readout = UILogicWeekReadout.rainUV(cloud: bay.cloudPct, rain: bay.rainProbPct, uv: bay.uv)
        return WeekRowScrub(hour: hour, step: WeekRainRow.step, touched: weekScrub.row == index, readout: readout)
    }

    private func label(peakUV: Double?) -> String {
        let sentence: String
        if let weekScrub {
            let hour = UILogicWeekGesture.snap(hour: weekScrub.hour, step: WeekRainRow.step)
            let bay = day.bayHour(hour)
            sentence = UILogicWeekReadout.spokenRainUV(day: day.spoken, hour: hour, cloud: bay.cloudPct,
                                                       rain: bay.rainProbPct, uv: bay.uv)
        } else {
            let daily = UILogicWeekReadout.rainDailySpoken(peakCloud: day.peakCloudPct,
                                                           peakRain: day.peakRainProbPct, peakUV: peakUV)
            sentence = "\(day.spoken), \(daily)"
        }
        return UILogicWeekReadout.rowLabel(sentence: sentence, axisSummary: UILogicWeekReadout.rainAxisSummary(uvTop: uvTop))
    }

    private func leftColumn(peakUV: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            WeekDayLabel(text: day.chipLong)
            WeekLeftValue(
                text: UILogicWeekReadout.cloudRainText(cloud: day.peakCloudPct, rain: day.peakRainProbPct),
                color: Palette.text
            )
            WeekLeftValue(
                text: peakUV.map(UILogicUnits.uv) ?? "UV \(UILogicUnits.missing)",
                color: Palette.uv,
                bold: true
            )
        }
        .padding(.leading, 4)
    }
}
