import SamaraCore
import SwiftUI

/// `✎ Note` composer (spec section 8). Presented by RootView with `.sheet(item: $model.noteContext)`.
/// Free text, a beach picker defaulting to the context's pin, an hour stepper defaulting to the
/// context's hour, a quiet summary of the attached model values, Cancel and Send.
///
/// After Send the note is saved on the phone (and posted if a drop box is set up) and one status
/// line appears (`note-status`). The sheet then stays open until the person taps `Done` (the
/// Cancel slot, `note-cancel`) or swipes it away. It never closes on a timer: a timed close raced
/// a tap on Cancel, and that tap fell through to the Day screen below (the `Today` segment or the
/// `Sat 2` chip) and silently moved a hindcast day back to today.
struct FieldNoteSheet: View {
    let context: AppModel.NoteContext

    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var store: FieldNoteStore
    @Environment(\.dismiss) private var dismiss

    @State private var text: String = ""
    @State private var pinID: Int
    @State private var hour: Int
    @State private var isSending: Bool = false
    @State private var statusLine: String?
    @FocusState private var editorFocused: Bool

    init(context: AppModel.NoteContext) {
        self.context = context
        _pinID = State(initialValue: context.pinID)
        _hour = State(initialValue: min(max(context.hour, 0), 23))
    }

    private var attachment: FieldNoteAttachment {
        FieldNoteAttachment(snapshot: model.snapshot, dayID: context.dayID, hour: hour, pinID: pinID)
    }

    private var dayLabel: String {
        model.snapshot?.day(id: context.dayID)?.chipLong ?? context.dayID
    }

    private var pinShortName: String {
        model.snapshot?.pin(pinID)?.shortName ?? "Pin \(pinID)"
    }

    /// "Car E · Sat 2 · 4:00p"
    private var aboutLine: String {
        "\(pinShortName) · \(dayLabel) · \(UILogicUnits.chipClock(hour: hour))"
    }

    private var aboutSpoken: String {
        let pinName: String = model.snapshot?.pin(pinID)?.name ?? "Pin \(pinID)"
        let day: String = model.snapshot?.day(id: context.dayID)?.spoken ?? context.dayID
        return "Note about \(pinName), \(day), \(UILogicUnits.spokenHour(hour))"
    }

    /// `Cancel` before the note is saved, `Done` after (same button, `note-cancel`).
    private var closeTitle: String {
        statusLine == nil ? "Cancel" : "Done"
    }

    private var canSend: Bool {
        UILogicFieldNote.canSend(text) && !isSending && statusLine == nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    aboutSection
                    editor
                    attachedSection
                    statusSection
                }
                .padding(16)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("note-sheet")
            }
            .background(Palette.night)
            .navigationTitle("Field note")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(closeTitle) { dismiss() }
                        .disabled(isSending)
                        .accessibilityIdentifier("note-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Send") { send() }
                        .disabled(!canSend)
                        .accessibilityIdentifier("note-send")
                }
            }
        }
        .preferredColorScheme(.dark)
        .interactiveDismissDisabled(isSending)
    }

    // MARK: Sections

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(aboutLine)
                .font(SamaraFont.num(15, .semibold))
                .foregroundStyle(Palette.cream)
                .accessibilityLabel(aboutSpoken)
                .accessibilityIdentifier("note-about")
            HStack(spacing: 12) {
                beachPicker
                Spacer(minLength: 8)
                hourStepper
            }
        }
    }

    @ViewBuilder
    private var beachPicker: some View {
        if model.pins.isEmpty {
            Text(pinShortName)
                .font(.system(size: 15))
                .foregroundStyle(Palette.text)
        } else {
            Picker("Beach", selection: $pinID) {
                ForEach(model.pins) { (pin: PinVM) in
                    Text(pin.barLabel).tag(pin.id)
                }
            }
            .pickerStyle(.menu)
            .tint(Palette.text)
            .disabled(isSending || statusLine != nil)
            .accessibilityIdentifier("note-pin")
        }
    }

    private var hourStepper: some View {
        Stepper(value: $hour, in: 0...23) {
            Text(UILogicUnits.chipClock(hour: hour))
                .font(SamaraFont.num(15, .medium))
                .foregroundStyle(Palette.text)
        }
        .fixedSize()
        .disabled(isSending || statusLine != nil)
        .accessibilityLabel("Hour")
        .accessibilityValue(UILogicUnits.spokenHour(hour))
        .accessibilityIdentifier("note-hour")
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(.system(size: 16))
                .foregroundStyle(Palette.text)
                .scrollContentBackground(.hidden)
                .focused($editorFocused)
                .frame(minHeight: 140)
                .disabled(isSending || statusLine != nil)
                .accessibilityLabel("Field note text")
                .accessibilityIdentifier("note-text")
            if text.isEmpty {
                Text(UILogicFieldNote.placeholder)
                    .font(.system(size: 16))
                    .foregroundStyle(Palette.muted)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 8)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .padding(6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Palette.surface))
        .overlay(RoundedRectangle(cornerRadius: 8).stroke(Palette.border, lineWidth: 1))
    }

    private var attachedSection: some View {
        let attached: FieldNoteAttachment = attachment
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text("Attached")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Palette.muted)
                if model.isExample(.energy, pin: pinID, day: model.snapshot?.day(id: context.dayID)) {
                    ExampleBadge(compact: true)
                }
            }
            Text(attached.summary)
                .font(SamaraFont.num(12, .regular))
                .foregroundStyle(Palette.tick)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(attached.spoken)
        .accessibilityIdentifier("note-attached")
    }

    @ViewBuilder
    private var statusSection: some View {
        if let statusLine {
            Text(statusLine)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.cream)
                .accessibilityIdentifier("note-status")
        } else if isSending && store.endpointConfigured {
            Text("Sending…")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(Palette.muted)
        }
    }

    // MARK: Send

    private func send() {
        guard canSend else { return }
        isSending = true
        editorFocused = false
        let noteContext = AppModel.NoteContext(dayID: context.dayID, hour: hour, pinID: pinID)
        let body: String = text
        let snapshot: BeachSnapshot? = model.snapshot
        Task { @MainActor in
            let note: FieldNote = await store.save(text: body, context: noteContext, snapshot: snapshot)
            statusLine = store.status(of: note).line
            isSending = false
        }
    }
}
