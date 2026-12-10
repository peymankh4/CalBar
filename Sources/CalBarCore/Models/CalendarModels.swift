import Foundation
import CoreGraphics

public struct RGBColor: Equatable, Hashable, Sendable, Codable {
    public let red: Double
    public let green: Double
    public let blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public init(cgColor: CGColor?) {
        guard let cgColor = cgColor,
              let rgb = cgColor.converted(
                to: CGColorSpace(name: CGColorSpace.sRGB)!,
                intent: .defaultIntent,
                options: nil
              ),
              let components = rgb.components,
              components.count >= 3 else {
            self.red = 0.25
            self.green = 0.52
            self.blue = 0.96
            return
        }
        self.red = Double(components[0])
        self.green = Double(components[1])
        self.blue = Double(components[2])
    }

    public static let defaultBlue = RGBColor(red: 0.25, green: 0.52, blue: 0.96)
    public static let notionRed = RGBColor(red: 0.92, green: 0.34, blue: 0.34)
    public static let notionGreen = RGBColor(red: 0.18, green: 0.68, blue: 0.45)
    public static let notionPurple = RGBColor(red: 0.58, green: 0.40, blue: 0.92)
    public static let notionOrange = RGBColor(red: 0.93, green: 0.54, blue: 0.20)
}

public struct CalendarInfo: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let sourceTitle: String
    public let color: RGBColor

    public init(id: String, title: String, sourceTitle: String, color: RGBColor) {
        self.id = id
        self.title = title
        self.sourceTitle = sourceTitle
        self.color = color
    }
}

public struct EventAlarmInfo: Equatable, Hashable, Sendable {
    public let relativeOffset: TimeInterval?
    public let absoluteDate: Date?

    public init(relativeOffset: TimeInterval? = nil, absoluteDate: Date? = nil) {
        self.relativeOffset = relativeOffset
        self.absoluteDate = absoluteDate
    }

    public func triggerDate(for eventStart: Date) -> Date? {
        if let absoluteDate {
            return absoluteDate
        }
        if let relativeOffset {
            return eventStart.addingTimeInterval(relativeOffset)
        }
        return nil
    }

    public var humanDescription: String {
        if let absoluteDate {
            let formatter = DateFormatter()
            formatter.dateStyle = .short
            formatter.timeStyle = .short
            return formatter.string(from: absoluteDate)
        }
        guard let offset = relativeOffset else {
            return "At time of event"
        }
        let seconds = Int(round(-offset))
        if seconds <= 0 {
            return "At time of event"
        } else if seconds < 60 {
            return "\(seconds) sec before"
        } else if seconds < 3600 {
            let mins = seconds / 60
            return "\(mins) min before"
        } else if seconds < 86400 {
            let hours = seconds / 3600
            let remMins = (seconds % 3600) / 60
            if remMins == 0 {
                return hours == 1 ? "1 hour before" : "\(hours) hours before"
            }
            return "\(hours)h \(remMins)m before"
        } else {
            let days = seconds / 86400
            return days == 1 ? "1 day before" : "\(days) days before"
        }
    }
}

public enum AttendeeRSVPStatus: String, Sendable, Equatable, Hashable {
    case accepted
    case tentative
    case declined
    case pending
    case unknown
}

public struct AttendeeInfo: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let email: String?
    public let status: AttendeeRSVPStatus
    public let isCurrentUser: Bool

    public init(id: String, name: String, email: String?, status: AttendeeRSVPStatus, isCurrentUser: Bool) {
        self.id = id
        self.name = name
        self.email = email
        self.status = status
        self.isCurrentUser = isCurrentUser
    }
}

