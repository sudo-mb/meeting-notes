import Foundation

enum Store {
    static let root: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("MeetingNotes", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    /// Neutral cwd for headless `claude`, so no project hooks or CLAUDE.md load.
    static let workDir: URL = {
        let dir = root.appendingPathComponent("work", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func folder(_ m: Meeting) -> URL {
        let dir = root.appendingPathComponent("meetings", isDirectory: true)
            .appendingPathComponent(m.folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func file(_ m: Meeting, _ name: String) -> URL {
        folder(m).appendingPathComponent(name)
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    static func save(_ m: Meeting) {
        guard let data = try? encoder.encode(m) else { return }
        try? data.write(to: file(m, "meeting.json"), options: .atomic)
    }

    static func loadAll() -> [Meeting] {
        let dir = root.appendingPathComponent("meetings", isDirectory: true)
        let subs = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return subs.compactMap { sub in
            guard let data = try? Data(contentsOf: sub.appendingPathComponent("meeting.json")) else { return nil }
            return try? decoder.decode(Meeting.self, from: data)
        }.sorted { $0.startedAt > $1.startedAt }
    }

    static func delete(_ m: Meeting) {
        try? FileManager.default.removeItem(at: folder(m))
    }
}

enum Settings {
    static var userName: String {
        if let n = UserDefaults.standard.string(forKey: "userName"), !n.isEmpty { return n }
        return NSFullUserName().split(separator: " ").first.map(String.init) ?? "me"
    }
    static var claudeModel: String { UserDefaults.standard.string(forKey: "claudeModel") ?? "sonnet" }
    /// Turbo large-v3: several times faster than full large-v3; set "large-v3-v20240930" for the slower full model.
    static var whisperModel: String {
        UserDefaults.standard.string(forKey: "whisperModel") ?? "large-v3-v20240930_turbo_632MB"
    }
    /// ISO code forced on Whisper ("hi" keeps Hinglish); "auto" lets Whisper detect per file.
    static var whisperLanguage: String? {
        let v = UserDefaults.standard.string(forKey: "whisperLanguage") ?? "hi"
        return v == "auto" ? nil : v
    }
    static var claudePath: String? { UserDefaults.standard.string(forKey: "claudePath") }
    /// Seconds of mic silence from meeting apps before a recording ends.
    static var quietSeconds: Int { UserDefaults.standard.object(forKey: "quietSeconds") as? Int ?? 90 }
}
