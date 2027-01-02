import SamaraCore
import SwiftUI

/// Day screen (Today / Forecast / Hindcast): header, day strip, reserved IMN slot, map, 6-pin
/// bar and the four-plot stack. Locked Round 6 option 1 (spec section 2).
struct TodayView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics
    /// Height available under the top bar.
    let availableHeight: CGFloat

    var body: some View {
        if let day = model.currentDay, let pin = model.selectedPin {
            let kind: DayKind = model.kind(of: day)
            if metrics.isAccessibility {
                ScrollView(.vertical) {
                    stack(day: day, pin: pin, kind: kind, plotHeights: metrics.plotH)
                        .padding(.bottom, 24)
                }
            } else {
                stack(
                    day: day, pin: pin, kind: kind,
                    plotHeights: DayFit.plotHeights(
                        metrics: metrics, availableHeight: availableHeight, showsMap: kind != .hindcast
                    )
                )
            }
        } else {
            EmptyStateView()
        }
    }

    private func stack(day: DayVM, pin: PinVM, kind: DayKind, plotHeights: [CGFloat]) -> some View {
        VStack(spacing: 0) {
            DayHeader()
                .frame(minHeight: metrics.headerH)
                .padding(.bottom, metrics.headerGap)
            DayStrip()
                .padding(.bottom, metrics.stripGap)
            AlertSlot()
                .frame(height: metrics.alertH)
                .padding(.bottom, metrics.alertGap)
            if kind != .hindcast {
                // The map and pin bar follow the shared scrub through `effectiveHour`.
                BeachMapView(mode: .day(day, hour: model.effectiveHour))
                    .frame(height: metrics.mapH)
                PinBar(mode: .day(day, hour: model.effectiveHour))
                    .padding(.bottom, metrics.pinBarGap)
            }
            DayPlotsStack(day: day, pin: pin, kind: kind, plotHeights: plotHeights)
            if kind == .hindcast {
                if metrics.isAccessibility {
                    HindcastFooter(day: day).padding(.top, 8)
                } else {
                    // Notes can be long; they scroll in the space left under the plots.
                    ScrollView(.vertical) {
                        HindcastFooter(day: day).padding(.top, 8)
                    }
                }
            }
            if !metrics.isAccessibility {
                Spacer(minLength: 0)
            }
        }
    }
}

/// Shrinks the four plots evenly when the screen is shorter than the spec budget, so the Day
/// screen never clips or scrolls at default type.
enum DayFit {
    static func plotHeights(metrics: LayoutMetrics, availableHeight: CGFloat, showsMap: Bool) -> [CGFloat] {
        let budget: [CGFloat] = metrics.plotH
        var fixed: CGFloat = metrics.headerH + metrics.headerGap + metrics.stripH + metrics.stripGap
        fixed += metrics.alertH + metrics.alertGap
        if showsMap { fixed += metrics.mapH + metrics.pinBarH + metrics.pinBarGap }
        fixed += metrics.timeChipH + metrics.timeChipGap + metrics.plotHeaderH * 4 + metrics.timeAxisH
        let total: CGFloat = budget.reduce(0, +)
        let room: CGFloat = availableHeight - fixed
        guard room < total, room > 0, total > 0 else { return budget }
        let factor: CGFloat = room / total
        return budget.map { ($0 * factor).rounded(.down) }
    }
}

// MARK: - Header

/// `Sámara · Carrillo` + the sync / state pill. No subtitle line.
struct DayHeader: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text("Sámara · Carrillo")
                .font(.system(size: metrics.titleFont, weight: .bold))
                .foregroundStyle(Palette.cream)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("title")
            Spacer(minLength: 4)
            SyncPill()
        }
    }
}

struct SyncPill: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        let pill = model.syncPill
        let color: Color = tint(pill.tone)
        Text(pill.text)
            .font(SamaraFont.num(metrics.pillFont, .semibold))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 8)
            .frame(height: max(metrics.headerH - 4, 16))
            .background(Palette.surface, in: Capsule())
            .overlay(Capsule().stroke(color.opacity(pill.tone == .normal ? 0.25 : 0.7), lineWidth: 1))
            .fixedSize()
            .accessibilityLabel(spoken(pill.text, pill.tone))
            .accessibilityIdentifier("sync-pill")
    }

    private func tint(_ tone: AppModel.SyncTone) -> Color {
        switch tone {
        case .normal: return Palette.text
        case .stale: return Palette.amber
        case .offline: return Palette.muted
        case .forecast: return Palette.tide
        case .hindcast: return Palette.nowGold
        }
    }

    /// The pill text itself is the accessibility label, so UI tests can read it.
    private func spoken(_ text: String, _ tone: AppModel.SyncTone) -> String {
        switch tone {
        case .normal, .stale, .offline, .forecast, .hindcast: return text
        }
    }
}

// MARK: - Day strip

