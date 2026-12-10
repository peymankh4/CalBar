import Foundation
import UserNotifications
import AppKit

public struct ScheduledEventAlert: Equatable, Sendable {
    public let identifier: String
    public let eventID: String
    public let title: String
    public let subtitle: String
    public let body: String
    public let fireDate: Date
    public let hasMeetingLink: Bool

    public init(
        identifier: String,
        eventID: String,
        title: String,
        subtitle: String,
        body: String,
        fireDate: Date,
        hasMeetingLink: Bool
    ) {
        self.identifier = identifier
        self.eventID = eventID
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.fireDate = fireDate
        self.hasMeetingLink = hasMeetingLink
    }
}

public enum AlertPlanBuilder {
    public static let managedPrefix = "calbar-"
    public static let alarmPrefix = "calbar-alarm-"
    public static let snoozePrefix = "calbar-snooze-"

    /// Computes upcoming alerts strictly from each event's Apple Calendar alarms (`EKAlarm`),
    /// with per-event deduplication, per-event caps, and round-robin slot allocation so one
    /// noisy event cannot starve reminders for other events.
    public static func buildUpcomingAlerts(
        events: [CalendarEventItem],
        now: Date,
        horizonDays: Int = 3,
        maxAlerts: Int = 48,
        maxAlarmsPerEvent: Int = 3,
        minAlarmSpacingSeconds: TimeInterval = 60
    ) -> [ScheduledEventAlert] {
        guard maxAlerts > 0, maxAlarmsPerEvent > 0 else { return [] }
        let horizonEnd = now.addingTimeInterval(TimeInterval(horizonDays) * 86400)

        var perEventBuckets: [[ScheduledEventAlert]] = []

        for event in events where !event.isDeclined {
            guard !event.alarms.isEmpty else { continue }

            // Gather all valid future trigger dates for this event
            let futureDates = event.alarms
                .compactMap { $0.triggerDate(for: event.startDate) }
                .filter { $0 > now.addingTimeInterval(1) && $0 <= horizonEnd }
                .sorted()

            guard !futureDates.isEmpty else { continue }

            // Deduplicate closely spaced alarms (keeping the one closer to start when within minAlarmSpacingSeconds)
            var deduped: [Date] = []
            for fireDate in futureDates {
                if let last = deduped.last, fireDate.timeIntervalSince(last) < minAlarmSpacingSeconds {
                    deduped[deduped.count - 1] = fireDate
                } else {
                    deduped.append(fireDate)
                }
            }

            // Cap alarms per event, prioritizing the ones closest to the event start
            let cappedDates: [Date]
            if deduped.count > maxAlarmsPerEvent {
                cappedDates = Array(deduped.suffix(maxAlarmsPerEvent))
            } else {
                cappedDates = deduped
            }

            let bucket: [ScheduledEventAlert] = cappedDates.enumerated().map { index, fireDate in
                let timestampKey = Int(fireDate.timeIntervalSince1970)
                let id = "\(alarmPrefix)\(event.eventIdentifier)-\(timestampKey)-\(index)"

                let subtitle: String
                if event.isAllDay {
                    subtitle = "\(event.calendarTitle) · All day"
                } else {
                    let lead = max(0, event.startDate.timeIntervalSince(fireDate))
                    if lead < 60 {
                        subtitle = "Starting now · \(event.timeRangeString())"
                    } else {
                        subtitle = "In \(MenuBarFormatter.formatCompactDuration(lead)) · \(event.timeRangeString())"
                    }
                }

                var bodyParts: [String] = []
                if let meeting = event.meetingLink {
                    bodyParts.append("Join via \(meeting.provider.displayName)")
                } else if let location = event.location, !location.isEmpty {
                    bodyParts.append(location)
                }
                bodyParts.append(event.calendarTitle)

                return ScheduledEventAlert(
                    identifier: id,
                    eventID: event.id,
                    title: event.title,
                    subtitle: subtitle,
                    body: bodyParts.joined(separator: " · "),
                    fireDate: fireDate,
                    hasMeetingLink: event.meetingLink != nil
                )
            }

            if !bucket.isEmpty {
                perEventBuckets.append(bucket)
            }
        }

        // Order event buckets by their earliest upcoming alert
        perEventBuckets.sort { ($0.first?.fireDate ?? .distantFuture) < ($1.first?.fireDate ?? .distantFuture) }

        // Round-robin allocation across events so every event gets at least one slot before any event gets a 2nd/3rd
        var selected: [ScheduledEventAlert] = []
        var seenIDs = Set<String>()

        for round in 0..<maxAlarmsPerEvent {
            for bucket in perEventBuckets {
                guard selected.count < maxAlerts else { break }
                guard round < bucket.count else { continue }
                let alert = bucket[round]
                if seenIDs.insert(alert.identifier).inserted {
                    selected.append(alert)
                }
            }
            if selected.count >= maxAlerts {
                break
            }
        }

        return selected.sorted { $0.fireDate < $1.fireDate }
    }
}

