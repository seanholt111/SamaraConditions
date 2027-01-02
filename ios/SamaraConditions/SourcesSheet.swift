import SwiftUI

/// `i` sheet (spec section 1, Sources row): where every layer comes from and how sure it is.
/// Presented by RootView with `.sheet(isPresented: $model.showSources)`.
struct SourcesSheet: View {
    @Environment(\.dismiss) private var dismiss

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
        Block(id: "uncertainty", title: "How sure the wave numbers are", body: """
        The reef shapes, beach slopes and shelter factors in the model are estimates. Read the numbers as a guide, not as a measurement. Field notes are how they get checked. Values marked Example data are placeholders that have not been checked against observations yet; the badge goes away on its own once a layer is checked.
        """),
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
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(SourcesSheet.blocks) { (block: Block) in
                        blockView(block)
                    }
                }
                .padding(20)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("sources-sheet")
            }
            .background(Palette.night)
            .navigationTitle("Sources")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .accessibilityIdentifier("sources-done")
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func blockView(_ block: Block) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(block.title)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Palette.text)
                .accessibilityAddTraits(.isHeader)
            Text(block.body)
                .font(.system(size: 15))
                .foregroundStyle(Palette.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
