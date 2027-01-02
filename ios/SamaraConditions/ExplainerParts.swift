import SamaraCore
import SwiftUI

// Building blocks for the `i` sheet and its two explainers (info spec v1, section 1).
// All words and numbers come from `UILogicInfoExplainers` (SamaraCore).

/// Info-spec colors the Build 5 palette does not already have.
extension Palette {
    /// Card fill, info spec `#111C28`.
    static let infoCard = Color(hex: 0x111C28)
    /// Card border, info spec `#223548`.
    static let infoBorder = Color(hex: 0x223548)
    /// Body copy, info spec `#DCE6F0`.
    static let infoBody = Color(hex: 0xDCE6F0)
    /// Muted copy, info spec `#9FB2C4`.
    static let infoMuted = Color(hex: 0x9FB2C4)
}

/// Info typography (spec section 1) scaled with Dynamic Type. Tabular digits everywhere.
enum InfoType {
    static let kicker: CGFloat = 12
    static let title: CGFloat = 26
    static let section: CGFloat = 19
    static let cardTitle: CGFloat = 17
    static let body: CGFloat = 14.5
    static let small: CGFloat = 13
    static let footnote: CGFloat = 12

    static func scale(_ size: DynamicTypeSize) -> CGFloat {
        switch size {
        case .xSmall: return 0.85
        case .small: return 0.9
        case .medium: return 0.95
        case .large: return 1
        case .xLarge: return 1.1
        case .xxLarge: return 1.2
        case .xxxLarge: return 1.3
        case .accessibility1: return 1.5
        case .accessibility2: return 1.65
        case .accessibility3: return 1.8
        case .accessibility4: return 1.95
        case .accessibility5: return 2.1
        @unknown default: return 1
        }
    }

    static func font(_ base: CGFloat, _ weight: Font.Weight, _ size: DynamicTypeSize) -> Font {
        Font.system(size: base * scale(size), weight: weight).monospacedDigit()
    }
}

/// Inline `**bold**` Markdown from SamaraCore; falls back to the plain text.
func infoAttributed(_ text: String) -> AttributedString {
    let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
    if let parsed = try? AttributedString(markdown: text, options: options) {
        return parsed
    }
    return AttributedString(UILogicInfoExplainers.plain(text))
}

/// One paragraph of body copy. VoiceOver reads the units in words.
struct InfoParagraph: View {
    let text: String
    var size: CGFloat = InfoType.body
    var color: Color = Palette.infoBody
    @Environment(\.dynamicTypeSize) var typeSize

    var body: some View {
        Text(infoAttributed(text))
            .font(InfoType.font(size, .regular, typeSize))
            .foregroundStyle(color)
            .lineSpacing(size * InfoType.scale(typeSize) * 0.28)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityLabel(UILogicInfoExplainers.spoken(text))
    }
}

/// Rounded info card (spec: `#111C28`, border `#223548`, radius 16 pt).
struct InfoCard<Content: View>: View {
    var border: Color = Palette.infoBorder
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.infoCard))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(border, lineWidth: 1))
    }
}

/// A bundled diagram: one accessibility element with its summary sentence.
struct InfoDiagram: View {
    let diagram: UILogicInfoExplainers.Diagram
    let id: String

    var body: some View {
        Image(diagram.asset)
            .resizable()
            .aspectRatio(CGFloat(diagram.aspect), contentMode: .fit)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(diagram.voiceOver)
            .accessibilityAddTraits(.isImage)
            .accessibilityIdentifier(id)
    }
}

/// Label on the left, value on the right; stacks when the two do not fit on one line (AX sizes).
struct InfoRowView: View {
    let row: UILogicInfoExplainers.Row
    var labelWeight: Font.Weight = .regular
    var labelColor: Color = Palette.infoBody
    @Environment(\.dynamicTypeSize) var typeSize

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                label
                Spacer(minLength: 8)
                value.multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: 2) {
                label
                value.multilineTextAlignment(.leading)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(UILogicInfoExplainers.spoken(row.label + ": " + row.value))
        .accessibilityIdentifier(row.id)
    }

    private var label: some View {
        Text(row.label)
            .font(InfoType.font(InfoType.small, labelWeight, typeSize))
            .foregroundStyle(labelColor)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var value: some View {
        Text(row.value)
            .font(InfoType.font(InfoType.small, .regular, typeSize))
            .foregroundStyle(Palette.infoMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Rows separated by hairlines.
struct InfoRowList: View {
    let rows: [UILogicInfoExplainers.Row]
    var labelWeight: Font.Weight = .regular
    var labelColor: Color = Palette.infoBody

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { (row: UILogicInfoExplainers.Row) in
                InfoRowView(row: row, labelWeight: labelWeight, labelColor: labelColor)
                if row.id != rows.last?.id {
                    Rectangle()
                        .fill(Palette.infoBorder)
                        .frame(height: 1)
                        .accessibilityHidden(true)
                }
            }
        }
    }
}

/// Big-number tiles (3.7%, 0 buoys, 10–14 days, UV ≥ 3). Side by side; stacked at AX sizes.
struct InfoStatTiles: View {
    let stats: [UILogicInfoExplainers.Stat]
    @Environment(\.dynamicTypeSize) var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(stats) { (stat: UILogicInfoExplainers.Stat) in
                    tile(stat)
                }
            }
        } else {
            HStack(alignment: .top, spacing: 8) {
                ForEach(stats) { (stat: UILogicInfoExplainers.Stat) in
                    tile(stat)
                }
            }
        }
    }

    private func tone(_ value: Int) -> Color {
        switch value {
        case 1: return Palette.nowGold
        case 2: return Palette.uv
        default: return Palette.kjLine
        }
    }

    private func tile(_ stat: UILogicInfoExplainers.Stat) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(stat.value)
                .font(InfoType.font(22, .heavy, typeSize))
                .foregroundStyle(tone(stat.tone))
                .fixedSize(horizontal: false, vertical: true)
            Text(stat.caption)
                .font(InfoType.font(InfoType.footnote, .regular, typeSize))
                .foregroundStyle(Palette.infoMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.night.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(Palette.infoBorder, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(stat.spokenLabel)
        .accessibilityIdentifier(stat.id)
    }
}

