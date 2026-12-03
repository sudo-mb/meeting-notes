import AVFoundation
import Foundation
import UserNotifications

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    @Published var meetings: [Meeting] = Store.loadAll()
    @Published var recordingSince: Date?
    @Published var selection: UUID?

    private var capture: CaptureSession?
    private var current: Meeting?
    private var timer: Timer?
    @Published var startError: String?
    /// Set after a failed auto-start so the same ongoing call is not retried every few seconds.
    private var startBlocked = false
    private var seenInARow = 0
    private var quietTicks = 0
    private let tick: TimeInterval = 3

    var isRecording: Bool { recordingSince != nil }

    init() {
        // Earlier builds saved one failed entry per start attempt; those hold no audio worth keeping.
        let staleStarts = meetings.filter {
            $0.status == .failed && $0.transcript.isEmpty && ($0.error ?? "").hasPrefix("Could not start recording")
        }
        staleStarts.forEach { Store.delete($0) }
        meetings.removeAll { m in staleStarts.contains { $0.id == m.id } }

        // A crash mid-run leaves work half done; mark it so the UI offers a retry.
        // Audio of an interrupted recording was never finalized; later stages resume on their own.
        var resume: [UUID] = []
        for i in meetings.indices {
            switch meetings[i].status {
            case .recording:
                meetings[i].status = .failed
                meetings[i].error = "Recording was interrupted."
                Store.save(meetings[i])
            case .transcribing, .analyzing, .reminding:
                resume.append(meetings[i].id)
            default: break
            }
        }
        if !resume.isEmpty {
            Task { for id in resume { await process(id) } }
        }
        timer = Timer.scheduledTimer(withTimeInterval: tick, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        Task { await requestPermissions() }
    }

    private func requestPermissions() async {
        _ = await AVCaptureDevice.requestAccess(for: .audio)
        _ = await RemindersService.shared.requestAccess()
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
    }

    // MARK: auto start / stop

    private func poll() {
        let users = MeetingDetector.meetingMicUsers()
        if isRecording {
            // Stop once no meeting app has held the mic for `quietSeconds`.
            quietTicks = users.isEmpty ? quietTicks + 1 : 0
            if Double(quietTicks) * tick >= Double(Settings.quietSeconds) { Task { await stopRecording() } }
        } else {
            if users.isEmpty { startBlocked = false }
            seenInARow = (users.isEmpty || startBlocked) ? 0 : seenInARow + 1
            if seenInARow >= 2 {
                seenInARow = 0
                let apps = Array(Set(users.compactMap { MeetingDetector.appName(for: $0.bundleID) })).sorted()
                Task { await startRecording(apps: apps) }
            }
        }
    }

    // MARK: recording

    func startRecording(apps: [String] = ["Manual"]) async {
        guard !isRecording else { return }
        let now = Date()
        let df = DateFormatter()
        df.dateFormat = "d MMM, HH:mm"
        var m = Meeting(title: "\(apps.first ?? "Meeting") \(df.string(from: now))",
                        apps: apps, startedAt: now, status: .recording)
        do {
            let session = try CaptureSession(folder: Store.folder(m))
            try await session.start()
            capture = session
        } catch {
            // No meeting entry: nothing was recorded. Surface it once and wait for the call to end.
            Store.delete(m)
            startBlocked = true
            let msg = "Could not start recording (\(error.localizedDescription)). Allow Meeting Notes under System Settings > Privacy & Security > Screen & System Audio Recording and Microphone, then reopen the app."
            startError = msg
            notify("Recording failed", msg)
            return
        }
        startError = nil
        current = m
        recordingSince = now
        quietTicks = 0
        meetings.insert(m, at: 0)
        Store.save(m)
        notify("Recording started", apps.joined(separator: ", "))
    }

    func stopRecording() async {
        guard var m = current, let capture else { return }
        // A stopped recording must not restart while the same call still holds the mic.
        startBlocked = true
        self.capture = nil
        current = nil
        recordingSince = nil
        await capture.stop()
        m.endedAt = Date()
        if m.endedAt!.timeIntervalSince(m.startedAt) < 20 {
            meetings.removeAll { $0.id == m.id }
            Store.delete(m)
            return
        }
        m.status = .transcribing
        update(m)
        await process(m.id)
    }

    // MARK: pipeline

    func process(_ id: UUID) async {
        guard var m = meetings.first(where: { $0.id == id }) else { return }
        m.error = nil
        do {
            if m.transcript.isEmpty {
                m.status = .transcribing
                update(m)
                m.transcript = try await Transcriber.shared.transcribe(
                    you: Store.file(m, "you.wav"), others: Store.file(m, "others.wav"))
                update(m)
            }
            guard m.transcript.count > 40 else {
                m.summary = "No speech detected."
                m.status = .done
                update(m)
                return
            }

            m.status = .analyzing
            update(m)
            let a = try await ClaudeRunner.analyze(transcript: m.transcript, meetingStart: m.startedAt)
            if let t = a.title, !t.isEmpty { m.title = t }
            m.summary = a.summary
            m.actionables = a.actionables.map { Actionable(task: $0.task, owner: $0.owner, mine: $0.mine ?? true,
                                                           due: Self.parseDue($0.due)) }

            m.status = .reminding
            update(m)
            let fallback = RemindersService.defaultDue(after: m.endedAt ?? Date())
            var made = 0
            for i in m.actionables.indices where m.actionables[i].mine && m.actionables[i].reminderID == nil {
                let due = m.actionables[i].due ?? fallback
                m.actionables[i].due = due
                m.actionables[i].reminderID = try RemindersService.shared.add(
                    m.actionables[i], meetingTitle: m.title, due: due)
                made += 1
            }
            m.status = .done
            update(m)
            notify(m.title, made == 0 ? "No actionables for you" : "\(made) reminder\(made == 1 ? "" : "s") added")
        } catch {
            m.status = .failed
            m.error = error.localizedDescription
            update(m)
            notify("Meeting processing failed", error.localizedDescription)
        }
    }

    /// Runs transcription again from the saved audio, e.g. after changing the Whisper model or language.
    func retranscribe(_ id: UUID) async {
        guard let i = meetings.firstIndex(where: { $0.id == id }) else { return }
        meetings[i].transcript = ""
        meetings[i].actionables.removeAll { $0.reminderID == nil }
        Store.save(meetings[i])
        await process(id)
    }

    func toggle(_ meetingID: UUID, _ itemID: UUID) {
        guard var m = meetings.first(where: { $0.id == meetingID }),
              let i = m.actionables.firstIndex(where: { $0.id == itemID }) else { return }
        m.actionables[i].done.toggle()
        if let r = m.actionables[i].reminderID { RemindersService.shared.complete(id: r, done: m.actionables[i].done) }
        update(m)
    }

    func delete(_ id: UUID) {
        guard let m = meetings.first(where: { $0.id == id }), m.id != current?.id else { return }
        meetings.removeAll { $0.id == id }
        Store.delete(m)
    }

    private func update(_ m: Meeting) {
        if let i = meetings.firstIndex(where: { $0.id == m.id }) { meetings[i] = m }
        Store.save(m)
    }

    private static func parseDue(_ s: String?) -> Date? {
        guard let s, !s.isEmpty else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f.date(from: s)
    }

    private func notify(_ title: String, _ body: String) {
        let c = UNMutableNotificationContent()
        c.title = title
        c.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: c, trigger: nil))
    }
}