/// `↺` + seven day chips. Horizontal 44 pt strip in the accessibility layout.
struct DayStrip: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        if metrics.isAccessibility {
            // Spec section 2 (AX3): horizontally scrollable 44 pt strip. Chips are sized so part
            // of the next chip always peeks at the trailing edge, under a short fade, so the
            // strip reads as "more this way"; trailing padding lets the last chip clear the fade.
            GeometryReader { proxy in
                let chipWidth = CGFloat(UILogicDayLayout.stripChipWidth(
                    available: Double(proxy.size.width),
                    leading: Double(DayStrip.ax3HistoryWidth),
                    spacing: Double(DayStrip.ax3Spacing),
                    minChip: Double(DayStrip.ax3MinChip),
                    chipCount: model.week.count
                ))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: DayStrip.ax3Spacing) {
                        historyButton.frame(width: DayStrip.ax3HistoryWidth)
                        ForEach(model.week) { day in
                            chip(day).frame(width: chipWidth)
                        }
                    }
                    .padding(.trailing, DayStrip.ax3Fade)
                }
                .mask { trailingFade }
            }
            .frame(height: metrics.stripH)
        } else {
            HStack(spacing: metrics.isCompact ? 3 : 4) {
                historyButton.frame(width: metrics.stripH + 2)
                ForEach(model.week) { day in
                    chip(day).frame(maxWidth: .infinity)
                }
            }
            .frame(height: metrics.stripH)
        }
    }

    // AX3 strip geometry (pt).
    static let ax3HistoryWidth: CGFloat = 52
    static let ax3Spacing: CGFloat = 6
    static let ax3MinChip: CGFloat = 80
    static let ax3Fade: CGFloat = 22

    /// Opaque, then fading out over the last `ax3Fade` points of the strip.
    private var trailingFade: some View {
        HStack(spacing: 0) {
            Rectangle().fill(Color.black)
            LinearGradient(
                colors: [Color.black, Color.black.opacity(0)],
                startPoint: .leading, endPoint: .trailing
            )
            .frame(width: DayStrip.ax3Fade)
        }
    }

    /// Invisible padding that lifts a short control to a 44 pt touch target without moving
    /// anything (P1 fix for the SE strips).
    private var touchPad: CGFloat { max(0, (44 - metrics.stripH) / 2) }

    private var historyButton: some View {
        let active: Bool = model.currentKind == .hindcast
        return Button {
            model.showHistory = true
        } label: {
            Text("↺")
                .font(.system(size: metrics.dayChipFont + 2, weight: .bold))
                .foregroundStyle(Palette.nowGold)
                .frame(maxWidth: .infinity)
                .frame(height: metrics.stripH)
                .background(active ? Palette.nowGold.opacity(0.16) : Palette.surface,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(Palette.nowGold.opacity(0.7), lineWidth: 1))
                .padding(.vertical, touchPad)
                .contentShape(Rectangle())
                .padding(.vertical, -touchPad)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Weather History, opens past days since December 5")
        .accessibilityIdentifier("history-button")
    }

    private func chip(_ day: DayVM) -> some View {
        let selected: Bool = model.currentDay?.id == day.id
        return Button {
            model.selectDay(day.id)
        } label: {
            Text(metrics.isCompact ? day.chipShort : day.chipLong)
                .font(SamaraFont.num(metrics.dayChipFont, selected ? .bold : .semibold))
                .foregroundStyle(selected ? Palette.text : Palette.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity)
                .frame(height: metrics.stripH)
                .background(selected ? Palette.activeFill : Palette.surface,
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .stroke(selected ? Palette.cream : Palette.border, lineWidth: 1))
                .padding(.vertical, touchPad)
                .contentShape(Rectangle())
                .padding(.vertical, -touchPad)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(day.spoken)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("day-chip-\(day.id)")
    }
}

// MARK: - IMN alert slot

/// Reserved fixed-height slot: the layout below never moves when an official notice arrives.
/// Idle shows a quiet right-aligned `IMN` only.
struct AlertSlot: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        if let alert = model.snapshot?.alerts.first {
            banner(alert)
        } else {
            HStack {
                Spacer()
                Text("IMN")
                    .font(.system(size: 8.6 * metrics.scale, weight: .semibold))
                    .foregroundStyle(Palette.muted.opacity(imnOK ? 0.75 : 0.35))
                    .accessibilityLabel(imnOK ? "IMN, no official notice" : "IMN feed unavailable")
                    .accessibilityIdentifier("imn-slot")
            }
            .frame(maxHeight: .infinity)
        }
    }

    private var imnOK: Bool { model.snapshot?.feeds.imnOK ?? true }

    private var touchPad: CGFloat { max(0, (44 - metrics.alertH) / 2) }

    private func banner(_ alert: AlertVM) -> some View {
        Button {
            model.selectedAlert = alert
        } label: {
            HStack(spacing: 0) {
                Rectangle().fill(Palette.amber).frame(width: 3)
                Text("⚠ IMN: \(alert.title) · official notice")
                    .font(.system(size: 10 * metrics.scale, weight: .semibold))
                    .foregroundStyle(Palette.amber)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, 6)
                Spacer(minLength: 0)
                Text("›")
                    .font(.system(size: 11 * metrics.scale, weight: .bold))
                    .foregroundStyle(Palette.amber)
                    .padding(.trailing, 6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.amber.opacity(0.14), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .padding(.vertical, touchPad)
            .contentShape(Rectangle())
            .padding(.vertical, -touchPad)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("IMN: \(alert.title), official notice")
        .accessibilityIdentifier("imn-banner")
    }
}
