import SamaraCore
import SwiftUI
import UIKit

/// Week screen below the app's top bar (spec sections 3 and 4): header, `Waves | Heat | Rain · UV`
/// sub-tabs, seven aligned day rows with one shared scrub hairline, and a time axis.
struct WeekView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        VStack(spacing: metrics.isCompact ? 3 : 5) {
            WeekHeader()
            WeekTabBar()
            if metrics.isAccessibility {
                ScrollView(.vertical) {
                    tabBody
                        .padding(.bottom, 16)
                        // Exactly the screen width: a child that is still too wide can never
                        // widen the whole stack and push the day labels off the left edge.
                        .containerRelativeFrame(.horizontal, alignment: .leading)
                }
            } else {
                tabBody
                Color.clear
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .onTapGesture { model.clearWeekScrub() }
            }
        }
        .sensoryFeedback(.selection, trigger: model.weekScrub?.hour)
        // The rows, pills and time chip just left the screen: tell accessibility clients
        // (VoiceOver, UI tests) to re-read the tree now instead of serving the old elements.
        .onChange(of: model.weekTab) { _, _ in WeekView.postLayoutChanged() }
        .onChange(of: model.weekScrub == nil) { _, cleared in
            if cleared { WeekView.postLayoutChanged() }
        }
    }

    /// Posted on the next main-queue turn so the new tree is committed first.
    private static func postLayoutChanged() {
        DispatchQueue.main.async {
            UIAccessibility.post(notification: .layoutChanged, argument: nil)
        }
    }

    @ViewBuilder private var tabBody: some View {
        switch model.weekTab {
        case .waves: WeekWavesTab()
        case .heat: WeekHeatTab()
        case .rainUV: WeekRainTab()
        }
    }
}

// MARK: - Header and tabs

struct WeekHeader: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) {
                title
                history
                Spacer(minLength: 4)
                span
            }
            VStack(alignment: .leading, spacing: 4) {
                title
                HStack(spacing: 6) {
                    history
                    Spacer(minLength: 4)
                    span
                }
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { model.clearWeekScrub() }
    }

    private var title: some View {
        Text("Sámara · Carrillo")
            .font(.system(size: metrics.titleFont, weight: .bold))
            .foregroundColor(Palette.cream)
            .lineLimit(1)
            .fixedSize()
    }

    private var history: some View {
        Button {
            model.showHistory = true
        } label: {
            Text("↺ History")
                .font(.system(size: metrics.pillFont, weight: .bold))
                .foregroundColor(Palette.nowGold)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(Palette.nowGold.opacity(0.8), lineWidth: 1)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Weather History, opens past days since December 5")
        .accessibilityIdentifier("week-history-button")
    }

    private var span: some View {
        Text(model.weekSpan)
            .font(SamaraFont.num(metrics.pillFont, .semibold))
            .foregroundColor(Palette.text)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Palette.surface))
            .overlay(
                RoundedRectangle(cornerRadius: 7, style: .continuous).stroke(Palette.border, lineWidth: 1)
            )
            .accessibilityIdentifier("week-span")
    }
}

struct WeekTabBar: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppModel.WeekTab.allCases, id: \.self) { tab in
                tabButton(tab)
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.track))
    }

    private func tabButton(_ tab: AppModel.WeekTab) -> some View {
        let selected = model.weekTab == tab
        return Button {
            model.weekTab = tab
        } label: {
            Text(tab.title)
                .font(.system(size: metrics.tabFont, weight: .semibold))
                .foregroundColor(selected ? Palette.text : Palette.muted)
                .lineLimit(1)
                .frame(maxWidth: .infinity)
                .frame(height: metrics.weekTabH)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(selected ? Palette.activeFill : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("week-tab-\(tab.slug)")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

// MARK: - Tab bodies

struct WeekWavesTab: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        let days = model.week
        VStack(spacing: metrics.isCompact ? 2 : 3) {
            BeachMapView(mode: .week(days))
                .frame(height: metrics.weekMapH)
            PinBar(mode: .week(days))
            WeekWavesLegend()
            WeekTimeChipRow(leftWidth: metrics.weekWavesLeftW, padL: metrics.weekWavesPadL,
                            padR: metrics.weekWavesPadR, step: AppModel.WeekTab.waves.scrubStepHours)
            WeekWavesRows()
            WeekTimeAxis(leftWidth: metrics.weekWavesLeftW, padL: metrics.weekWavesPadL,
                         padR: metrics.weekWavesPadR)
        }
    }
}

struct WeekHeatTab: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        VStack(spacing: metrics.isCompact ? 2 : 3) {
            WeekPlotHeaderLine(
                text: UILogicWeekReadout.heatHeader,
                showSunset: true,
                showBadge: model.isExample(.wbgt)
            )
            WeekTimeChipRow(leftWidth: metrics.weekWideLeftW, padL: metrics.weekHeatPadL,
                            padR: metrics.weekHeatPadR, step: AppModel.WeekTab.heat.scrubStepHours)
            WeekHeatRows()
            WeekTimeAxis(leftWidth: metrics.weekWideLeftW, padL: metrics.weekHeatPadL,
                         padR: metrics.weekHeatPadR)
        }
    }
}

