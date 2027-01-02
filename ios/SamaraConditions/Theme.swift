import SamaraCore
import SwiftUI

/// Build 5 design tokens (spec section 9, Rev 1).
enum Palette {
    static let night = Color(hex: 0x0A0E14)
    static let surface = Color(hex: 0x111A24)
    static let track = Color(hex: 0x141D28)
    static let activeFill = Color(hex: 0x1F3A52)
    static let border = Color(hex: 0x1F2E3D)
    static let text = Color(hex: 0xF2F2F0)
    static let cream = Color(hex: 0xFFF5D0)
    static let muted = Color(hex: 0x8E9BAA)
    static let tick = Color(hex: 0x9BB0C4)
    static let nowGold = Color(hex: 0xFAD564)
    /// Day energy line and Day energy axis.
    static let kjLine = Color(hex: 0x78D4E6)
    /// Week energy line and Week right kJ axis.
    static let weekKjLine = Color(hex: 0x9CE5F5)
    /// Break-distance axis on Day and Week.
    static let axisBreak = Color(hex: 0xF2F2F0)
    /// Sequential kJ scale for the map glow and History bars. Separate from breaker colors.
    static let kjSeq: [Color] = [Color(hex: 0x67C5D6), Color(hex: 0x3E8ED0), Color(hex: 0x5A67D8), Color(hex: 0x8858E0)]
    static let breakerSpill = Color(hex: 0x4E9AA8)
    static let breakerPlunge = Color(hex: 0xE59A38)
    /// Shore dump ONLY.
    static let breakerDump = Color(hex: 0xE5484D)
    /// Surging: neutral slate bar with a 45° hatch. Not a warning hue.
    static let breakerSurge = Color(hex: 0x8A94A6)
    /// Flat (no breaking waves): no bar, a thin 2 pt tick on the 0 ft line.
    static let breakerFlat = Color(hex: 0x5A6270)
    static let uv = Color(hex: 0xD96BFF)
    static let tide = Color(hex: 0x85C7F2)
    static let reefEst = Color(hex: 0xD9A86C)
    static let wbgt: [Color] = [Color(hex: 0xE8C33A), Color(hex: 0xE5851E), Color(hex: 0xCC4D43), Color(hex: 0xA83B78)]
    static let wbgtSun = Color(hex: 0xFFF4DC)
    static let wbgtShade = Color.white
    /// Stale sync pill and the IMN banner.
    static let amber = Color(hex: 0xF98C0A)
    /// Dark glass behind map pills and scrub readouts.
    static let glass = Color(hex: 0x07101A)
    static let glassBorder = Color(hex: 0x263B50)
    static let readoutGlass = Color(hex: 0x0B131E)
    /// Cloud bars (neutral) and the rain share of a bar.
    static let cloudBar = Color(hex: 0x4A5563)
    static let rainBar = Color(hex: 0x3E8ED0)

    static func breaker(_ kind: BreakerKind?) -> Color {
        switch kind {
        case .spilling: return breakerSpill
        case .plunging: return breakerPlunge
        case .shoreDump: return breakerDump
        case .surging: return breakerSurge
        case .flat: return breakerFlat
        case nil: return muted.opacity(0.4)
        }
    }

    /// Sequential kJ color. The stops are design tokens (UILogicKjScale.glowStops, spec Rev 2):
    /// a color scale for drawing, not ratings.
    static func kjSequential(_ kj: Double?) -> Color {
        guard let kj else { return muted }
        return kjSeq[min(max(UILogicKjScale.glowIndex(kj), 0), kjSeq.count - 1)]
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

enum SamaraFont {
    /// Fixed-size system font with tabular digits. Sizes come from `LayoutMetrics`, which
    /// already accounts for the accessibility layout.
    static func num(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight).monospacedDigit()
    }
}

/// `Example data` honesty badge. Show it on a layer while `BeachSnapshot.isExample(layer, pin:, day:)`
/// is true: bundled fixture, a feed flagged not ok in the file's `sources`, or a day with
/// `complete == false`. Real published data with every feed ok shows no badge.
struct ExampleBadge: View {
    var compact = false
    var scale: CGFloat = 1

    var body: some View {
        Text(compact ? "Ex." : "Example data")
            .font(.system(size: 8.6 * scale, weight: .bold))
            .foregroundStyle(Palette.tick)
            .padding(.horizontal, 5 * scale)
            .padding(.vertical, 1.5 * scale)
            .overlay(RoundedRectangle(cornerRadius: 4 * scale).stroke(Palette.glassBorder, lineWidth: 1))
            .fixedSize()
            .accessibilityLabel("Example data")
            .accessibilityIdentifier("example-badge")
    }
}
