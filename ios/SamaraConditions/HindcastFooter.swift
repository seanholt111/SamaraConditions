import SamaraCore
import SwiftUI

/// Shown under the Day plots on a past (hindcast) day: any field notes logged for that day,
/// quietly, then `+ Add field note` and `Today`. No placeholder text when there is no note.
struct HindcastFooter: View {
    let day: DayVM

    @EnvironmentObject var model: AppModel
    @EnvironmentObject var notes: FieldNoteStore
    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        let logged: [FieldNote] = notes.notes(on: day.id)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(logged) { note in
                HindcastNoteCard(
                    note: note,
                    shortName: model.snapshot?.pin(note.pinID)?.shortName ?? note.pinName,
                    fullName: model.snapshot?.pin(note.pinID)?.name ?? note.pinName
                )
            }
            HStack(spacing: 8) {
                HindcastPillButton(title: "+ Add field note", spoken: "Add field note", identifier: "add-field-note") {
                    model.startNote()
                }
                Spacer(minLength: 8)
                HindcastPillButton(title: "Today", spoken: "Today", identifier: "hindcast-today") {
                    model.goToday()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One logged note: `Note (logged):` in gold, the note text, and `Car E · 4:00p`.
struct HindcastNoteCard: View {
    let note: FieldNote
    let shortName: String
    let fullName: String

    @Environment(\.layoutMetrics) private var metrics

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(UILogicHistory.notePrefix)
                .font(.system(size: metrics.readoutFont, weight: .bold))
                .foregroundStyle(Palette.nowGold)
            Text(note.noteText)
                .font(.system(size: metrics.readoutFont, weight: .regular))
                .foregroundStyle(Palette.text)
                .fixedSize(horizontal: false, vertical: true)
            Text(UILogicHistory.noteMeta(pinShortName: shortName, hour: note.targetHourCR))
                .font(SamaraFont.num(metrics.chipFont + 1, .medium))
                .foregroundStyle(Palette.muted)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.border, lineWidth: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(UILogicHistory.noteLabel(pinName: fullName, hour: note.targetHourCR, text: note.noteText))
        .accessibilityIdentifier("hindcast-note")
    }
}

/// Small visible pill with an invisible 44 pt tall hit area.
struct HindcastPillButton: View {
    let title: String
    let spoken: String
    let identifier: String
    let action: () -> Void

    @Environment(\.layoutMetrics) private var metrics

    init(title: String, spoken: String, identifier: String, action: @escaping () -> Void) {
        self.title = title
        self.spoken = spoken
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: metrics.pillFont, weight: .semibold))
                .foregroundStyle(Palette.text)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7).fill(Palette.surface))
                .overlay(RoundedRectangle(cornerRadius: 7).stroke(Palette.border, lineWidth: 1))
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
        .accessibilityIdentifier(identifier)
    }
}