public struct CalendarEventItem: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let eventIdentifier: String
    public let calendarItemIdentifier: String
    public let title: String
    public let startDate: Date
    public let endDate: Date
    public let isAllDay: Bool
    public let calendarID: String
    public let calendarTitle: String
    public let calendarColor: RGBColor
    public let location: String?
    public let notes: String?
    public let url: URL?
    public let meetingLink: MeetingLink?
    public let alarms: [EventAlarmInfo]
    public let attendees: [AttendeeInfo]
    public let isDeclined: Bool
    public let isTentative: Bool
    public let hasRecurrence: Bool
    public let organizerName: String?

    public init(
        id: String,
        eventIdentifier: String,
        calendarItemIdentifier: String = "",
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool,
        calendarID: String,
        calendarTitle: String,
        calendarColor: RGBColor,
        location: String? = nil,
        notes: String? = nil,
        url: URL? = nil,
        meetingLink: MeetingLink? = nil,
        alarms: [EventAlarmInfo] = [],
        attendees: [AttendeeInfo] = [],
        isDeclined: Bool = false,
        isTentative: Bool = false,
        hasRecurrence: Bool = false,
        organizerName: String? = nil
    ) {
        self.id = id
        self.eventIdentifier = eventIdentifier
        self.calendarItemIdentifier = calendarItemIdentifier.isEmpty ? eventIdentifier : calendarItemIdentifier
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.calendarColor = calendarColor
        self.location = location
        self.notes = notes
        self.url = url
        self.meetingLink = meetingLink
        self.alarms = alarms
        self.attendees = attendees
        self.isDeclined = isDeclined
        self.isTentative = isTentative
        self.hasRecurrence = hasRecurrence
        self.organizerName = organizerName
    }

    public func isOngoing(at now: Date) -> Bool {
        !isAllDay && startDate <= now && endDate > now
    }

    public func isPast(at now: Date) -> Bool {
        !isAllDay && endDate <= now
    }

    public func isUpcoming(at now: Date) -> Bool {
        !isAllDay && startDate > now
    }

    public var durationMinutes: Int {
        max(0, Int(round(endDate.timeIntervalSince(startDate) / 60.0)))
    }

    public var durationString: String {
        let mins = durationMinutes
        if mins < 60 {
            return "\(mins)m"
        }
        let h = mins / 60
        let m = mins % 60
        return m == 0 ? "\(h)h" : "\(h)h \(m)m"
    }

    public func timeRangeString(locale: Locale = .current) -> String {
        if isAllDay {
            return "All day"
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = "HH:mm"
        return "\(formatter.string(from: startDate)) – \(formatter.string(from: endDate))"
    }

    /// Deep link that opens this exact event (and its inspector) in Apple Calendar on macOS.
    public var appleCalendarDeepLinkURL: URL? {
        guard !calendarItemIdentifier.isEmpty else { return nil }
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        let dateToken = formatter.string(from: startDate)
        let encodedID = calendarItemIdentifier.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? calendarItemIdentifier
        return URL(string: "ical://ekevent/\(dateToken)/\(encodedID)?method=show&options=more")
    }
}

public struct DaySection: Identifiable, Equatable, Sendable {
    public let id: String
    public let date: Date
    public let isToday: Bool
    public let relativeTitle: String
    public let subtitle: String
    public let allDayEvents: [CalendarEventItem]
    public let timedEvents: [CalendarEventItem]

    public var isEmpty: Bool {
        allDayEvents.isEmpty && timedEvents.isEmpty
    }

    public var totalCount: Int {
        allDayEvents.count + timedEvents.count
    }

    public init(
        id: String,
        date: Date,
        isToday: Bool,
        relativeTitle: String,
        subtitle: String,
        allDayEvents: [CalendarEventItem],
        timedEvents: [CalendarEventItem]
    ) {
        self.id = id
        self.date = date
        self.isToday = isToday
        self.relativeTitle = relativeTitle
        self.subtitle = subtitle
        self.allDayEvents = allDayEvents
        self.timedEvents = timedEvents
    }
}

public enum AgendaBuilder {
    public static func buildThreeDaySections(
        events: [CalendarEventItem],
        now: Date,
        calendar: Calendar = .current,
        showDeclined: Bool = false
    ) -> [DaySection] {
        let filtered = showDeclined ? events : events.filter { !$0.isDeclined }
        let startOfToday = calendar.startOfDay(for: now)

        let dateSubtitleFormatter = DateFormatter()
        dateSubtitleFormatter.calendar = calendar
        dateSubtitleFormatter.timeZone = calendar.timeZone
        dateSubtitleFormatter.dateFormat = "EEE, MMM d"

        let weekdayFormatter = DateFormatter()
        weekdayFormatter.calendar = calendar
        weekdayFormatter.timeZone = calendar.timeZone
        weekdayFormatter.dateFormat = "EEEE"

        let idFormatter = DateFormatter()
        idFormatter.calendar = calendar
        idFormatter.timeZone = calendar.timeZone
        idFormatter.dateFormat = "yyyy-MM-dd"

        return (0..<3).compactMap { offset -> DaySection? in
            guard let dayStart = calendar.date(byAdding: .day, value: offset, to: startOfToday),
                  let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) else {
                return nil
            }

            let dayEvents = filtered.filter { event in
                if event.isAllDay {
                    return event.startDate < dayEnd && event.endDate > dayStart
                } else {
                    return event.startDate < dayEnd && event.endDate > dayStart
                }
            }

            let allDay = dayEvents
                .filter { $0.isAllDay }
                .sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }

            let timed = dayEvents
                .filter { !$0.isAllDay }
                .sorted { lhs, rhs in
                    if lhs.startDate != rhs.startDate {
                        return lhs.startDate < rhs.startDate
                    }
                    return lhs.endDate < rhs.endDate
                }

            let relativeTitle: String
            switch offset {
            case 0: relativeTitle = "Today"
            case 1: relativeTitle = "Tomorrow"
            default: relativeTitle = weekdayFormatter.string(from: dayStart)
            }

            return DaySection(
                id: idFormatter.string(from: dayStart),
                date: dayStart,
                isToday: offset == 0,
                relativeTitle: relativeTitle,
                subtitle: dateSubtitleFormatter.string(from: dayStart),
                allDayEvents: allDay,
                timedEvents: timed
            )
        }
    }
}
