import EventKit
import Foundation

/// Adds actionables to Apple Reminders, which syncs to the iPhone through iCloud.
final class RemindersService {
    static let shared = RemindersService()
    private let store = EKEventStore()
    private static let listName = "Meeting Actionables"

    func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToReminders()) ?? false
    }

    private func list() throws -> EKCalendar {
        if let existing = store.calendars(for: .reminder).first(where: { $0.title == Self.listName }) {
            return existing
        }
        let cal = EKCalendar(for: .reminder, eventStore: store)
        cal.title = Self.listName
        guard let source = store.defaultCalendarForNewReminders()?.source ?? store.sources.first(where: { $0.sourceType == .calDAV }) else {
            throw AppError.message("No Reminders account available")
        }
        cal.source = source
        try store.saveCalendar(cal, commit: true)
        return cal
    }

    /// Falls back to 10:00 the next morning when the transcript gave no deadline.
    static func defaultDue(after date: Date) -> Date {
        let cal = Calendar.current
        let tomorrow = cal.date(byAdding: .day, value: 1, to: date) ?? date
        return cal.date(bySettingHour: 10, minute: 0, second: 0, of: tomorrow) ?? tomorrow
    }

    func add(_ item: Actionable, meetingTitle: String, due: Date) throws -> String {
        let r = EKReminder(eventStore: store)
        r.calendar = try list()
        r.title = item.task
        r.notes = "From meeting: \(meetingTitle)" + (item.owner.map { "\nOwner: \($0)" } ?? "")
        r.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
        r.addAlarm(EKAlarm(absoluteDate: due))
        try store.save(r, commit: true)
        return r.calendarItemIdentifier
    }

    func complete(id: String, done: Bool) {
        guard let r = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        r.isCompleted = done
        try? store.save(r, commit: true)
    }
}
