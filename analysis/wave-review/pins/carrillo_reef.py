"""Carrillo reef / rock / persistent-whitewater lines ESTIMATED by eye from Esri World Imagery z16
(data/v_carr16_grid.png, built from data/carr16 tiles; one undated image, tide and swell unknown).
Lat,lon polylines, used as blocking barriers in the 'reef' ray scenario. Keys are negative pseudo way-ids.
Curly foam streaks in mid-bay (about -85.496 to -85.491, 9.860-9.864) are NOT included: they look like
drifting foam from the west-point break, not a fixed breaker line."""
CARR_REEF = {
    # CW: whitewater band running SSE from the rock platform on the inner side of the west point
    # (the "west entrance" zone). Position +-40 m.
    -101: [(9.8646, -85.4987), (9.8635, -85.4978), (9.8622, -85.4970), (9.8611, -85.4966),
           (9.8598, -85.4962), (9.8581, -85.4952)],
    # CE: short breaking line just off the SE point rocks, NW of Quebrada Pilas. Position +-30 m.
    -102: [(9.8633, -85.4861), (9.8625, -85.4857)],
}
UNCERT_M = {-101: 40, -102: 30}
