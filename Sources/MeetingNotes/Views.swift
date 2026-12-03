import SwiftUI

struct MenuContent: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        if let since = state.recordingSince {
            Text("Recording since \(since.formatted(date: .omitted, time: .shortened))")
            Button("Stop and process") { Task { await state.stopRecording() } }
        } else {
            if state.startError != nil { Text("⚠️ Last recording failed: permissions") }
            Text("Listening for Zoom, Meet, Teams…")
            Button("Start recording now") { Task { await state.startRecording() } }
        }
        Divider()
        ForEach(state.meetings.prefix(5)) { m in
            Button("\(m.title)  ·  \(label(m.status))") {
                state.selection = m.id
                MainWindow.show()
            }
        }
        Button("Open meetings") { MainWindow.show() }
        Divider()
        Button("Quit") { NSApplication.shared.terminate(nil) }
    }

    private func label(_ s: MeetingStatus) -> String {
        switch s {
        case .recording: "recording"
        case .transcribing: "transcribing"
        case .analyzing: "analysing"
        case .reminding: "adding reminders"
        case .done: "done"
        case .failed: "failed"
        }
    }
}

struct MeetingsWindow: View {
    @EnvironmentObject var state: AppState

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                if let since = state.recordingSince {
                    Image(systemName: "record.circle.fill").foregroundStyle(.red)
                    Text("Recording since \(since.formatted(date: .omitted, time: .shortened))")
                    Spacer()
                    Button("Stop") { Task { await state.stopRecording() } }
                        .keyboardShortcut(".", modifiers: .command)
                } else {
                    Image(systemName: "waveform").foregroundStyle(.secondary)
                    Text("Listening for meetings").foregroundStyle(.secondary)
                    Spacer()
                    Button("Start recording") { Task { await state.startRecording() } }
                }
            }
            .padding(8)
            .background(Color.secondary.opacity(0.12))
            if let err = state.startError {
                Text(err).font(.callout).padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.red.opacity(0.18))
            }
            split
        }
    }

    private var split: some View {
        NavigationSplitView {
            List(selection: $state.selection) {
                ForEach(state.meetings) { m in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.title).lineLimit(1)
                        Text("\(m.startedAt.formatted(date: .abbreviated, time: .shortened)) · \(m.status.rawValue)")
                            .font(.caption).foregroundStyle(m.status == .failed ? .red : .secondary)
                    }
                    .tag(m.id)
                    .contextMenu { Button("Delete", role: .destructive) { state.delete(m.id) } }
                }
            }
            .navigationSplitViewColumnWidth(min: 220, ideal: 260)
        } detail: {
            if let id = state.selection, let m = state.meetings.first(where: { $0.id == id }) {
                MeetingDetail(meeting: m)
            } else {
                Text("Select a meeting").foregroundStyle(.secondary)
            }
        }
    }
}

struct MeetingDetail: View {
    @EnvironmentObject var state: AppState
    let meeting: Meeting

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text(meeting.title).font(.title2.bold())

                if let err = meeting.error {
                    Text(err).foregroundStyle(.red).textSelection(.enabled)
                }
                if meeting.status == .failed || meeting.status == .done {
                    HStack {
                        Button(meeting.status == .failed ? "Retry" : "Re-run analysis") {
                            Task { await state.process(meeting.id) }
                        }
                        if FileManager.default.fileExists(atPath: Store.file(meeting, "others.wav").path) {
                            Button("Re-transcribe audio") { Task { await state.retranscribe(meeting.id) } }
                        }
                    }
                } else {
                    ProgressView(meeting.status.rawValue.capitalized + "…")
                    if meeting.status == .recording {
                        Button("Stop recording") { Task { await state.stopRecording() } }
                    }
                }

                if !meeting.summary.isEmpty {
                    Text("Summary").font(.headline)
                    Text(meeting.summary).textSelection(.enabled)
                }

                if !meeting.actionables.isEmpty {
                    Text("Actionables").font(.headline)
                    ForEach(meeting.actionables) { a in
                        HStack(alignment: .top) {
                            Button { state.toggle(meeting.id, a.id) } label: {
                                Image(systemName: a.done ? "checkmark.circle.fill" : "circle")
                            }.buttonStyle(.plain)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.task).strikethrough(a.done)
                                Text(detail(a)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                if !meeting.transcript.isEmpty {
                    DisclosureGroup("Transcript") {
                        Text(meeting.transcript).font(.callout).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func detail(_ a: Actionable) -> String {
        var parts: [String] = []
        parts.append(a.mine ? "Yours" : (a.owner ?? "Someone else"))
        if let d = a.due { parts.append("due " + d.formatted(date: .abbreviated, time: .shortened)) }
        if a.reminderID != nil { parts.append("reminder set") }
        return parts.joined(separator: " · ")
    }
}
