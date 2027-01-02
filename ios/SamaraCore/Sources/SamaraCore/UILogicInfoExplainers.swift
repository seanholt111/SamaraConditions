import Foundation

/// The `i` sheet and its two explainers (info spec v1): every word and every number they show,
/// in one place, with the VoiceOver sentence for each diagram (spec section 5).
///
/// Body strings may mark emphasis with `**…**` (inline Markdown). Use `plain(_:)` to drop the
/// markers and `spoken(_:)` to turn units and symbols into words for VoiceOver.
/// The numbers are final Build 5 values (textbook wave-energy formula); tests re-derive the
/// checked-days figures from the model parity fixture so they cannot drift.
public enum UILogicInfoExplainers {
    // MARK: - Figures (single source of every number on the explainers)

    public enum Figures {
        // Part 1 · bay and swell window
        public static let townFacingDeg = 157
        public static let townWindowFromDeg = 147
        public static let townWindowToDeg = 225

        // Part 2 · reef + tide filter, same typical December swell at Sámara town
        public static let reefNearFt = 2_850
        public static let reefFarFt = 3_450
        public static let reefBreaksLowTide = 56
        public static let reefImagesLowTide = 57
        public static let reefBreaksHighTide = 31
        public static let reefImagesHighTide = 39
        public static let swellPrimaryM = 0.70
        public static let swellPrimaryS = 8.8
        public static let swellPrimaryFromDeg = 192
        public static let swellSecondaryM = 0.38
        public static let swellSecondaryS = 12.1
        public static let swellSecondaryFromDeg = 227
        public static let lowTideTableFt = 0.9
        public static let highTideTableFt = 8.3
        /// Pipeline value at the 0.9 ft table tide (kJ, textbook formula).
        public static let reefLowTideKj = 1.7165
        /// Pipeline value at the 8.3 ft table tide (kJ, textbook formula).
        public static let reefHighTideKj = 5.3478

        // Part 3 · slopes and tide
        public static let slopePhotos = 137
        public static let slopePhotoYears = "2019–2026"
        public static let townSlope = 65
        public static let carrilloSlopeSteep = 37
        public static let carrilloSlopeGentle = 40
        public static let localTideFactor = 0.78
        public static let tableHighExampleFt = 8.3
        public static let localHighExampleFt = 6.5
        public static let shoreDumpWithinFt = 50

        // Part 5 · sources
        public static let altimeterPasses = 13
        public static let altimeterRadiusKm = 50
        public static let altimeterDiffCm = 8
        public static let landGridM = 30
        public static let seaGridM = 460
        public static let laserReadings = 60
        public static let boats = 3

        // Part 6 · coverage and buoys
        public static let surfZoneCoveredPercent = 3.7
        public static let surfZoneWidthM = 150
        public static let coverageRadiusM = 50
        public static let pacificWaveBuoys = 0
        public static let buoySearchKm = 1_000
        public static let nearestWaveBuoyKm = 874

        // Part 7 · days checked against the beach (model parity fixture values)
        public static let dec31TownDailyKj = 3.2705
        public static let dec31TownLowKj = 1.8919
        public static let dec31TownLowHour = 15
        public static let dec31TownHighKj = 6.6339
        public static let dec31TownHighHour = 9
        public static let dec31TownBreakNearFt = 81
        public static let dec31TownBreakFarFt = 127
        public static let dec31WindLowKmh = 33
        public static let dec31WindHighKmh = 35
        public static let jan1EastDailyKj = 5.1297
        public static let jan1EastLowKj = 3.7206
        public static let jan1EastLowHour = 16
        public static let jan1EastBreakNearFt = 55
        public static let jan1EastBreakFarFt = 73

        // Heat
        public static let thermometerExampleC = 30
        public static let shadeGapLowC = 3
        public static let shadeGapHighC = 5
        /// Same line the app uses for cool windows (sun WBGT under this, in daylight).
        public static let coolWindowUnderC = 27.9
        public static let acclimatizeLowDays = 10
        public static let acclimatizeHighDays = 14
        public static let waterBreakMinutes = 20
        public static let uvProtectionFrom = 3
        public static let latitudeN = 9.9
        public static let middayUVLow = 8
        public static let middayUVHigh = 11
    }

