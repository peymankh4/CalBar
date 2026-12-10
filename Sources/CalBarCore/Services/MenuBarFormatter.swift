import Foundation

public enum MenuBarDisplayStyle: String, CaseIterable, Codable, Sendable {
    case titleAndTime = "title_and_time"
    case titleOnly = "title_only"
    case timeOnly = "time_only"
    case iconOnly = "icon_only"

    public var label: String {
        switch self {
        case .titleAndTime: return "Event & countdown"
        case .titleOnly: return "Event title only"
        case .timeOnly: return "Countdown only"
        case .iconOnly: return "Icon only"
        }
    }
}

public struct MenuBarDisplayState: Equatable, Sendable {
    public let text: String
    public let dotColor: RGBColor?
    public let activeEvent: CalendarEventItem?
    public let isImminent: Bool
    public let isOngoing: Bool

    public init(
        text: String,
        dotColor: RGBColor?,
        activeEvent: CalendarEventItem?,
        isImminent: Bool,
        isOngoing: Bool
    ) {
        self.text = text
        self.dotColor = dotColor
        self.activeEvent = activeEvent
        self.isImminent = isImminent
        self.isOngoing = isOngoing
    }
}

public enum MenuBarFormatter {
    public static func selectActiveEvent(
        from events: [CalendarEventItem],
        now: Date,
        calendar: Calendar = .current,
        showDeclined: Bool = false
    ) -> CalendarEventItem? {
        let endOfToday = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now.addingTimeInterval(86400)

        let candidates = events
            .filter { !$0.isAllDay }
            .filter { showDeclined || !$0.isDeclined }
            .filter { $0.endDate > now && $0.startDate < endOfToday }
            .sorted { lhs, rhs in
                if lhs.startDate != rhs.startDate {
                    return lhs.startDate < rhs.startDate
                }
                return lhs.endDate < rhs.endDate
            }

        guard !candidates.isEmpty else { return nil }

        // Notion Calendar behavior: if an upcoming meeting starts within 5 minutes,
        // prioritize it over a currently ongoing meeting so you don't miss the switch.
        if let imminentUpcoming = candidates.first(where: {
            $0.startDate > now && $0.startDate.timeIntervalSince(now) <= 5 * 60
        }) {
            return imminentUpcoming
        }

        // Next, prefer a currently ongoing event (preferring the one ending soonest or starting latest).
        if let ongoing = candidates.first(where: { $0.isOngoing(at: now) }) {
            return ongoing
        }

        // Otherwise, the next upcoming event today.
        return candidates.first(where: { $0.startDate > now })
    }

    public static func format(
        events: [CalendarEventItem],
        now: Date,
        style: MenuBarDisplayStyle = .titleAndTime,
        maxTitleLength: Int = 22,
        calendar: Calendar = .current,
        showDeclined: Bool = false
    ) -> MenuBarDisplayState {
        guard let event = selectActiveEvent(from: events, now: now, calendar: calendar, showDeclined: showDeclined) else {
            return MenuBarDisplayState(
                text: "",
                dotColor: nil,
                activeEvent: nil,
                isImminent: false,
                isOngoing: false
            )
        }

        let ongoing = event.isOngoing(at: now)
        let countdown: String
        let isImminent: Bool

        if ongoing {
            let remaining = max(0, event.endDate.timeIntervalSince(now))
            countdown = "\(formatCompactDuration(remaining)) left"
            isImminent = true
        } else {
            let untilStart = max(0, event.startDate.timeIntervalSince(now))
            countdown = "in \(formatCompactDuration(untilStart))"
            isImminent = untilStart <= 10 * 60
        }

        let truncatedTitle = truncate(event.title, maxLength: maxTitleLength)
        let text: String
        switch style {
        case .titleAndTime:
            text = "\(truncatedTitle) · \(countdown)"
        case .titleOnly:
            text = truncatedTitle
        case .timeOnly:
            text = countdown
        case .iconOnly:
            text = ""
        }

        return MenuBarDisplayState(
            text: text,
            dotColor: event.calendarColor,
            activeEvent: event,
            isImminent: isImminent,
            isOngoing: ongoing
        )
    }

    public static func formatCompactDuration(_ interval: TimeInterval) -> String {
        let totalSeconds = Int(ceil(max(0, interval)))
        if totalSeconds < 60 {
            return "<1m"
        }
        let totalMinutes = Int(ceil(interval / 60.0))
        if totalMinutes < 60 {
            return "\(totalMinutes)m"
        }
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if mins == 0 {
            return "\(hours)h"
        }
        return "\(hours)h \(mins)m"
    }

    public static func relativeBannerText(for event: CalendarEventItem, now: Date) -> String {
        if event.isOngoing(at: now) {
            let remaining = event.endDate.timeIntervalSince(now)
            return "Now · \(formatCompactDuration(remaining)) left"
        } else if event.startDate > now {
            let until = event.startDate.timeIntervalSince(now)
            return "Starts in \(formatCompactDuration(until))"
        } else {
            return "Ended"
        }
    }

    public static func truncate(_ text: String, maxLength: Int) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count > maxLength, maxLength > 1 else {
            return trimmed
        }
        let prefix = trimmed.prefix(maxLength - 1).trimmingCharacters(in: .whitespaces)
        return "\(prefix)…"
    }
}
