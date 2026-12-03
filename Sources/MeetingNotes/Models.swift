import Foundation

enum MeetingStatus: String, Codable {
    case recording, transcribing, analyzing, reminding, done, failed
}

struct Actionable: Codable, Identifiable, Hashable {
    var id = UUID()
    var task: String
    var owner: String?
    var mine: Bool
    var due: Date?
    var reminderID: String?
    var done = false
}

struct Meeting: Codable, Identifiable, Hashable {
    var id = UUID()
    var title: String
    var apps: [String]
    var startedAt: Date
    var endedAt: Date?
    var status: MeetingStatus
    var transcript = ""
    var summary = ""
    var actionables: [Actionable] = []
    var error: String?

    var folderName: String { id.uuidString }
}

struct Analysis: Codable {
    struct Item: Codable {
        var task: String
        var owner: String?
        var mine: Bool?
        var due: String?
    }
    var title: String?
    var summary: String
    var actionables: [Item]
}

enum AppError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let m): return m }
    }
}