/// One "day we checked" card: title, kJ · breaker pill, what the model and the beach showed.
struct InfoCheckedDayView: View {
    let day: UILogicInfoExplainers.CheckedDay
    @Environment(\.dynamicTypeSize) var typeSize

    private var tint: Color { day.breaker == "plunging" ? Palette.breakerPlunge : Palette.breakerSpill }
    private var pillText: Color { day.breaker == "plunging" ? Palette.breakerPlunge : Palette.kjLine }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    title
                    Spacer(minLength: 6)
                    pill
                }
                VStack(alignment: .leading, spacing: 4) {
                    title
                    pill
                }
            }
            InfoParagraph(text: day.body, size: InfoType.small, color: Palette.infoMuted)
        }
        .padding(11)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.night.opacity(0.55)))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).stroke(tint.opacity(0.45), lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(UILogicInfoExplainers.spoken(day.title + ". " + day.pill + ". " + day.body))
        .accessibilityIdentifier(day.id)
    }

    private var title: some View {
        Text(day.title)
            .font(InfoType.font(InfoType.small, .bold, typeSize))
            .foregroundStyle(Palette.cream)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var pill: some View {
        Text(day.pill)
            .font(InfoType.font(11.5, .bold, typeSize))
            .foregroundStyle(pillText)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tint.opacity(0.2)))
            .fixedSize()
    }
}

/// The WBGT band table: colored range chip on the left, words on the right.
struct InfoBandRow: View {
    let band: UILogicInfoExplainers.Band
    @Environment(\.dynamicTypeSize) var typeSize

    private var color: Color {
        Palette.wbgt.indices.contains(band.colorIndex) ? Palette.wbgt[band.colorIndex] : Palette.muted
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: 10) {
                chip
                Spacer(minLength: 8)
                words.multilineTextAlignment(.trailing)
            }
            VStack(alignment: .leading, spacing: 4) {
                chip
                words.multilineTextAlignment(.leading)
            }
        }
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(UILogicInfoExplainers.spoken(band.range + ": " + band.words))
        .accessibilityIdentifier(band.id)
    }

    private var chip: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(color)
                .frame(width: 9 * InfoType.scale(typeSize), height: 9 * InfoType.scale(typeSize))
            Text(band.range)
                .font(InfoType.font(InfoType.footnote, .bold, typeSize))
                .foregroundStyle(Palette.text)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(color.opacity(0.2)))
        .fixedSize()
    }

    private var words: some View {
        Text(band.words)
            .font(InfoType.font(InfoType.small, .regular, typeSize))
            .foregroundStyle(Palette.infoMuted)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// One numbered explainer section: diagram first, then the words.
struct InfoSectionView: View {
    let section: UILogicInfoExplainers.Section
    @Environment(\.dynamicTypeSize) var typeSize

    var body: some View {
        InfoCard {
            Text(section.title)
                .font(InfoType.font(InfoType.section, .bold, typeSize))
                .foregroundStyle(Palette.cream)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(section.id + "-title")
            if let diagram = section.diagram {
                InfoDiagram(diagram: diagram, id: section.id + "-diagram")
            }
            ForEach(section.body.indices, id: \.self) { (index: Int) in
                InfoParagraph(text: section.body[index])
            }
            if !section.rows.isEmpty {
                InfoRowList(rows: section.rows, labelWeight: .bold, labelColor: Palette.cream)
            }
            if !section.stats.isEmpty {
                InfoStatTiles(stats: section.stats)
            }
            ForEach(section.days) { (day: UILogicInfoExplainers.CheckedDay) in
                InfoCheckedDayView(day: day)
            }
            if !section.bands.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(section.bands) { (band: UILogicInfoExplainers.Band) in
                        InfoBandRow(band: band)
                    }
                }
            }
            ForEach(section.after.indices, id: \.self) { (index: Int) in
                InfoParagraph(text: section.after[index])
            }
            if let footnote = section.footnote {
                InfoParagraph(text: footnote, size: InfoType.small, color: Palette.infoMuted)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(section.id)
    }
}

/// A whole explainer page (Waves or Heat): kicker, headline, intro, sections, footer.
struct ExplainerPageView: View {
    let page: UILogicInfoExplainers.Page
    @Environment(\.dynamicTypeSize) var typeSize

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(page.kicker.uppercased())
                        .font(InfoType.font(InfoType.kicker, .bold, typeSize))
                        .tracking(1.2)
                        .foregroundStyle(Palette.nowGold)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(page.kicker)
                    Text(page.headline)
                        .font(InfoType.font(InfoType.title, .bold, typeSize))
                        .foregroundStyle(Palette.cream)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier(page.id + "-headline")
                    InfoParagraph(text: page.intro)
                }
                ForEach(page.sections) { (section: UILogicInfoExplainers.Section) in
                    InfoSectionView(section: section)
                }
                Rectangle()
                    .fill(Palette.infoBorder)
                    .frame(height: 1)
                    .accessibilityHidden(true)
                InfoParagraph(text: page.footer, size: InfoType.footnote, color: Palette.infoMuted)
                    .accessibilityIdentifier(page.id + "-footer")
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(page.id)
        }
        .background(Palette.night.ignoresSafeArea())
        .navigationTitle(page.navTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Palette.night, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }
}
