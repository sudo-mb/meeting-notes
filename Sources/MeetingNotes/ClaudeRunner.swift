import Foundation

/// Runs headless Claude Code (`claude -p`) so the analysis uses the logged-in subscription.
enum ClaudeRunner {
    static func findClaude() -> String? {
        let home = NSHomeDirectory()
        let candidates = [Settings.claudePath, "\(home)/.local/bin/claude", "/opt/homebrew/bin/claude",
                          "/usr/local/bin/claude", "\(home)/.claude/local/claude"].compactMap { $0 }
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    private static let systemPrompt = """
    You extract action items from meeting transcripts. Reply with ONE JSON object and nothing else, no markdown fence.
    Schema: {"title": string, "summary": string (3-6 lines), "actionables": [{"task": string, \
    "owner": string|null, "mine": boolean, "due": string|null}]}
    Rules: only real commitments or requests, not discussion. "task" starts with a verb and is self-contained. \
    Speaker "You" is the user; "mine" is true when the user owns it or the owner is unclear but it was asked of the user. \
    "due" is local time formatted yyyy-MM-dd'T'HH:mm when a deadline is stated or clearly implied, else null. \
    Transcripts may mix English and Hindi; write the output in English.
    """

    static func analyze(transcript: String, meetingStart: Date) async throws -> Analysis {
        guard let claude = findClaude() else {
            throw AppError.message("Could not find the claude CLI. Set it with: defaults write com.mb.MeetingNotes claudePath /path/to/claude")
        }
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "EEEE yyyy-MM-dd HH:mm"
        let prompt = """
        The user's name is \(Settings.userName). Meeting started \(fmt.string(from: meetingStart)) \
        (timezone \(TimeZone.current.identifier)).

        Transcript:
        \(transcript)
        """

        let args = ["-p", "--output-format", "json", "--model", Settings.claudeModel,
                    "--setting-sources", "project", "--strict-mcp-config", "--disable-slash-commands",
                    "--tools", "", "--no-session-persistence", "--system-prompt", systemPrompt]
        let out = try await run(claude, args, stdin: prompt, timeout: 300)

        struct Envelope: Decodable { var result: String?; var is_error: Bool? }
        guard let env = try? JSONDecoder().decode(Envelope.self, from: out),
              env.is_error != true, let text = env.result else {
            throw AppError.message("claude returned an error: \(String(data: out, encoding: .utf8)?.prefix(400) ?? "")")
        }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end,
              let json = String(text[start...end]).data(using: .utf8),
              let analysis = try? JSONDecoder().decode(Analysis.self, from: json) else {
            throw AppError.message("Could not parse claude's reply: \(text.prefix(400))")
        }
        return analysis
    }

    private static func run(_ exe: String, _ args: [String], stdin: String, timeout: TimeInterval) async throws -> Data {
        try await withCheckedThrowingContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            p.currentDirectoryURL = Store.workDir
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:" + (env["PATH"] ?? "/usr/bin:/bin")
            p.environment = env
            let inPipe = Pipe(), outPipe = Pipe(), errPipe = Pipe()
            p.standardInput = inPipe
            p.standardOutput = outPipe
            p.standardError = errPipe

            var collected = Data()
            let lock = NSLock()
            outPipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                lock.lock(); collected.append(d); lock.unlock()
            }
            p.terminationHandler = { proc in
                outPipe.fileHandleForReading.readabilityHandler = nil
                lock.lock()
                collected.append(outPipe.fileHandleForReading.readDataToEndOfFile())
                let data = collected
                lock.unlock()
                if proc.terminationStatus == 0 {
                    cont.resume(returning: data)
                } else {
                    let err = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    cont.resume(throwing: AppError.message("claude exited \(proc.terminationStatus): \(err.prefix(400))"))
                }
            }
            do { try p.run() } catch { cont.resume(throwing: error); return }

            DispatchQueue.global().async {
                inPipe.fileHandleForWriting.write(Data(stdin.utf8))
                try? inPipe.fileHandleForWriting.close()
            }
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                if p.isRunning { p.terminate() }
            }
        }
    }
}
