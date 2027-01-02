import Foundation

/// Day-screen layout and gesture rules for the accessibility (AX3) layout (spec section 2 and
/// section 4 "Gesture Disambiguation"). Pure logic so the app's SwiftUI/UIKit glue stays thin.
public enum UILogicDayLayout {
    // MARK: Plot scrub vs vertical scroll

    /// A drag only scrubs once it is mostly horizontal: `|dx| > |dy| × 1.2`. Anything else
    /// (including no movement yet) yields to the vertical ScrollView.
    public static let axisRatio: Double = 1.2

    public static func dragScrubs(dx: Double, dy: Double) -> Bool {
        let ax = abs(dx), ay = abs(dy)
        guard ax > 0 else { return false }
        return ax > ay * axisRatio
    }

    // MARK: AX3 day strip

    /// Width of one day chip in the horizontally scrolling AX3 strip: the widest chip that
    /// still leaves `peek` (a fraction of one chip) of the next chip showing at the trailing
    /// edge, so the strip visibly continues. Never below `minChip`; at least one whole chip.
    ///
    /// Layout: `[leading] s [chip] s [chip] … s [peek of next chip]` across `available`.
    public static func stripChipWidth(
        available: Double, leading: Double, spacing: Double,
        minChip: Double, peek: Double = 0.4, chipCount: Int = 7
    ) -> Double {
        guard available > 0, chipCount > 0 else { return minChip }
        var best: Double = minChip
        for whole in 1...chipCount {
            let width = (available - leading - spacing * Double(whole + 1)) / (Double(whole) + peek)
            if width >= minChip { best = width } else { break }
        }
        // If every chip fits whole, no peek is needed (nothing to scroll to).
        let allFit = leading + Double(chipCount) * (minChip + spacing) <= available
        return allFit ? max(minChip, (available - leading - spacing * Double(chipCount)) / Double(chipCount)) : best
    }
}
