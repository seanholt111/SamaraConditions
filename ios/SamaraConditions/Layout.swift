import SwiftUI

/// Row budgets from spec section 2 (Day), 3 (Week) and the Rev 1 gutters. One value type so
/// loading skeletons, the alert slot and the real rows use the same heights (no layout jumps).
struct LayoutMetrics: Equatable {
    enum SizeClass: Equatable {
        /// iPhone 17 class (402 pt wide and similar).
        case regular
        /// iPhone SE class (375×667).
        case compact
        /// Accessibility Dynamic Type sizes: vertical scroll, 44 pt day strip, 2×3 pin grid.
        case accessibility
    }

    var size: SizeClass
    /// Font multiplier; 1 except in the accessibility layout.
    var scale: CGFloat

    var isCompact: Bool { size == .compact }
    var isAccessibility: Bool { size == .accessibility }

    var sidePad: CGFloat { size == .regular ? 8 : 6 }

    // Day rows: height, then the gap below it.
    var topBarH: CGFloat { pick(30, 26, 44) }
    var topBarGap: CGFloat { pick(4, 2, 6) }
    var headerH: CGFloat { pick(22, 20, 34) }
    var headerGap: CGFloat { pick(3, 2, 6) }
    var stripH: CGFloat { pick(26, 22, 44) }
    var stripGap: CGFloat { pick(3, 3, 6) }
    var alertH: CGFloat { pick(16, 14, 22) }
    var alertGap: CGFloat { pick(3, 2, 4) }
    var mapH: CGFloat { pick(108, 78, 108) }
    var weekMapH: CGFloat { pick(96, 72, 96) }
    var pinBarH: CGFloat { pick(22, 20, 44) }
    var weekPinBarH: CGFloat { pick(22, 19, 44) }
    var pinBarGap: CGFloat { pick(3, 2, 6) }
    var timeChipH: CGFloat { pick(16, 15, 24) }
    var timeChipGap: CGFloat { 1 }
    var plotHeaderH: CGFloat { pick(15, 14, 24) }
    /// Clouds · Rain · UV, WBGT, Energy, Break + tide.
    var plotH: [CGFloat] {
        switch size {
        case .regular: return [110, 110, 112, 122]
        case .compact: return [80, 80, 84, 92]
        case .accessibility: return [150, 150, 150, 170]
        }
    }
    var timeAxisH: CGFloat { pick(17, 16, 24) }

    /// Shared Day plot gutters (Rev 1): same on iPhone 17 and SE so the scrub lines up 1:1.
    var padL: CGFloat { isAccessibility ? 52 : 36 }
    var padR: CGFloat { isAccessibility ? 52 : 37 }

    // Week rows.
    var weekWavesRowH: CGFloat { pick(64, 48, 96) }
    var weekWideRowH: CGFloat { pick(86, 62, 120) }
    var weekWavesLeftW: CGFloat { isAccessibility ? 76 : 50 }
    var weekWideLeftW: CGFloat { isAccessibility ? 96 : 64 }
    var weekWavesPadL: CGFloat { isAccessibility ? 56 : 39 }
    var weekWavesPadR: CGFloat { isAccessibility ? 52 : 35 }
    var weekHeatPadL: CGFloat { isAccessibility ? 50 : 34 }
    var weekHeatPadR: CGFloat { 6 }
    var weekRainPadL: CGFloat { isAccessibility ? 56 : 39 }
    var weekRainPadR: CGFloat { isAccessibility ? 58 : 40 }
    var weekTabH: CGFloat { pick(28, 24, 44) }

    // Type scale (pt). Ticks and scrub readouts never go under 11 pt.
    var titleFont: CGFloat { pick(17, 14.5, 24) }
    var tabFont: CGFloat { pick(13.5, 12.5, 19) }
    var plotValueFont: CGFloat { pick(11.8, 10.5, 17) }
    var plotHeaderFont: CGFloat { pick(11.2, 10.5, 16) }
    var tickFont: CGFloat { pick(11, 11, 15) }
    var readoutFont: CGFloat { pick(11, 11, 16) }
    var timeAxisFont: CGFloat { pick(9.4, 9.4, 13) }
    var chipFont: CGFloat { pick(9.6, 8.6, 15) }
    var pillFont: CGFloat { pick(10.5, 9.6, 16) }
    var dayChipFont: CGFloat { pick(10.5, 10, 17) }

    /// Height of the whole Day stack below the alert slot when the map is shown.
    var dayPlotsHeight: CGFloat {
        timeChipH + timeChipGap + plotHeaderH * 4 + plotH.reduce(0, +) + timeAxisH
    }

    var dayChromeHeight: CGFloat {
        topBarH + topBarGap + headerH + headerGap + stripH + stripGap + alertH + alertGap
    }

    private func pick(_ regular: CGFloat, _ compact: CGFloat, _ accessibility: CGFloat) -> CGFloat {
        switch size {
        case .regular: return regular
        case .compact: return compact
        case .accessibility: return accessibility
        }
    }

    static func resolve(width: CGFloat, height: CGFloat, dynamicType: DynamicTypeSize) -> LayoutMetrics {
        if dynamicType.isAccessibilitySize {
            return LayoutMetrics(size: .accessibility, scale: 1.5)
        }
        if width < 390 || height < 700 {
            return LayoutMetrics(size: .compact, scale: 1)
        }
        return LayoutMetrics(size: .regular, scale: 1)
    }
}

private struct LayoutMetricsKey: EnvironmentKey {
    static let defaultValue = LayoutMetrics(size: .regular, scale: 1)
}

extension EnvironmentValues {
    /// Set once by `RootView`; every screen reads it with `@Environment(\.layoutMetrics)`.
    var layoutMetrics: LayoutMetrics {
        get { self[LayoutMetricsKey.self] }
        set { self[LayoutMetricsKey.self] = newValue }
    }
}