public enum NotificationPermissionState: String, Sendable {
    case unknown
    case authorized
    case denied
    case unavailable
}

@MainActor
public final class AlertScheduler: NSObject, UNUserNotificationCenterDelegate {
    public static let categoryWithMeeting = "CALBAR_EVENT_MEETING"
    public static let categoryPlain = "CALBAR_EVENT_PLAIN"
    public static let actionJoinMeeting = "CALBAR_JOIN_MEETING"
    public static let actionSnooze = "CALBAR_SNOOZE_5M"

    public private(set) var permissionState: NotificationPermissionState = .unknown
    public private(set) var armedCount: Int = 0

    /// Live revalidation hooks supplied by CalendarStore so notifications never trust stale userInfo URLs.
    public var canActOnAlerts: (() -> Bool)?
    public var resolveAuthorizedEvent: ((String) -> CalendarEventItem?)?
    public var onOpenEventDetails: ((CalendarEventItem) -> Void)?

    private var isBundledApp: Bool {
        Bundle.main.bundleIdentifier != nil && Bundle.main.bundlePath.hasSuffix(".app")
    }

    public override init() {
        super.init()
    }

    public func configure() {
        guard isBundledApp else {
            permissionState = .unavailable
            return
        }

        let center = UNUserNotificationCenter.current()
        center.delegate = self

        let joinAction = UNNotificationAction(
            identifier: Self.actionJoinMeeting,
            title: "Join Meeting",
            options: [.foreground]
        )
        let snoozeAction = UNNotificationAction(
            identifier: Self.actionSnooze,
            title: "Snooze 5 min",
            options: []
        )

        let meetingCategory = UNNotificationCategory(
            identifier: Self.categoryWithMeeting,
            actions: [joinAction, snoozeAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        let plainCategory = UNNotificationCategory(
            identifier: Self.categoryPlain,
            actions: [snoozeAction],
            intentIdentifiers: [],
            options: [.customDismissAction]
        )
        center.setNotificationCategories([meetingCategory, plainCategory])

        Task {
            await refreshAuthorizationStatus()
        }
    }

    public func requestAuthorization() async -> Bool {
        guard isBundledApp else {
            permissionState = .unavailable
            return false
        }
        let center = UNUserNotificationCenter.current()
        do {
            let granted = try await center.requestAuthorization(options: [.alert, .sound, .badge])
            permissionState = granted ? .authorized : .denied
            return granted
        } catch {
            permissionState = .denied
            return false
        }
    }

    public func refreshAuthorizationStatus() async {
        guard isBundledApp else {
            permissionState = .unavailable
            return
        }
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            permissionState = .authorized
        case .denied:
            permissionState = .denied
        case .notDetermined:
            permissionState = .unknown
        @unknown default:
            permissionState = .unknown
        }
    }

    /// Removes all CalBar-managed pending (including snoozed) and delivered notifications.
    public func clearAllManagedNotifications() async {
        guard isBundledApp else {
            armedCount = 0
            return
        }
        let center = UNUserNotificationCenter.current()

        let pending = await center.pendingNotificationRequests()
        let pendingIDs = pending
            .map(\.identifier)
            .filter { $0.hasPrefix(AlertPlanBuilder.managedPrefix) }
        if !pendingIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: pendingIDs)
        }

        let delivered = await center.deliveredNotifications()
        let deliveredIDs = delivered
            .map { $0.request.identifier }
            .filter { $0.hasPrefix(AlertPlanBuilder.managedPrefix) }
        if !deliveredIDs.isEmpty {
            center.removeDeliveredNotifications(withIdentifiers: deliveredIDs)
        }