struct WeekRainTab: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        let uvTop = UILogicWeekReadout.uvAxisTop(maxUV: WeekRainRows.maxUV(model.week))
        VStack(spacing: metrics.isCompact ? 2 : 3) {
            WeekPlotHeaderLine(
                text: UILogicWeekReadout.rainHeader(uvTop: uvTop),
                showSunset: true,
                showBadge: model.isExample(.cloudsRainUV)
            )
            WeekTimeChipRow(leftWidth: metrics.weekWideLeftW, padL: metrics.weekRainPadL,
                            padR: metrics.weekRainPadR, step: AppModel.WeekTab.rainUV.scrubStepHours)
            WeekRainRows()
            WeekTimeAxis(leftWidth: metrics.weekWideLeftW, padL: metrics.weekRainPadL,
                         padR: metrics.weekRainPadR)
        }
    }
}

// MARK: - Legend, header line, time axis

/// `— kJ  ■ spill  ■ plunge  ■ dump  ┆ sunset` + `Example data`. Every color has its word.
struct WeekWavesLegend: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        let pin = model.selectedPinID
        let example = model.isExample(.energy, pin: pin) || model.isExample(.breakTide, pin: pin)
        // One line whenever it fits (spec: 1-line compact legend). At AX3 the keys wrap onto a
        // second line, then the badge onto a third, so nothing is wider than the screen.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                breakKeys
                dumpAndSunset
                Spacer(minLength: 4)
                if example { ExampleBadge() }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) { breakKeys }
                HStack(spacing: 8) {
                    dumpAndSunset
                    Spacer(minLength: 4)
                    if example { ExampleBadge() }
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) { breakKeys }
                HStack(spacing: 8) { dumpAndSunset }
                if example { ExampleBadge() }
            }
        }
        .lineLimit(1)
        .contentShape(Rectangle())
        .onTapGesture { model.clearWeekScrub() }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("week-legend")
    }

    @ViewBuilder private var breakKeys: some View {
        item(mark: "—", color: Palette.weekKjLine, word: "kJ")
        item(mark: "■", color: Palette.breakerSpill, word: "spill")
        item(mark: "■", color: Palette.breakerPlunge, word: "plunge")
    }

    @ViewBuilder private var dumpAndSunset: some View {
        item(mark: "■", color: Palette.breakerDump, word: "dump")
        item(mark: "┆", color: Palette.nowGold, word: "sunset")
    }

    private func item(mark: String, color: Color, word: String) -> some View {
        HStack(spacing: 3) {
            Text(mark).foregroundColor(color)
            Text(word).foregroundColor(Palette.muted)
        }
        .font(.system(size: metrics.pillFont, weight: .semibold))
        .fixedSize()
    }
}

/// Heat and Rain · UV header line with the optional `┆ sunset` key and `Example data` badge.
struct WeekPlotHeaderLine: View {
    let text: String
    let showSunset: Bool
    let showBadge: Bool

    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        HStack(spacing: 6) {
            Text(text)
                .font(.system(size: metrics.plotHeaderFont, weight: .semibold))
                .foregroundColor(Palette.text)
                .lineLimit(metrics.isAccessibility ? 3 : 1)
                .minimumScaleFactor(metrics.isAccessibility ? 1 : 0.9)
            Spacer(minLength: 4)
            if showSunset {
                Text(UILogicWeekReadout.sunsetKey)
                    .font(.system(size: metrics.pillFont, weight: .semibold))
                    .foregroundColor(Palette.nowGold)
                    .fixedSize()
            }
            if showBadge { ExampleBadge() }
        }
        .padding(.horizontal, 4)
        .contentShape(Rectangle())
        .onTapGesture { model.clearWeekScrub() }
    }
}

/// `12a 6a 12p 6p 12a`, aligned with the plot edges of the current tab.
struct WeekTimeAxis: View {
    let leftWidth: CGFloat
    let padL: CGFloat
    let padR: CGFloat

    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    private static let hours: [Int] = [0, 6, 12, 18, 24]

    var body: some View {
        GeometryReader { geo in
            ForEach(WeekTimeAxis.hours, id: \.self) { hour in
                Text(UILogicUnits.axisClock(hour: hour))
                    .font(SamaraFont.num(metrics.timeAxisFont, .medium))
                    .foregroundColor(Palette.muted)
                    .fixedSize()
                    .position(x: x(hour: hour, width: geo.size.width), y: geo.size.height / 2)
            }
        }
        .frame(height: metrics.timeAxisH)
        .contentShape(Rectangle())
        .onTapGesture { model.clearWeekScrub() }
        .accessibilityHidden(true)
    }

    private func x(hour: Int, width: CGFloat) -> CGFloat {
        let left = leftWidth + padL
        let right = width - padR
        return left + (right - left) * CGFloat(hour) / 24
    }
}
