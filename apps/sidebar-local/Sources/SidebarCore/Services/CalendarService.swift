import AppKit
import EventKit
import Foundation

public struct CalendarEventItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let isAllDay: Bool
    public let location: String?
    public let calendarTitle: String
    public let calendarColorHex: String
}

public struct ReminderItem: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let dueDate: Date?
    public let isCompleted: Bool
}

/// Reads and writes macOS Calendar events and Reminders via EventKit.
@MainActor
public final class CalendarService: ObservableObject {
    public static let shared = CalendarService()

    @Published public private(set) var events: [CalendarEventItem] = []
    @Published public private(set) var reminders: [ReminderItem] = []
    @Published public private(set) var hasCalendarAccess: Bool = false
    @Published public private(set) var hasRemindersAccess: Bool = false

    private let store = EKEventStore()

    private init() {
        refreshAuthorization()
    }

    public func refreshAuthorization() {
        let cal = EKEventStore.authorizationStatus(for: .event)
        let rem = EKEventStore.authorizationStatus(for: .reminder)
        if #available(macOS 14.0, *) {
            hasCalendarAccess = (cal == .authorized || cal == .fullAccess)
            hasRemindersAccess = (rem == .authorized || rem == .fullAccess)
        } else {
            hasCalendarAccess = (cal == .authorized)
            hasRemindersAccess = (rem == .authorized)
        }
        if hasCalendarAccess { refreshEvents() }
        if hasRemindersAccess { refreshReminders() }
    }

    public func requestAccess() async {
        if #available(macOS 14.0, *) {
            _ = try? await store.requestFullAccessToEvents()
            _ = try? await store.requestFullAccessToReminders()
        } else {
            _ = try? await store.requestAccess(to: .event)
            _ = try? await store.requestAccess(to: .reminder)
        }
        refreshAuthorization()
    }

    public func refreshEvents(daysAhead: Int = 7) {
        guard hasCalendarAccess else { return }
        let start = Calendar.current.startOfDay(for: Date())
        let end = Calendar.current.date(byAdding: .day, value: daysAhead, to: start) ?? start.addingTimeInterval(86400 * 7)
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: nil)
        let fetched = store.events(matching: predicate).sorted { $0.startDate < $1.startDate }
        events = fetched.map { ev in
            CalendarEventItem(
                id: ev.eventIdentifier ?? UUID().uuidString,
                title: ev.title ?? "(Untitled)",
                startDate: ev.startDate,
                endDate: ev.endDate,
                isAllDay: ev.isAllDay,
                location: ev.location,
                calendarTitle: ev.calendar.title,
                calendarColorHex: ev.calendar.color?.hexString ?? "#4DA3FFFF"
            )
        }
    }

    public func refreshReminders() {
        guard hasRemindersAccess else { return }
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: predicate) { [weak self] items in
            let mapped = (items ?? []).prefix(25).map { r in
                ReminderItem(
                    id: r.calendarItemIdentifier,
                    title: r.title ?? "Reminder",
                    dueDate: r.dueDateComponents?.date,
                    isCompleted: r.isCompleted
                )
            }
            Task { @MainActor in
                self?.reminders = mapped
            }
        }
    }

    public func createEvent(title: String, startDate: Date, durationMinutes: Int = 60) throws {
        guard hasCalendarAccess, let defaultCal = store.defaultCalendarForNewEvents else { return }
        let ev = EKEvent(eventStore: store)
        ev.title = title
        ev.startDate = startDate
        ev.endDate = startDate.addingTimeInterval(TimeInterval(durationMinutes * 60))
        ev.calendar = defaultCal
        try store.save(ev, span: .thisEvent)
        refreshEvents()
    }

    public func completeReminder(id: String) {
        guard hasRemindersAccess,
              let item = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        item.isCompleted = true
        try? store.save(item, commit: true)
        refreshReminders()
    }
}

private extension NSColor {
    var hexString: String {
        guard let rgb = usingColorSpace(.sRGB) else { return "#4DA3FFFF" }
        let r = Int(round(rgb.redComponent * 255))
        let g = Int(round(rgb.greenComponent * 255))
        let b = Int(round(rgb.blueComponent * 255))
        let a = Int(round(rgb.alphaComponent * 255))
        return String(format: "#%02X%02X%02X%02X", r, g, b, a)
    }
}
