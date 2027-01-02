import SwiftUI

@main
struct SamaraApp: App {
    @StateObject private var model = AppModel()
    @StateObject private var notes = FieldNoteStore()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(model)
                .environmentObject(notes)
                .preferredColorScheme(.dark)
                .task { await model.boot() }
                .onChange(of: scenePhase) { _, phase in
                    // Phone-side fetch: refresh when the app returns to the foreground.
                    guard phase == .active else { return }
                    Task {
                        await model.refreshOnForeground()
                        await notes.retryPending()
                    }
                }
        }
    }
}
