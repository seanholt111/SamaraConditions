import SamaraCore
import SwiftUI

/// `i` sheet, "About & Guides" (info spec v1, section 2). Presented by RootView with
/// `.sheet(isPresented: $model.showSources)`.
///
/// Two hero cards push the Waves and Heat (WBGT) explainers; the compact reference card holds
/// the datum, wind-arrow, reef and source notes, and its last row opens every source and the
/// licence credits (Open-Meteo CC BY 4.0, NOAA, Argonne WBGT, OpenStreetMap).
struct SourcesSheet: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var systemTypeSize

    var body: some View {
        NavigationStack {
            SourcesHomeView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .frame(minWidth: 44, minHeight: 44)
                            .accessibilityIdentifier("sources-done")
                    }
                }
        }
        .tint(Palette.kjLine)
        .dynamicTypeSize(model.dynamicTypeOverride ?? systemTypeSize)
        .preferredColorScheme(.dark)
    }
}

/// Root page of the sheet.
private struct SourcesHomeView: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 14) {
                // A navigation-bar large title cannot wrap, so at accessibility sizes it
                // truncated ("About & Gui…"). There the bar goes inline and empty and the
                // title moves here as a wrapping header; default sizes keep the large title.
                if typeSize.isAccessibilitySize {
                    Text(UILogicInfoExplainers.sheetTitle)
                        .font(.largeTitle.weight(.bold))
                        .foregroundStyle(.primary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("info-sheet-title")
                }

                NavigationLink {
                    WavesExplainerView()
                } label: {
                    InfoHeroCard(card: UILogicInfoExplainers.wavesCard, accent: Palette.kjLine)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(UILogicInfoExplainers.wavesCard.id)

                NavigationLink {
                    HeatExplainerView()
                } label: {
                    InfoHeroCard(card: UILogicInfoExplainers.heatCard, accent: Palette.nowGold)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(UILogicInfoExplainers.heatCard.id)

                referenceCard

                InfoParagraph(text: UILogicInfoExplainers.sheetFooter, size: InfoType.footnote, color: Palette.infoMuted)
                    .accessibilityIdentifier("info-footer")
            }
            .padding(.horizontal, 16)
            .padding(.top, 4)
            .padding(.bottom, 28)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sources-sheet")
        }
        .background(Palette.night.ignoresSafeArea())
        .navigationTitle(typeSize.isAccessibilitySize ? "" : UILogicInfoExplainers.sheetTitle)
        .navigationBarTitleDisplayMode(typeSize.isAccessibilitySize ? .inline : .large)
        .toolbarBackground(Palette.night, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private var referenceCard: some View {
        InfoCard {
            Text(UILogicInfoExplainers.referenceTitle.uppercased())
                .font(InfoType.font(InfoType.kicker, .bold, typeSize))
                .tracking(1.0)
                .foregroundStyle(Palette.nowGold)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(UILogicInfoExplainers.referenceTitle)
                .accessibilityAddTraits(.isHeader)
            InfoRowList(rows: UILogicInfoExplainers.referenceRows(dropBoxConfigured: FieldNoteConfig.endpoint != nil))
            Rectangle()
                .fill(Palette.infoBorder)
                .frame(height: 1)
                .accessibilityHidden(true)
            NavigationLink {
                SourcesCreditsView()
            } label: {
                HStack(alignment: .center, spacing: 8) {
                    Text(UILogicInfoExplainers.creditsLinkTitle)
                        .font(InfoType.font(InfoType.small, .semibold, typeSize))
                        .foregroundStyle(Palette.cream)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(InfoType.font(InfoType.small, .semibold, typeSize))
                        .foregroundStyle(Palette.kjLine)
                        .accessibilityHidden(true)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("info-credits-link")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("info-reference-card")
    }
}

/// A hero card: title with ›, one-line summary. The whole card is the tap target.
private struct InfoHeroCard: View {
    let card: UILogicInfoExplainers.HeroCard
    let accent: Color
    @Environment(\.dynamicTypeSize) var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(card.title)
                    .font(InfoType.font(InfoType.cardTitle, .bold, typeSize))
                    .foregroundStyle(Palette.cream)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(InfoType.font(InfoType.body, .bold, typeSize))
                    .foregroundStyle(accent)
                    .accessibilityHidden(true)
            }
            Text(card.summary)
                .font(InfoType.font(InfoType.small, .regular, typeSize))
                .foregroundStyle(Palette.infoBody)
                .lineSpacing(InfoType.small * InfoType.scale(typeSize) * 0.2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.infoCard))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(accent.opacity(0.45), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(card.title)
        .accessibilityValue(UILogicInfoExplainers.spoken(card.summary))
    }
}

/// Every source and the licence credits (the Build 5 sources text, kept whole).
struct SourcesCreditsView: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    private struct Block: Identifiable {
        let id: String
        let title: String
        let body: String
    }

    private static let blocks: [Block] = [
        Block(id: "what", title: "What this is", body: """
        A model of the water and the weather at Sámara and Carrillo. It is not a measurement and it is not a decision about the water. Beach flags and signs come first, before anything in the app. Stay away from the Río Sámara mouth at the east end of the beach.
        """),
        Block(id: "waves", title: "Waves", body: """
        Wave energy at each beach (kJ), break distance (ft, measured from the waterline) and breaker type (spilling, plunging or shore dump) come from a per-beach wave model fed by the Open-Meteo marine forecast. Energy uses the textbook formula, ρ g² Hs² T² / (32π), in kilojoules. The whisker on the break bar at the selected hour is the model's 10–90% range for break distance.
        """),
        Block(id: "uncertainty", title: "How sure the wave numbers are", body: UILogicInfoExplainers.exampleBadgeNote),
        Block(id: "map", title: "Map", body: """
        Relief shading is drawn from public elevation data. The dashed reef est. lines were traced by eye from satellite imagery. They are estimates, not charts: never use them for navigation. The color along the shoreline is wave energy on a fixed scale. A red triangle marks shore dump at that beach.
        """),
        Block(id: "wind", title: "Wind", body: """
        Wind is the Open-Meteo 10 m wind forecast, in km/h. The arrow follows the weather-map flow convention: it points where the wind blows toward, and the text names where it comes from. So ↙ with "from NE" is wind from the northeast blowing toward the southwest.
        """),
        Block(id: "heat", title: "Heat", body: """
        WBGT is computed with Liljegren's 2008 model from the Open-Meteo forecast for a grid cell near Sámara (9.877, −85.516), not from a thermometer on the sand. Sun uses the forecast shortwave and the 10 m wind. Shade sets the sun to zero and uses the 2 m wind. Open-Meteo's wet-bulb temperature is not used. Cool windows are daylight spans when sun WBGT is under 27.9 °C.
        """),
        Block(id: "rain", title: "Rain, cloud and UV", body: """
        Cloud cover, rain chance and the hourly UV index are the Open-Meteo forecast model. A morning run builds one file; the time in the ↻ pill is when that file was made.
        """),
        Block(id: "tides", title: "Tides", body: """
        Predicted astronomical tide from NOAA CO-OPS station 9684403, Puntarenas, datum MLLW. There is no Sámara gauge. Times are Costa Rica time, UTC−6, with no daylight saving.
        """),
        Block(id: "history", title: "Weather History", body: """
        Each past day since December 5, 2026 is a hindcast: the same wave model run on the forecasts archived for that day. It is a model of the day, not a record of it.
        """),
        Block(id: "notes", title: "Field notes", body: """
        A field note and the model values it was written against are saved on this phone. They are sent to a private drop-box only if one is set up; until then they stay on the phone. A note carries a random install number, never a name.
        """),
        Block(id: "notices", title: "Official notices", body: """
        IMN alerts are shown with their title and text, unchanged. The app does not rewrite them into advice.
        """),
        Block(id: "credit", title: "Credit", body: """
        Weather and wave data from Open-Meteo.com, CC BY 4.0. Tide predictions from NOAA, public domain. WBGT code includes software produced by UChicago Argonne, LLC under Contract No. DE-AC02-06CH11357 with the Department of Energy. Map coastline © OpenStreetMap contributors, ODbL.
        """),
    ]

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(SourcesCreditsView.blocks) { (block: Block) in
                    blockView(block)
                }
            }
            .padding(20)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("sources-credits")
        }
        .background(Palette.night.ignoresSafeArea())
        .navigationTitle("Sources & credits")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Palette.night, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
    }

    private func blockView(_ block: Block) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(block.title)
                .font(InfoType.font(17, .semibold, typeSize))
                .foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            Text(block.body)
                .font(InfoType.font(15, .regular, typeSize))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sources-block-" + block.id)
    }
}
