import SamaraCore
import SwiftUI

/// Values the History sheet draws for the selected pin, computed once per body pass.
struct HistoryContent {
    let days: [DayVM]
    let peaks: [Double?]
    /// Fixed token scale (spec Rev 2b), never from the data.
    let scaleTop: Double
    let months: [UILogicHistory.MonthBlock]
    let jumps: [UILogicHistory.Jump]
    let sparkRange: Range<Int>
    /// Days whose cell is marked `Example data` (see `BeachSnapshot.isExample(_:pin:day:)`).
    let exampleIDs: Set<String>

    init(days: [DayVM], pinID: Int, todayID: String, exampleIDs: Set<String> = []) {
        self.days = days
        self.exampleIDs = exampleIDs
        let peaks: [Double?] = days.map { $0.pin(pinID).peakKj }
        self.peaks = peaks
        self.scaleTop = UILogicHistory.scaleTop
        self.months = UILogicHistory.monthBlocks(dates: days.map { $0.start }, calendar: CostaRica.calendar)
        self.jumps = UILogicHistory.quickJumps(ids: days.map { $0.id }, peaks: peaks, todayID: todayID)
        self.sparkRange = UILogicHistory.lastSlice(count: days.count)
    }

    func peak(_ index: Int) -> Double? {
        peaks.indices.contains(index) ? peaks[index] : nil
    }

    var sparkPeaks: [Double?] { Array(peaks[sparkRange]) }
}

/// Weather History (spec section 7): every day from Dec 5 2026 through today for the selected pin.
/// Sheets do not inherit `\.layoutMetrics` from the root, so the sheet resolves its own from its
/// size and Dynamic Type; PinBar and the cells then get the compact / accessibility layouts.
struct WeatherHistorySheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        GeometryReader { proxy in
            WeatherHistoryContentView()
                .environment(\.layoutMetrics, resolvedMetrics(proxy.size))
        }
        .background(Palette.night.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("history-sheet")
    }

    private func resolvedMetrics(_ size: CGSize) -> LayoutMetrics {
        LayoutMetrics.resolve(
            width: size.width,
            height: size.height,
            dynamicType: model.dynamicTypeOverride ?? dynamicTypeSize
        )
    }
}

/// The sheet's content, laid out with the metrics `WeatherHistorySheet` resolved.
struct WeatherHistoryContentView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var notes: FieldNoteStore
    @Environment(\.layoutMetrics) private var metrics

    private var content: HistoryContent {
        let days: [DayVM] = model.snapshot?.historyDays(now: model.now) ?? []
        let pinID: Int = model.selectedPinID
        let example: Set<String> = Set(days.filter { model.isExample(.history, pin: pinID, day: $0) }.map { $0.id })
        return HistoryContent(days: days, pinID: pinID, todayID: model.todayID, exampleIDs: example)
    }

    var body: some View {
        let data = content
        VStack(alignment: .leading, spacing: 8) {
            header
            PinBar(mode: .plain)
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 14) {
                    if data.days.isEmpty {
                        Text("No history data")
                            .font(.system(size: metrics.plotHeaderFont, weight: .medium))
                            .foregroundStyle(Palette.muted)
                    } else {
                        calendar(data)
                        sparkline(data)
                        jumps(data)
                    }
                }
                .padding(.bottom, 24)
            }
        }
        .padding(.horizontal, metrics.sidePad)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: Header

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("Weather History")
                .font(.system(size: metrics.titleFont, weight: .bold))
                .foregroundStyle(Palette.cream)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
            if model.isExample(.history, pin: model.selectedPinID) {
                ExampleBadge(scale: metrics.scale)
            }
            Spacer(minLength: 8)
            Button {
                model.showHistory = false
            } label: {
                Text("Done")
                    .font(.system(size: metrics.pillFont, weight: .semibold))
                    .foregroundStyle(Palette.text)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Palette.surface))
                    .overlay(RoundedRectangle(cornerRadius: 7).stroke(Palette.border, lineWidth: 1))
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Done")
            .accessibilityIdentifier("history-close")
        }
    }

    // MARK: Calendar

    private func calendar(_ data: HistoryContent) -> some View {
        let noteIDs: Set<String> = Set(data.days.map { $0.id }.filter { notes.hasNote(on: $0) })
        return VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(data.months.enumerated()), id: \.offset) { item in
                HistoryMonthGrid(
                    month: item.element,
                    data: data,
                    pinName: model.selectedPin?.name ?? "",
                    todayID: model.todayID,
                    noteIDs: noteIDs,
                    open: { id in model.openHindcast(id) }
                )
            }
        }
    }

    // MARK: Sparkline

    private func sparkline(_ data: HistoryContent) -> some View {
        let values: [Double?] = data.sparkPeaks
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(UILogicHistory.sparklineTitle(dayCount: values.count))
                    .font(.system(size: metrics.plotHeaderFont, weight: .semibold))
                    .foregroundStyle(Palette.text)
                Text(model.selectedPin?.shortName ?? "")
                    .font(.system(size: metrics.plotHeaderFont, weight: .medium))
                    .foregroundStyle(Palette.muted)
                Spacer(minLength: 0)
            }
            .accessibilityHidden(true)
            HistorySparkline(values: values, top: data.scaleTop)
        }
    }

    // MARK: Quick jumps

    @ViewBuilder
    private func jumps(_ data: HistoryContent) -> some View {
        if !data.jumps.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                Text("Quick jumps")
                    .font(.system(size: metrics.plotHeaderFont, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                    .accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: jumpColumns, alignment: .leading, spacing: 8) {
                    ForEach(Array(data.jumps.enumerated()), id: \.offset) { item in
                        jumpCard(item.element, position: item.offset, data: data)
                    }
                }
            }
        }
    }

    private var jumpColumns: [GridItem] {
        let count = metrics.isAccessibility ? 1 : 2
        return Array(repeating: GridItem(.flexible(), spacing: 8, alignment: .leading), count: count)
    }

    @ViewBuilder
    private func jumpCard(_ jump: UILogicHistory.Jump, position: Int, data: HistoryContent) -> some View {
        if data.days.indices.contains(jump.index) {
            let day: DayVM = data.days[jump.index]
            HistoryJumpCard(
                kind: jump.kind,
                day: day,
                peak: data.peak(jump.index),
                pinShortName: model.selectedPin?.shortName ?? "",
                pinName: model.selectedPin?.name ?? "",
                identifier: "history-jump-\(position)",
                action: { model.openHindcast(day.id) }
            )
        }
    }
}