        armedCount = 0
    }

    public func syncAlerts(for events: [CalendarEventItem], enabled: Bool, now: Date = Date()) async {
        guard isBundledApp else {
            armedCount = 0
            return
        }

        // Always purge stale alarms, snoozes, and delivered reminders before rescheduling
        await clearAllManagedNotifications()

        guard enabled, !events.isEmpty else {
            armedCount = 0
            return
        }

        if permissionState == .unknown {
            _ = await requestAuthorization()
        }

        guard permissionState == .authorized else {
            armedCount = 0
            return
        }

        let center = UNUserNotificationCenter.current()
        let alerts = AlertPlanBuilder.buildUpcomingAlerts(events: events, now: now)
        var scheduled = 0

        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.subtitle = alert.subtitle
            content.body = alert.body
            content.sound = .default
            content.interruptionLevel = .timeSensitive
            content.categoryIdentifier = alert.hasMeetingLink ? Self.categoryWithMeeting : Self.categoryPlain
            // Store only the event occurrence ID; never store raw URLs or passcodes in userInfo.
            content.userInfo = [
                "eventID": alert.eventID
            ]

            let components = Calendar.current.dateComponents(
                [.year, .month, .day, .hour, .minute, .second],
                from: alert.fireDate
            )
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let request = UNNotificationRequest(
                identifier: alert.identifier,
                content: content,
                trigger: trigger
            )

            do {
                try await center.add(request)
                scheduled += 1
            } catch {
                continue
            }
        }

        armedCount = scheduled
    }

    public func sendTestAlert() async {
        guard isBundledApp else { return }
        if permissionState == .unknown {
            _ = await requestAuthorization()
        }
        guard permissionState == .authorized else { return }

        let content = UNMutableNotificationContent()
        content.title = "CalBar Alerts Active"
        content.subtitle = "Synced with Apple Calendar alarms"
        content.body = "You'll get timely alerts with one-click Join buttons for Google Meet and Zoom."
        content.sound = .default
        content.categoryIdentifier = Self.categoryPlain

        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        let request = UNNotificationRequest(
            identifier: "calbar-test-\(UUID().uuidString)",
            content: content,
            trigger: trigger
        )
        try? await UNUserNotificationCenter.current().add(request)
    }

    /// Evaluates a notification response against live authorized state.
    public func handleNotificationAction(actionIdentifier: String, eventID: String?) async {
        guard let eventID, !eventID.isEmpty else { return }
        guard canActOnAlerts?() == true else {
            await clearAllManagedNotifications()
            return
        }
        guard let event = resolveAuthorizedEvent?(eventID) else {
            return
        }

        switch actionIdentifier {
        case Self.actionJoinMeeting:
            // Explicit Join action only: revalidate URL through MeetingLinkDetector before opening
            if let link = event.meetingLink,
               let validated = MeetingLinkDetector.validate(urlString: link.url.absoluteString) {
                NSWorkspace.shared.open(validated.url)
            }
        case UNNotificationDefaultActionIdentifier:
            // Tapping the notification body opens event details rather than dispatching a meeting URI
            onOpenEventDetails?(event)
        case Self.actionSnooze:
            guard isBundledApp else { return }
            let snoozeContent = UNMutableNotificationContent()
            snoozeContent.title = event.title
            snoozeContent.subtitle = "Snoozed · \(event.timeRangeString())"
            snoozeContent.body = event.calendarTitle
            snoozeContent.sound = .default
            snoozeContent.categoryIdentifier = event.meetingLink != nil ? Self.categoryWithMeeting : Self.categoryPlain
            snoozeContent.userInfo = ["eventID": event.id]

            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5 * 60, repeats: false)
            let req = UNNotificationRequest(
                identifier: "\(AlertPlanBuilder.snoozePrefix)\(UUID().uuidString)",
                content: snoozeContent,
                trigger: trigger
            )
            try? await UNUserNotificationCenter.current().add(req)
        default:
            break
        }
    }

    // MARK: - UNUserNotificationCenterDelegate

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated public func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse
    ) async {
        let eventID = response.notification.request.content.userInfo["eventID"] as? String
        let actionID = response.actionIdentifier
        await handleNotificationAction(actionIdentifier: actionID, eventID: eventID)
    }
}
