import SamaraCore
import SwiftUI

// MARK: - Month grid

/// One month: title, Sunday-first weekday header and 7-column rows of day cells.
struct HistoryMonthGrid: View {
    let month: UILogicHistory.MonthBlock
    let data: HistoryContent
    let pinName: String
    let todayID: String
    let noteIDs: Set<String>
    let open: (String) -> Void

    @Environment(\.layoutMetrics) private var metrics

    private var spacing: CGFloat { metrics.isCompact ? 3 : 4 }

    var body: some View {
        VStack(alignment: .leading, spacing: spacing) {
            Text(month.title)
                .font(.system(size: metrics.plotHeaderFont + 1, weight: .semibold))
                .foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            weekdayHeader
            ForEach(Array(month.rows.enumerated()), id: \.offset) { row in
                rowView(row.element)
            }
        }
    }

    private var weekdayHeader: some View {
        HStack(spacing: spacing) {
            ForEach(0..<7, id: \.self) { column in
                Text(UILogicHistory.weekdayLetters[column])
                    .font(.system(size: metrics.tickFont, weight: .medium))
                    .foregroundStyle(Palette.muted)
                    .frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private func rowView(_ slots: [Int?]) -> some View {
        HStack(spacing: spacing) {
            ForEach(0..<7, id: \.self) { column in
                slotView(column < slots.count ? slots[column] : nil)
            }
        }
    }

    @ViewBuilder
    private func slotView(_ slot: Int?) -> some View {
        if let index = slot, data.days.indices.contains(index) {
            let day: DayVM = data.days[index]
            let peak: Double? = data.peak(index)
            let hasNote: Bool = noteIDs.contains(day.id)
            let isToday: Bool = day.id == todayID
            let isExample: Bool = data.exampleIDs.contains(day.id)
            let label: String = UILogicHistory.cellLabel(
                daySpoken: day.spoken, peak: peak, pinName: pinName, hasNote: hasNote, isToday: isToday
            )
            HistoryDayCell(
                day: day,
                peak: peak,
                scaleTop: data.scaleTop,
                hasNote: hasNote,
                isToday: isToday,
                label: isExample ? label + ". Example data" : label,
                action: { self.open(day.id) },
                isExample: isExample
            )
        } else {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: 1)
                .accessibilityHidden(true)
        }
    }
}

// MARK: - Day cell

/// Day number, daily peak kJ mini-bar on the shared scale, and the value with its unit.
struct HistoryDayCell: View {
    let day: DayVM
    let peak: Double?
    let scaleTop: Double
    let hasNote: Bool
    let isToday: Bool
    let label: String
    let action: () -> Void
    /// `Example data` for this day (fixture, flagged feed, or `complete == false`): dashed outline.
    var isExample: Bool = false

    @Environment(\.layoutMetrics) private var metrics

    private var barMaxHeight: CGFloat { metrics.isAccessibility ? 18 : 12 }
    private var minCellHeight: CGFloat { metrics.isAccessibility ? 72 : 50 }
    private var dayFont: CGFloat { metrics.isAccessibility ? 17 : 12 }
    private var valueFont: CGFloat { metrics.isAccessibility ? 14 : 10 }

    private var barHeight: CGFloat {
        let fraction = CGFloat(UILogicHistory.barFraction(peak, top: scaleTop))
        return max(2, barMaxHeight * fraction)
    }

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Text(day.dayNumber)
                    .font(SamaraFont.num(dayFont, .semibold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                bar
                Text(UILogicHistory.cellValue(peak))
                    .font(SamaraFont.num(valueFont, .medium))
                    .foregroundStyle(Palette.tick)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 2)
            .frame(maxWidth: .infinity, minHeight: minCellHeight)
            .background(RoundedRectangle(cornerRadius: 6).fill(Palette.surface))
            .overlay(outline)
            .overlay(alignment: .topTrailing) { noteDot }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("history-cell-\(day.id)")
    }

    private var outline: some View {
        RoundedRectangle(cornerRadius: 6)
            .stroke(
                isToday ? Palette.cream : Palette.border,
                style: StrokeStyle(lineWidth: isToday ? 1.5 : 1, dash: isExample ? [3, 2] : [])
            )
    }

    @ViewBuilder
    private var noteDot: some View {
        if hasNote {
            Circle()
                .fill(Palette.nowGold)
                .frame(width: 3, height: 3)
                .padding(4)
        }
    }

    @ViewBuilder
    private var bar: some View {
        ZStack(alignment: .bottom) {
            Color.clear
                .frame(height: barMaxHeight)
            if peak != nil {
                RoundedRectangle(cornerRadius: 1.5)
                    .fill(Palette.kjSequential(peak))
                    .frame(height: barHeight)
                    .padding(.horizontal, 6)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: barMaxHeight)
    }
}

// MARK: - Sparkline

/// Daylight peak kJ for the last days, on the same fixed scale as the calendar bars.
/// Fixed token scale; top reference tick carries the unit (`10 kJ`), bottom tick is a bare `0`.
/// Points above the top sit on the top edge and get a `▲ n kJ` cap with the true value.
struct HistorySparkline: View {
    let values: [Double?]
    let top: Double

    @Environment(\.layoutMetrics) private var metrics

    private var plotHeight: CGFloat { metrics.isAccessibility ? 90 : 60 }
    private var gutter: CGFloat { metrics.isAccessibility ? 56 : 38 }

    var body: some View {
        HStack(alignment: .top, spacing: 4) {
            VStack(alignment: .trailing, spacing: 0) {
                Text(UILogicHistory.sparklineTopTick)
                    .font(SamaraFont.num(metrics.tickFont, .semibold))
                    .foregroundStyle(Palette.kjLine)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                Text(UILogicHistory.sparklineBottomTick)
                    .font(SamaraFont.num(metrics.tickFont, .semibold))
                    .foregroundStyle(Palette.kjLine)
                    .lineLimit(1)
            }
            .frame(width: gutter, height: plotHeight, alignment: .trailing)
            Canvas { context, size in
                HistorySparkline.draw(in: &context, size: size, values: values, top: top)
            }
            .frame(maxWidth: .infinity)
            .frame(height: plotHeight)
            .overlay(alignment: .topLeading) { capOverlay }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(UILogicHistory.sparklineSummary(peaks: values))
        .accessibilityIdentifier("history-sparkline")
    }

    /// `▲ 12 kJ` at the top edge over the highest off-scale day (true value, never clipped).
    @ViewBuilder
    private var capOverlay: some View {
        if let cap = UILogicHistory.sparklineCap(values: values, top: top) {
            GeometryReader { proxy in
                Text(cap.label)
                    .font(SamaraFont.num(metrics.tickFont, .semibold))
                    .foregroundStyle(Palette.weekKjLine)
                    .fixedSize()
                    .padding(.horizontal, 3)
                    .background(RoundedRectangle(cornerRadius: 3).fill(Palette.night.opacity(0.85)))
                    .position(x: HistorySparkline.capX(index: cap.index, count: values.count, width: proxy.size.width),
                              y: metrics.tickFont * 0.75)
            }
            .allowsHitTesting(false)
        }
    }

    /// Point x for a day index, kept far enough from the edges for the cap label.
    static func capX(index: Int, count: Int, width: CGFloat) -> CGFloat {
        let raw: CGFloat = count > 1 ? width * CGFloat(index) / CGFloat(count - 1) : width / 2
        let inset: CGFloat = min(30, width / 2)
        return min(max(raw, inset), width - inset)
    }

    static func draw(in context: inout GraphicsContext, size: CGSize, values: [Double?], top: Double) {
        let width: CGFloat = size.width
        let height: CGFloat = size.height
        guard width > 0, height > 0 else { return }

        var grid = Path()
        grid.move(to: CGPoint(x: 0, y: 0.5))
        grid.addLine(to: CGPoint(x: width, y: 0.5))
        grid.move(to: CGPoint(x: 0, y: height - 0.5))
        grid.addLine(to: CGPoint(x: width, y: height - 0.5))
        context.stroke(grid, with: .color(Palette.border), lineWidth: 1)

        let count = values.count
        guard count > 0 else { return }
        let step: CGFloat = count > 1 ? width / CGFloat(count - 1) : 0

        var line = Path()
        var penDown = false
        var dots: [CGPoint] = []
        for index in 0..<count {
            guard let value = values[index] else {
                penDown = false
                continue
            }
            let fraction = CGFloat(UILogicHistory.barFraction(value, top: top))
            let x: CGFloat = count > 1 ? step * CGFloat(index) : width / 2
            let y: CGFloat = height - fraction * height
            let point = CGPoint(x: x, y: y)
            if penDown {
                line.addLine(to: point)
            } else {
                line.move(to: point)
                penDown = true
            }
            dots.append(point)
        }
        context.stroke(line, with: .color(Palette.kjLine), style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
        for point in dots {
            let dot = Path(ellipseIn: CGRect(x: point.x - 1.5, y: point.y - 1.5, width: 3, height: 3))
            context.fill(dot, with: .color(Palette.kjLine))
        }
    }
}

// MARK: - Quick-jump card

/// Caption, `Thu 31 Dec · 6.5 kJ`, and the pin short name. One tap opens that day.
struct HistoryJumpCard: View {
    let kind: UILogicHistory.JumpKind
    let day: DayVM
    let peak: Double?
    let pinShortName: String
    let pinName: String
    let identifier: String
    let action: () -> Void

    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.caption)
                    .font(.system(size: metrics.pillFont, weight: .medium))
                    .foregroundStyle(kind == .recent ? Palette.nowGold : Palette.muted)
                Text(UILogicHistory.jumpLine(pillDate: day.pillDate, peak: peak))
                    .font(SamaraFont.num(metrics.plotValueFont + 2, .bold))
                    .foregroundStyle(Palette.text)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                Text(pinShortName)
                    .font(.system(size: metrics.pillFont, weight: .medium))
                    .foregroundStyle(Palette.muted)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Palette.surface))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.border, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(UILogicHistory.jumpLabel(kind: kind, daySpoken: day.spoken, pinName: pinName, peak: peak))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(identifier)
    }
}
