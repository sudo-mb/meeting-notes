import SwiftUI

@main
struct MeetingNotesApp: App {
    @StateObject private var state = AppState()

    var body: some Scene {
        MenuBarExtra {
            MenuContent().environmentObject(state)
        } label: {
            Image(systemName: state.isRecording ? "record.circle.fill" : "waveform")
        }

        Window("Meetings", id: "main") {
            MeetingsWindow().environmentObject(state)
                .frame(minWidth: 760, minHeight: 480)
        }
    }
}