    /// "about 1.7 kJ" style: one decimal, unit kept.
    public static func kj(_ value: Double) -> String { UILogicUnits.kj(value) }

    /// "1.7 kilojoules"
    public static func spokenKj(_ value: Double) -> String { UILogicUnits.spokenKj(value) }

    // MARK: - Content types

    public struct Row: Equatable, Sendable, Identifiable {
        public let id: String
        public let label: String
        public let value: String
        public init(id: String, label: String, value: String) {
            self.id = id
            self.label = label
            self.value = value
        }
    }

    public struct Stat: Equatable, Sendable, Identifiable {
        public let id: String
        public let value: String
        public let caption: String
        /// 0 = kJ cyan, 1 = gold, 2 = UV violet (view maps it to a palette color).
        public let tone: Int
        public let spokenLabel: String
        public init(id: String, value: String, caption: String, tone: Int, spokenLabel: String) {
            self.id = id
            self.value = value
            self.caption = caption
            self.tone = tone
            self.spokenLabel = spokenLabel
        }
    }

    public struct CheckedDay: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        /// "3.3 kJ · spilling"
        public let pill: String
        /// Breaker kind for the pill color: "spilling" or "plunging".
        public let breaker: String
        public let body: String
        public init(id: String, title: String, pill: String, breaker: String, body: String) {
            self.id = id
            self.title = title
            self.pill = pill
            self.breaker = breaker
            self.body = body
        }
    }

    public struct Band: Equatable, Sendable, Identifiable {
        public let id: String
        public let range: String
        public let words: String
        /// Index into the app's WBGT band colors (0…3).
        public let colorIndex: Int
        public init(id: String, range: String, words: String, colorIndex: Int) {
            self.id = id
            self.range = range
            self.words = words
            self.colorIndex = colorIndex
        }
    }

    public struct Diagram: Equatable, Sendable {
        /// Asset catalog image name.
        public let asset: String
        /// Points; the PNGs are drawn at 362 pt wide.
        public let aspect: Double
        public let voiceOver: String
        public init(asset: String, aspect: Double, voiceOver: String) {
            self.asset = asset
            self.aspect = aspect
            self.voiceOver = voiceOver
        }
    }

    public struct Section: Equatable, Sendable, Identifiable {
        /// Accessibility identifier, e.g. "explainer-waves-2".
        public let id: String
        public let title: String
        /// Drawn first, before any text (spec: picture before words).
        public let diagram: Diagram?
        public let body: [String]
        public let rows: [Row]
        public let stats: [Stat]
        public let days: [CheckedDay]
        public let bands: [Band]
        /// Paragraphs after the rows / stats / days / bands.
        public let after: [String]
        /// Small muted note at the end of the card.
        public let footnote: String?

        public init(
            id: String, title: String, diagram: Diagram? = nil, body: [String] = [], rows: [Row] = [],
            stats: [Stat] = [], days: [CheckedDay] = [], bands: [Band] = [], after: [String] = [],
            footnote: String? = nil
        ) {
            self.id = id
            self.title = title
            self.diagram = diagram
            self.body = body
            self.rows = rows
            self.stats = stats
            self.days = days
            self.bands = bands
            self.after = after
            self.footnote = footnote
        }
    }

    public struct Page: Equatable, Sendable, Identifiable {
        public let id: String
        /// Short title for the navigation bar.
        public let navTitle: String
        public let kicker: String
        public let headline: String
        public let intro: String
        public let sections: [Section]
        public let footer: String
    }

    public struct HeroCard: Equatable, Sendable, Identifiable {
        public let id: String
        public let title: String
        public let summary: String
    }

    // MARK: - `i` sheet (spec section 2)

    public static let sheetTitle = "About & Guides"

    public static let wavesCard = HeroCard(
        id: "info-waves-card",
        title: "How Sámara Waves Work",
        summary: "The reef, swell direction, beach slopes (1:\(Figures.townSlope) vs 1:\(Figures.carrilloSlopeSteep)–1:\(Figures.carrilloSlopeGentle)), why only \(percent(Figures.surfZoneCoveredPercent)) of the surf floor is mapped, and days we checked."
    )

    public static let heatCard = HeroCard(
        id: "info-heat-card",
        title: "How Heat (WBGT) Works",
        summary: "Air temp, humidity, sun & wind; why shade drops \(Figures.shadeGapLowC)–\(Figures.shadeGapHighC)°C; cool windows; kids, acclimatization & UV at \(oneDecimal(Figures.latitudeN))°N."
    )

    public static let referenceTitle = "Sources, Datum & Caveats"

    /// The five reference rows. `dropBoxConfigured` is `FieldNoteConfig.endpoint != nil`; while no
    /// drop box is set up, notes stay on the phone and the row says so.
    public static func referenceRows(dropBoxConfigured: Bool) -> [Row] {
        [
            Row(id: "info-ref-tide", label: "Tide datum", value: "NOAA Puntarenas MLLW (local ×\(twoDecimals(Figures.localTideFactor)))"),
            Row(id: "info-ref-wind", label: "Wind arrow", value: "↙ points where wind blows"),
            Row(id: "info-ref-reef", label: "Reef dashes", value: "Traced from imagery (est.)"),
            Row(id: "info-ref-weather", label: "Weather & UV", value: "Open-Meteo · IMN alerts"),
            Row(
                id: "info-ref-notes", label: "Field notes",
                value: dropBoxConfigured ? "Phone, then private drop-box (no iCloud)" : "Saved on this phone (no iCloud)"
            ),
        ]
    }

    public static let creditsLinkTitle = "All sources & credits"

    public static let sheetFooter = "Models estimate area conditions — not a buoy or beach thermometer. Flags and lifeguards on the sand always win."

    /// Replaces the old "Example data" sentence on the sources page.
    public static let exampleBadgeNote = "The reef shapes, beach slopes and shelter factors in the model are estimates. Read the numbers as a guide, not as a measurement. Field notes are how they get checked. An Example data badge appears only in three cases: on the sample data built into the app for tests and previews, on a layer whose data feed did not come through, or on a day the data file marks as incomplete."

    // MARK: - Waves explainer (spec section 3)

    public static let reefTideVoiceOver = "Low tide and high tide at the Sámara town reef. At low tide, about \(spokenKj(Figures.reefLowTideKj)) reaches the beach; at high tide, about \(spokenKj(Figures.reefHighTideKj)). Satellite photos caught the reef breaking in \(Figures.reefBreaksLowTide) of \(Figures.reefImagesLowTide) low-tide images and \(Figures.reefBreaksHighTide) of \(Figures.reefImagesHighTide) high-tide images."

    public static let waves = Page(
        id: "explainer-waves",
        navTitle: "Waves",
        kicker: "How Sámara & Carrillo Waves Work",
        headline: "Two bays, one hidden reef, six very different beaches.",
        intro: "No wave-measuring buoy sits within \(thousands(Figures.buoySearchKm)) km of Sámara in the Pacific. Here is how the ocean reaches these six pins — and how our model turns offshore waves into beach conditions.",
        sections: [
            Section(
                id: "explainer-waves-1",
                title: "1. The bay & where swells come from",
                diagram: Diagram(
                    asset: "InfoBaySwell", aspect: 724.0 / 316.0,
                    voiceOver: "Map of Sámara and Carrillo bays. South swell enters Sámara town directly; west swell is blocked by the headland. Six beach pins and the estimated outer reef are marked."
                ),
                body: [
                    "Open-ocean swells travel thousands of miles before reaching Guanacaste. **Direction is everything:** Sámara town faces south-southeast (\(Figures.townFacingDeg)°) and is open to swells arriving from \(Figures.townWindowFromDeg)° to \(Figures.townWindowToDeg)°. A **south swell** marches straight in, while a **west swell** runs sideways past the headland and barely bends inside.",
                ],
                footnote: "6 pins: Sámara N, town, S · Carrillo W, middle, E. Dashed brown lines mark the outer reef traced from satellite photos (estimated)."
            ),
            Section(
                id: "explainer-waves-2",
                title: "2. The reef + tide filter",
                diagram: Diagram(asset: "InfoReefTide", aspect: 724.0 / 296.0, voiceOver: reefTideVoiceOver),
                body: [
                    "About **\(thousands(Figures.reefNearFt))–\(thousands(Figures.reefFarFt)) ft** off Sámara town sits an outer reef. At low tide it acts like a speed bump, breaking waves early so only gentle energy reaches the sand. At high tide the water over the reef is deeper, so more of each wave glides right over it.",
                    "Same December swell at Sámara town: about **\(kj(Figures.reefLowTideKj))** at low tide vs about **\(kj(Figures.reefHighTideKj))** at high tide. Satellite images caught the reef breaking in **\(Figures.reefBreaksLowTide) of \(Figures.reefImagesLowTide)** low-tide photos vs **\(Figures.reefBreaksHighTide) of \(Figures.reefImagesHighTide)** at high tide.",
                ],
                footnote: "The swell: \(twoDecimals(Figures.swellPrimaryM)) m waves every \(oneDecimal(Figures.swellPrimaryS)) s from \(Figures.swellPrimaryFromDeg)°, plus \(twoDecimals(Figures.swellSecondaryM)) m every \(oneDecimal(Figures.swellSecondaryS)) s from \(Figures.swellSecondaryFromDeg)°. Tide table \(oneDecimal(Figures.lowTideTableFt)) ft (low) and \(oneDecimal(Figures.highTideTableFt)) ft (high)."
            ),
            Section(
                id: "explainer-waves-3",
                title: "3. Why beach slope decides how waves break",
                diagram: Diagram(
                    asset: "InfoSlopeBreakers", aspect: 724.0 / 392.0,
                    voiceOver: "Beach slope diagram. Sámara town's gentle 1 in \(Figures.townSlope) slope breaks waves far out; Carrillo's steeper 1 in \(Figures.carrilloSlopeSteep) to 1 in \(Figures.carrilloSlopeGentle) slope breaks them close to shore. Three breaker types: spilling, crumbling whitewater on gentle sand; plunging, a curling lip that pitches forward on steep sand; shore dump, a wave that slams into shallow sand right at the edge."
                ),
                body: [
                    "We measured each beach's slope from **\(Figures.slopePhotos) cloud-free Sentinel-2 satellite photos** (\(Figures.slopePhotoYears)) and checked the tide height. Sámara town is flat like a ramp (**1:\(Figures.townSlope)** — \(Figures.townSlope) ft across for every 1 ft down). Carrillo is nearly twice as steep (**1:\(Figures.carrilloSlopeSteep) to 1:\(Figures.carrilloSlopeGentle)**).",
                    "Gentle sand makes **spilling** waves that crumble into whitewater. Steep sand makes **plunging** waves whose lip curls forward. A plunging wave that breaks within \(Figures.shoreDumpWithinFt) ft of the waterline is a **shore dump**, the only thing this app marks in red.",
                ],
                after: [
                    "**Tide surprise:** Satellite laser checks show the real tide swing here is about **\(twoDecimals(Figures.localTideFactor))×** the Puntarenas tide table (an \(oneDecimal(Figures.tableHighExampleFt)) ft table high is about \(oneDecimal(Figures.localHighExampleFt)) ft here). Lower tide pulls the break closer to dry sand.",
                ]
            ),
            Section(
                id: "explainer-waves-4",
                title: "4. What “kJ” means in plain words",
                body: [
                    "**Kilojoules (kJ)** measure the punch a wave carries onto the beach. It grows fast with both the wave's height and the time between waves. This version of the app uses the **textbook wave-energy formula**, so its numbers are about **half** what earlier versions showed. The waves did not shrink; only the math changed to the standard one.",
                ],
                footnote: "The formula: ρ g² H² T² ÷ (32π), shown in kilojoules (kJ)."
            ),
            Section(
                id: "explainer-waves-5",
                title: "5. How we know (our real sources)",
                rows: [
                    Row(id: "explainer-waves-5-offshore", label: "Offshore waves", value: "Open-Meteo Marine forecast"),
                    Row(
                        id: "explainer-waves-5-satellite", label: "Satellite wave check",
                        value: "\(Figures.altimeterPasses) passes within \(Figures.altimeterRadiusKm) km in December (about \(Figures.altimeterDiffCm) cm average difference)"
                    ),
                    Row(id: "explainer-waves-5-slopes", label: "Beach slopes", value: "\(Figures.slopePhotos) Sentinel-2 photos (\(Figures.slopePhotoYears))"),
                    Row(
                        id: "explainer-waves-5-terrain", label: "Hills & deep sea",
                        value: "Copernicus GLO-30 (\(Figures.landGridM) m) · GEBCO 2026 (about \(Figures.seaGridM) m)"
                    ),
                    Row(
                        id: "explainer-waves-5-depth", label: "Real depth spots",
                        value: "NASA ICESat-2 lasers (\(Figures.laserReadings) good readings) · \(Figures.boats) boats"
                    ),
                    Row(id: "explainer-waves-5-tide", label: "Tide table", value: "NOAA Puntarenas (×\(twoDecimals(Figures.localTideFactor)) local)"),
                ]
            ),
            Section(
                id: "explainer-waves-6",
                title: "6. Measured vs. still guessing",
                diagram: Diagram(
                    asset: "InfoCoverage", aspect: 724.0 / 340.0,
                    voiceOver: "Map of the two bays showing where real depth measurements exist: satellite laser points and three boat tracks, mostly away from the beaches. Only \(spokenPercent(Figures.surfZoneCoveredPercent)) of the water within \(Figures.surfZoneWidthM) meters of shore lies within \(Figures.coverageRadiusM) meters of one."
                ),
                body: [
                    "We know every hillside behind the beaches (\(Figures.landGridM) m radar) and the coastline. What nobody has mapped is the **surf-zone sea floor**: only **\(percent(Figures.surfZoneCoveredPercent))** of water within \(Figures.surfZoneWidthM) m of shore lies within \(Figures.coverageRadiusM) m of a reliable depth measurement.",
                ],
                stats: [
                    Stat(
                        id: "explainer-waves-6-coverage", value: percent(Figures.surfZoneCoveredPercent),
                        caption: "Surf zone within \(Figures.coverageRadiusM) m of real depth", tone: 1,
                        spokenLabel: "\(spokenPercent(Figures.surfZoneCoveredPercent)) of the surf zone lies within \(Figures.coverageRadiusM) meters of a real depth measurement"
                    ),
                    Stat(
                        id: "explainer-waves-6-buoys", value: "\(Figures.pacificWaveBuoys)",
                        caption: "Pacific NOAA wave buoys within \(thousands(Figures.buoySearchKm)) km", tone: 0,
                        spokenLabel: "\(Figures.pacificWaveBuoys) Pacific NOAA wave buoys within \(thousands(Figures.buoySearchKm)) kilometers"
                    ),
                ],
                after: [
                    "The nearest NOAA wave buoy is \(Figures.nearestWaveBuoyKm) km away in the Caribbean — the wrong ocean. That's why break distance shows a range whisker on the hour you pick, and why beach field notes matter more than any guess.",
                ]
            ),
            Section(
                id: "explainer-waves-7",
                title: "7. Days we checked against the beach",
                body: [
                    "We ran the model for two days and compared it with what people saw on the sand.",
                ],
                days: [
                    CheckedDay(
                        id: "explainer-waves-7-dec31",
                        title: "Thu Dec 31 · Sámara town",
                        pill: "\(kj(Figures.dec31TownDailyKj)) · spilling",
                        breaker: "spilling",
                        body: "Modeled \(Figures.dec31TownBreakNearFt)–\(Figures.dec31TownBreakFarFt) ft out: \(kj(Figures.dec31TownHighKj)) at \(clock(Figures.dec31TownHighHour)) near high tide, \(kj(Figures.dec31TownLowKj)) at \(clock(Figures.dec31TownLowHour)) near low tide. Winds \(Figures.dec31WindLowKmh)–\(Figures.dec31WindHighKmh) km/h. On the sand that morning: strong wind, as modeled."
                    ),
                    CheckedDay(
                        id: "explainer-waves-7-jan1",
                        title: "Fri Jan 1 · Carrillo east",
                        pill: "\(kj(Figures.jan1EastDailyKj)) · plunging",
                        breaker: "plunging",
                        body: "Modeled \(Figures.jan1EastBreakNearFt)–\(Figures.jan1EastBreakFarFt) ft out, closest at about \(clock(Figures.jan1EastLowHour)) near low tide (\(kj(Figures.jan1EastLowKj))). On the sand at about \(clock(Figures.jan1EastLowHour)): waves breaking close to the shore, as modeled."
                    ),
                ],
                footnote: "The daily number is the middle value from 6 am to 9 pm, with the tide held at a middle level so days can be compared."
            ),
        ],
        footer: "Sources: Open-Meteo Marine, Copernicus satellite altimetry and GLO-30, contains modified Copernicus Sentinel data (2019–2026), GEBCO 2026, NASA ICESat-2, NOAA/IHO crowd-sourced depths, NOAA Puntarenas tide table. Models estimate conditions; flags and lifeguards on the beach always win."
    )

    // MARK: - Heat (WBGT) explainer (spec section 4)

    public static let heat = Page(
        id: "explainer-heat",
        navTitle: "Heat (WBGT)",
        kicker: "How Heat (WBGT) Works",
        headline: "Why air temperature lies on a tropical beach.",
        intro: "Two days that both read \(Figures.thermometerExampleC)°C on a thermometer can feel completely different. That's why this app uses **WBGT** (Wet-Bulb Globe Temperature) — the heat measure built for real people outdoors.",
        sections: [
            Section(
                id: "explainer-heat-1",
                title: "1. The four things WBGT blends",
                diagram: Diagram(
                    asset: "InfoHeatParts", aspect: 724.0 / 296.0,
                    voiceOver: "The four things WBGT blends: air temperature from a thermometer, humidity that stops sweat from cooling, direct sun on skin and sand, and wind that carries heat away. Plain Heat Index assumes shade and light wind, so it misses full sun."
                ),
                body: [
                    "Instead of looking at air temperature alone, WBGT combines all four forces that heat up or cool down your body: air temperature, humidity, direct sun and wind. Plain Heat Index assumes shade and light wind, so it misses full sun.",
                ],
                footnote: "This app computes WBGT with the Liljegren (2008) model from the Open-Meteo forecast."
            ),
            Section(
                id: "explainer-heat-2",
                title: "2. Sun vs. shade — two different days",
                diagram: Diagram(
                    asset: "InfoSunShade", aspect: 724.0 / 296.0,
                    voiceOver: "Example day of WBGT. The solid full-sun line climbs well above the dashed shade line around midday. A dashed line marks 28 degrees Celsius. Green cool windows sit in the early morning and late afternoon."
                ),
                body: [
                    "On the Heat plot, the **solid line** is open sun on the sand; the **dashed line** is full shade under palms or a porch. Stepping into shade often drops WBGT by **\(Figures.shadeGapLowC)–\(Figures.shadeGapHighC)°C** at midday.",
                    "**Cool windows** (the green bands in the picture) are the daylight stretches when sun WBGT is under \(oneDecimal(Figures.coolWindowUnderC))°C, usually early morning and late afternoon. The app lists their times above the WBGT plot.",
                ]
            ),
            Section(
                id: "explainer-heat-3",
                title: "3. Reading the WBGT color bands",
                bands: [
                    Band(id: "explainer-heat-3-band-1", range: "< 25.7°C (< 78.3°F)", words: "Easiest outdoor heat", colorIndex: 0),
                    Band(id: "explainer-heat-3-band-2", range: "25.7–27.8°C", words: "Warm; regular shade & water", colorIndex: 1),
                    Band(id: "explainer-heat-3-band-3", range: "27.9–30.0°C", words: "Hot; shorter bouts in sun", colorIndex: 2),
                    Band(id: "explainer-heat-3-band-4", range: "30.1–32.2°C", words: "Very hot; favor shade / water", colorIndex: 3),
                    Band(id: "explainer-heat-3-band-5", range: "32.3°C+ (90.1°F+)", words: "Peak tropical heat", colorIndex: 3),
                ],
                after: [
                    "These bands are weather context — not a medical rule or a “safe/unsafe” score. How hard you play matters just as much as the sky.",
                ],
                footnote: "The Heat plot uses the same colors; 30.1°C and above share one color."
            ),
            Section(
                id: "explainer-heat-4",
                title: "4. Why it matters for kids in Sámara",
                stats: [
                    Stat(
                        id: "explainer-heat-4-acclimatize", value: "\(Figures.acclimatizeLowDays)–\(Figures.acclimatizeHighDays) days",
                        caption: "Time to adjust from a cool climate", tone: 1,
                        spokenLabel: "\(Figures.acclimatizeLowDays) to \(Figures.acclimatizeHighDays) days to adjust from a cool climate"
                    ),
                    Stat(
                        id: "explainer-heat-4-uv", value: "UV ≥ \(Figures.uvProtectionFrom)",
                        caption: "WHO sun-protection start", tone: 2,
                        spokenLabel: "UV index \(Figures.uvProtectionFrom) or higher: where WHO sun protection starts"
                    ),
                ],
                after: [
                    "**Kids don't always notice thirst:** Adults should offer water and shade breaks regularly (about every \(Figures.waterBreakMinutes) minutes in hot sun). Watch for early signs — dizziness, headache, bright flushing, or sudden fatigue — and stop play to cool down.",
                    "**UV is separate from heat:** At Sámara's latitude (about \(oneDecimal(Figures.latitudeN))°N), midday UV routinely reaches **\(Figures.middayUVLow)–\(Figures.middayUVHigh)+** even with a nice breeze. Shirt, hat, shade, and sunscreen before noon are the everyday default.",
                ]
            ),
        ],
        footer: "Sources: Liljegren (2008) WBGT model via Open-Meteo · AAP 2011 Pediatric Heat Policy · CDC Yellow Book 2026 · ACSM 2023 Table 7 · WHO UV Index Q&A. Model estimates for the area, not a thermometer on the sand."
    )

    public static let pages: [Page] = [waves, heat]

    // MARK: - Text helpers

    /// Removes the `**` emphasis markers.
    public static func plain(_ text: String) -> String {
        text.replacingOccurrences(of: "**", with: "")
    }

    /// VoiceOver wording: units and symbols in words ("1.7 kJ" → "1.7 kilojoules",
    /// "81–127 ft" → "81 to 127 feet", "1:65" → "1 in 65").
    public static func spoken(_ text: String) -> String {
        var s = plain(text)
        let literal: [(String, String)] = [
            ("°C+", " degrees Celsius and above"),
            ("°F+", " degrees Fahrenheit and above"),
            ("°C", " degrees Celsius"),
            ("°F", " degrees Fahrenheit"),
            ("°N", " degrees north"),
            ("UV ≥ ", "UV index at least "),
            ("< ", "under "),
            ("×", " times "),
            ("↙", "arrow pointing down-left"),
            ("→", "to"),
            ("MLLW", "mean lower low water"),
            ("(est.)", "(estimated)"),
            (" & ", " and "),
            (" · ", ", "),
            ("ρ g² H² T² ÷ (32π)", "water density times gravity squared times wave height squared times wave period squared, divided by 32 pi"),
        ]
        for (from, to) in literal {
            s = s.replacingOccurrences(of: from, with: to)
        }
        let patterns: [(String, String)] = [
            ("(\\d)–(\\d)", "$1 to $2"),
            ("1:(\\d+)", "1 in $1"),
            ("(\\d)\\+", "$1 or more"),
            ("(\\d)°", "$1 degrees"),
            ("(\\d) ?kJ\\b", "$1 kilojoules"),
            ("\\(kJ\\)", "(kilojoules)"),
            ("(\\d) ?km/h\\b", "$1 kilometers per hour"),
            ("(\\d) ?km\\b", "$1 kilometers"),
            ("(\\d) ?cm\\b", "$1 centimeters"),
            ("\\b1 ft\\b", "1 foot"),
            ("(\\d) ?ft\\b", "$1 feet"),
            ("(\\d) ?m\\b", "$1 meters"),
            ("(\\d) ?s\\b", "$1 seconds"),
            ("(\\d)%", "$1 percent"),
        ]
        for (pattern, template) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(s.startIndex..<s.endIndex, in: s)
            s = regex.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: template)
        }
        while s.contains("  ") {
            s = s.replacingOccurrences(of: "  ", with: " ")
        }
        return s.replacingOccurrences(of: "( ", with: "(")
    }

    /// Every visible string on the sheet and both explainers (tests scan these).
    public static func allVisibleStrings(dropBoxConfigured: Bool) -> [String] {
        var out: [String] = [sheetTitle, wavesCard.title, wavesCard.summary, heatCard.title, heatCard.summary,
                             referenceTitle, creditsLinkTitle, sheetFooter, exampleBadgeNote]
        for row in referenceRows(dropBoxConfigured: dropBoxConfigured) {
            out.append(row.label)
            out.append(row.value)
        }
        for page in pages {
            out += [page.navTitle, page.kicker, page.headline, page.intro, page.footer]
            for section in page.sections {
                out.append(section.title)
                out += section.body
                out += section.after
                if let footnote = section.footnote { out.append(footnote) }
                for row in section.rows { out += [row.label, row.value] }
                for stat in section.stats { out += [stat.value, stat.caption] }
                for day in section.days { out += [day.title, day.pill, day.body] }
                for band in section.bands { out += [band.range, band.words] }
            }
        }
        return out.map(plain)
    }

    /// Every VoiceOver-only string (diagram summaries and stat labels).
    public static var allSpokenStrings: [String] {
        var out: [String] = []
        for page in pages {
            for section in page.sections {
                if let diagram = section.diagram { out.append(diagram.voiceOver) }
                for stat in section.stats { out.append(stat.spokenLabel) }
            }
        }
        return out
    }

    // MARK: - Number formatting (private)

    static func percent(_ value: Double) -> String { "\(oneDecimal(value))%" }

    static func spokenPercent(_ value: Double) -> String { "\(oneDecimal(value)) percent" }

    static func oneDecimal(_ value: Double) -> String { String(format: "%.1f", value) }

    static func twoDecimals(_ value: Double) -> String { String(format: "%.2f", value) }

    /// 2850 → "2,850" (fixed en-US grouping, independent of the phone's locale).
    static func thousands(_ value: Int) -> String {
        let digits = Array(String(abs(value)))
        var out = ""
        for (index, digit) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { out.append(",") }
            out.append(digit)
        }
        return value < 0 ? "-" + out : out
    }

    /// 15 → "3 pm", 9 → "9 am" (body copy, not the chip clock).
    static func clock(_ hour: Int) -> String {
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return "\(h12) \(hour < 12 ? "am" : "pm")"
    }
}
