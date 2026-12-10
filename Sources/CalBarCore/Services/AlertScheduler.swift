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
    public let meetingURL: URL?
    public let meetingProviderName: String?

    public init(
        identifier: String,
        eventID: String,
        title: String,
        subtitle: String,
        body: String,
        fireDate: Date,
        meetingURL: URL?,
        meetingProviderName: String?
    ) {
        self.identifier = identifier
        self.eventID = eventID
        self.title = title
        self.subtitle = subtitle
        self.body = body
        self.fireDate = fireDate
        self.meetingURL = meetingURL
        self.meetingProviderName = meetingProviderName
    }
}

public enum AlertPlanBuilder {
    public static let identifierPrefix = "calbar-alarm-"

    /// Computes upcoming alerts strictly from each event's Apple Calendar alarms (`EKAlarm`).
    public static func buildUpcomingAlerts(
        events: [CalendarEventItem],
        now: Date,
        horizonDays: Int = 3,
        maxAlerts: Int = 48
    ) -> [ScheduledEventAlert] {
        let horizonEnd = now.addingTimeInterval(TimeInterval(horizonDays) * 86400)
        var planned: [ScheduledEventAlert] = []
        var seenIDs = Set<String>()

        let timeFormatter = DateFormatter()
        timeFormatter.dateFormat = "HH:mm"

        for event in events where !event.isDeclined {
            guard !event.alarms.isEmpty else { continue }

            for (index, alarm) in event.alarms.enumerated() {
                guard let fireDate = alarm.triggerDate(for: event.startDate) else { continue }
                guard fireDate > now.addingTimeInterval(1), fireDate <= horizonEnd else { continue }

                let timestampKey = Int(fireDate.timeIntervalSince1970)
                let id = "\(identifierPrefix)\(event.eventIdentifier)-\(timestampKey)-\(index)"
                guard seenIDs.insert(id).inserted else { continue }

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

                planned.append(
                    ScheduledEventAlert(
                        identifier: id,
                        eventID: event.id,
                        title: event.title,
                        subtitle: subtitle,
                        body: bodyParts.joined(separator: " · "),
                        fireDate: fireDate,
                        meetingURL: event.meetingLink?.url,
                        meetingProviderName: event.meetingLink?.provider.displayName
                    )
                )
            }
        }

        return planned
            .sorted { $0.fireDate < $1.fireDate }
            .prefix(maxAlerts)
            .map { $0 }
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

    public func syncAlerts(for events: [CalendarEventItem], enabled: Bool, now: Date = Date()) async {
        guard isBundledApp else {
            armedCount = 0
            return
        }

        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let existingCalBarIDs = pending
            .map(\.identifier)
            .filter { $0.hasPrefix(AlertPlanBuilder.identifierPrefix) }

        if !existingCalBarIDs.isEmpty {
            center.removePendingNotificationRequests(withIdentifiers: existingCalBarIDs)
        }

        guard enabled else {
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

        let alerts = AlertPlanBuilder.buildUpcomingAlerts(events: events, now: now)
        var scheduled = 0

        for alert in alerts {
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.subtitle = alert.subtitle
            content.body = alert.body
            content.sound = .default
            content.interruptionLevel = .timeSensitive

            if let meetingURL = alert.meetingURL {
                content.categoryIdentifier = Self.categoryWithMeeting
                content.userInfo = [
                    "meetingURL": meetingURL.absoluteString,
                    "eventTitle": alert.title
                ]
            } else {
                content.categoryIdentifier = Self.categoryPlain
                content.userInfo = [
                    "eventTitle": alert.title
                ]
            }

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
        let userInfo = response.notification.request.content.userInfo
        let meetingURLString = userInfo["meetingURL"] as? String
        let title = response.notification.request.content.title
        let subtitle = response.notification.request.content.subtitle
        let body = response.notification.request.content.body
        let category = response.notification.request.content.categoryIdentifier

        switch response.actionIdentifier {
        case Self.actionJoinMeeting, UNNotificationDefaultActionIdentifier:
            if let urlStr = meetingURLString, let url = URL(string: urlStr) {
                _ = await MainActor.run {
                    NSWorkspace.shared.open(url)
                }
            }
        case Self.actionSnooze:
            let snoozeContent = UNMutableNotificationContent()
            snoozeContent.title = title
            snoozeContent.subtitle = "Snoozed · \(subtitle)"
            snoozeContent.body = body
            snoozeContent.sound = .default
            snoozeContent.categoryIdentifier = category
            if let meetingURLString {
                snoozeContent.userInfo = ["meetingURL": meetingURLString, "eventTitle": title]
            }
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: 5 * 60, repeats: false)
            let req = UNNotificationRequest(
                identifier: "calbar-snooze-\(UUID().uuidString)",
                content: snoozeContent,
                trigger: trigger
            )
            try? await center.add(req)
        default:
            break
        }
    }
}
