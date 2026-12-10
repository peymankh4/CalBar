import Foundation
import EventKit
import Combine
import AppKit

public enum CalendarAuthState: Equatable, Sendable {
    case notDetermined
    case authorized
    case denied
    case restricted
}

@MainActor
public final class CalendarStore: ObservableObject {
    @Published public private(set) var authState: CalendarAuthState = .notDetermined
    @Published public private(set) var calendars: [CalendarInfo] = []
    @Published public private(set) var events: [CalendarEventItem] = []
    @Published public private(set) var sections: [DaySection] = []
    @Published public private(set) var menuBarState: MenuBarDisplayState = MenuBarDisplayState(
        text: "",
        dotColor: nil,
        activeEvent: nil,
        isImminent: false,
        isOngoing: false
    )
    @Published public private(set) var now: Date = Date()
    @Published public private(set) var lastSyncedAt: Date?
    @Published public private(set) var armedAlertCount: Int = 0
    @Published public private(set) var notificationPermission: NotificationPermissionState = .unknown

    // User preferences
    @Published public var hiddenCalendarIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(hiddenCalendarIDs), forKey: Keys.hiddenCalendars)
            reloadEvents()
        }
    }

    @Published public var menuBarStyle: MenuBarDisplayStyle {
        didSet {
            UserDefaults.standard.set(menuBarStyle.rawValue, forKey: Keys.menuBarStyle)
            refreshDerivedState()
        }
    }

    @Published public var showDeclinedEvents: Bool {
        didSet {
            UserDefaults.standard.set(showDeclinedEvents, forKey: Keys.showDeclined)
            refreshDerivedState()
        }
    }

    @Published public var showPastEventsToday: Bool {
        didSet {
            UserDefaults.standard.set(showPastEventsToday, forKey: Keys.showPastToday)
        }
    }

    @Published public var alertsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(alertsEnabled, forKey: Keys.alertsEnabled)
            syncAlerts()
        }
    }

    private enum Keys {
        static let hiddenCalendars = "calbar.hiddenCalendarIDs"
        static let menuBarStyle = "calbar.menuBarStyle"
        static let showDeclined = "calbar.showDeclined"
        static let showPastToday = "calbar.showPastToday"
        static let alertsEnabled = "calbar.alertsEnabled"
    }

    private let eventStore = EKEventStore()
    public let alertScheduler = AlertScheduler()
    nonisolated(unsafe) private var tickTimer: Timer?
    nonisolated(unsafe) private var storeChangeObserver: NSObjectProtocol?
    nonisolated(unsafe) private var wakeObserver: NSObjectProtocol?
    private let demoMode: Bool

    public init(demoMode: Bool = false) {
        self.demoMode = demoMode

        let savedHidden = UserDefaults.standard.stringArray(forKey: Keys.hiddenCalendars) ?? []
        self.hiddenCalendarIDs = Set(savedHidden)

        if let rawStyle = UserDefaults.standard.string(forKey: Keys.menuBarStyle),
           let parsed = MenuBarDisplayStyle(rawValue: rawStyle) {
            self.menuBarStyle = parsed
        } else {
            self.menuBarStyle = .titleAndTime
        }

        self.showDeclinedEvents = UserDefaults.standard.object(forKey: Keys.showDeclined) as? Bool ?? false
        self.showPastEventsToday = UserDefaults.standard.object(forKey: Keys.showPastToday) as? Bool ?? true
        self.alertsEnabled = UserDefaults.standard.object(forKey: Keys.alertsEnabled) as? Bool ?? true

        alertScheduler.configure()
        alertScheduler.canActOnAlerts = { [weak self] in
            guard let self else { return false }
            if !self.demoMode {
                self.updateAuthState()
            }
            return self.authState == .authorized && self.alertsEnabled
        }
        alertScheduler.resolveAuthorizedEvent = { [weak self] eventID in
            guard let self else { return nil }
            if !self.demoMode {
                self.updateAuthState()
                guard self.authState == .authorized else { return nil }
            }
            guard let event = self.events.first(where: { $0.id == eventID }) else { return nil }
            guard !event.isDeclined, !self.hiddenCalendarIDs.contains(event.calendarID) else { return nil }
            return event
        }
        alertScheduler.onOpenEventDetails = { [weak self] event in
            self?.openAppleCalendar(event: event)
        }

        if demoMode {
            #if DEBUG
            loadDemoData()
            #endif
        } else {
            updateAuthState()
            observeEventStoreChanges()
            if authState == .authorized {
                reloadEvents()
            } else {
                syncAlerts()
            }
        }

        startClockTimer()
    }

    deinit {
        tickTimer?.invalidate()
        if let obs = storeChangeObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let wake = wakeObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(wake)
        }
    }

    public func requestCalendarAccess() async {
        guard !demoMode else {
            #if DEBUG
            loadDemoData()
            #endif
            return
        }
        do {
            let granted = try await eventStore.requestFullAccessToEvents()
            updateAuthState()
            if granted {
                reloadEvents()
            } else {
                syncAlerts()
            }
        } catch {
            updateAuthState()
            syncAlerts()
        }
    }

    public func updateAuthState() {
        let status = EKEventStore.authorizationStatus(for: .event)
        switch status {
        case .fullAccess, .authorized:
            authState = .authorized
        case .notDetermined:
            authState = .notDetermined
        case .denied, .writeOnly:
            authState = .denied
        case .restricted:
            authState = .restricted
        @unknown default:
            authState = .denied
        }
    }

    public func toggleCalendar(_ id: String) {
        if hiddenCalendarIDs.contains(id) {
            hiddenCalendarIDs.remove(id)
        } else {
            hiddenCalendarIDs.insert(id)
        }
    }

    public func isCalendarVisible(_ id: String) -> Bool {
        !hiddenCalendarIDs.contains(id)
    }

    public func reloadEvents() {
        if demoMode {
            #if DEBUG
            loadDemoData()
            #endif
            return
        }
        updateAuthState()
        guard authState == .authorized else {
            calendars = []
            events = []
            refreshDerivedState()
            syncAlerts()
            return
        }

        let ekCalendars = eventStore.calendars(for: .event)
        calendars = ekCalendars
            .map { cal in
                CalendarInfo(
                    id: cal.calendarIdentifier,
                    title: cal.title,
                    sourceTitle: cal.source?.title ?? "Local",
                    color: RGBColor(cgColor: cal.cgColor)
                )
            }
            .sorted { lhs, rhs in
                if lhs.sourceTitle != rhs.sourceTitle {
                    return lhs.sourceTitle.localizedCaseInsensitiveCompare(rhs.sourceTitle) == .orderedAscending
                }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }

        let visibleCalendars = ekCalendars.filter { !hiddenCalendarIDs.contains($0.calendarIdentifier) }
        guard !visibleCalendars.isEmpty else {
            events = []
            lastSyncedAt = Date()
            refreshDerivedState()
            syncAlerts()
            return
        }

        let currentDate = Date()
        now = currentDate
        let calendar = Calendar.current
        let startOfToday = calendar.startOfDay(for: currentDate)
        let fetchStart = calendar.date(byAdding: .day, value: -1, to: startOfToday) ?? startOfToday
        let fetchEnd = calendar.date(byAdding: .day, value: 3, to: startOfToday) ?? currentDate.addingTimeInterval(3 * 86400)

        let predicate = eventStore.predicateForEvents(
            withStart: fetchStart,
            end: fetchEnd,
            calendars: visibleCalendars
        )

        let fetched = eventStore.events(matching: predicate)
        events = fetched.map { mapEKEvent($0) }
        lastSyncedAt = currentDate
        refreshDerivedState()
        syncAlerts()
    }

    public func refreshDerivedState() {
        let currentDate = Date()
        now = currentDate
        sections = AgendaBuilder.buildThreeDaySections(
            events: events,
            now: currentDate,
            showDeclined: showDeclinedEvents
        )
        menuBarState = MenuBarFormatter.format(
            events: events,
            now: currentDate,
            style: menuBarStyle,
            showDeclined: showDeclinedEvents
        )
    }

    public func syncAlerts() {
        let shouldArm = alertsEnabled && authState == .authorized
        let currentEvents = shouldArm ? events : []
        Task {
            await alertScheduler.syncAlerts(for: currentEvents, enabled: shouldArm, now: Date())
            await alertScheduler.refreshAuthorizationStatus()
            self.armedAlertCount = alertScheduler.armedCount
            self.notificationPermission = alertScheduler.permissionState
        }
    }

    public func sendTestAlert() {
        Task {
            await alertScheduler.sendTestAlert()
            await alertScheduler.refreshAuthorizationStatus()
            self.notificationPermission = alertScheduler.permissionState
        }
    }

    public func openAppleCalendar(event: CalendarEventItem? = nil) {
        if let url = event?.appleCalendarDeepLinkURL {
            NSWorkspace.shared.open(url)
            return
        }
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") {
            NSWorkspace.shared.openApplication(at: appURL, configuration: NSWorkspace.OpenConfiguration())
        }
    }

    public func openSystemCalendarSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }

    public func openSystemNotificationSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
            NSWorkspace.shared.open(url)
        }
    }

    public func joinActiveMeeting() {
        if let link = menuBarState.activeEvent?.meetingLink {
            NSWorkspace.shared.open(link.url)
        }
    }

    // MARK: - Private

    private func startClockTimer() {
        tickTimer?.invalidate()
        tickTimer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let prevDay = Calendar.current.startOfDay(for: self.now)
                let currDay = Calendar.current.startOfDay(for: Date())
                if prevDay != currDay {
                    self.reloadEvents()
                } else {
                    self.refreshDerivedState()
                }
            }
        }
    }

    private func observeEventStoreChanges() {
        storeChangeObserver = NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged,
            object: eventStore,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reloadEvents()
            }
        }

        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.reloadEvents()
            }
        }
    }

    private func mapEKEvent(_ ek: EKEvent) -> CalendarEventItem {
        let start = ek.startDate ?? Date()
        let end = ek.endDate ?? start.addingTimeInterval(1800)
        let eventID = ek.eventIdentifier ?? UUID().uuidString
        let occurrenceID = "\(eventID)-\(Int(start.timeIntervalSince1970))"

        let alarms: [EventAlarmInfo] = (ek.alarms ?? []).map { alarm in
            if let abs = alarm.absoluteDate {
                return EventAlarmInfo(relativeOffset: nil, absoluteDate: abs)
            } else {
                return EventAlarmInfo(relativeOffset: alarm.relativeOffset, absoluteDate: nil)
            }
        }

        var isDeclined = false
        var isTentative = false
        let attendees: [AttendeeInfo] = (ek.attendees ?? []).enumerated().map { idx, participant in
            let rsvp: AttendeeRSVPStatus
            switch participant.participantStatus {
            case .accepted: rsvp = .accepted
            case .tentative: rsvp = .tentative
            case .declined: rsvp = .declined
            case .pending: rsvp = .pending
            default: rsvp = .unknown
            }
            if participant.isCurrentUser {
                if rsvp == .declined { isDeclined = true }
                if rsvp == .tentative { isTentative = true }
            }
            let urlStr = participant.url.absoluteString
            let email = urlStr.hasPrefix("mailto:") ? String(urlStr.dropFirst(7)) : nil
            let displayName = participant.name ?? email ?? "Attendee"
            return AttendeeInfo(
                id: "\(occurrenceID)-att-\(idx)",
                name: displayName,
                email: email,
                status: rsvp,
                isCurrentUser: participant.isCurrentUser
            )
        }

        let meetingLink = MeetingLinkDetector.detect(
            url: ek.url,
            location: ek.location,
            notes: ek.notes
        )

        return CalendarEventItem(
            id: occurrenceID,
            eventIdentifier: eventID,
            calendarItemIdentifier: ek.calendarItemIdentifier,
            title: ek.title?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false ? ek.title! : "(No title)",
            startDate: start,
            endDate: end,
            isAllDay: ek.isAllDay,
            calendarID: ek.calendar?.calendarIdentifier ?? "",
            calendarTitle: ek.calendar?.title ?? "Calendar",
            calendarColor: RGBColor(cgColor: ek.calendar?.cgColor),
            location: ek.location,
            notes: ek.notes,
            url: ek.url,
            meetingLink: meetingLink,
            alarms: alarms,
            attendees: attendees,
            isDeclined: isDeclined,
            isTentative: isTentative,
            hasRecurrence: ek.hasRecurrenceRules,
            organizerName: ek.organizer?.name
        )
    }

    #if DEBUG
    private func loadDemoData() {
        authState = .authorized
        let currentDate = Date()
        now = currentDate
        let cal = Calendar.current
        let todayStart = cal.startOfDay(for: currentDate)

        calendars = [
            CalendarInfo(id: "work", title: "Work", sourceTitle: "iCloud", color: .defaultBlue),
            CalendarInfo(id: "personal", title: "Personal", sourceTitle: "iCloud", color: .notionGreen),
            CalendarInfo(id: "team", title: "Team", sourceTitle: "Google", color: .notionPurple)
        ]

        let tomorrowStart = cal.date(byAdding: .day, value: 1, to: todayStart)!
        let day3Start = cal.date(byAdding: .day, value: 2, to: todayStart)!

        events = [
            CalendarEventItem(
                id: "demo-allday",
                eventIdentifier: "demo-allday",
                title: "Design Sprint",
                startDate: todayStart,
                endDate: tomorrowStart,
                isAllDay: true,
                calendarID: "team",
                calendarTitle: "Team",
                calendarColor: .notionPurple
            ),
            CalendarEventItem(
                id: "demo-past",
                eventIdentifier: "demo-past",
                title: "Morning Standup",
                startDate: currentDate.addingTimeInterval(-90 * 60),
                endDate: currentDate.addingTimeInterval(-60 * 60),
                isAllDay: false,
                calendarID: "work",
                calendarTitle: "Work",
                calendarColor: .defaultBlue,
                meetingLink: MeetingLink(url: URL(string: "https://meet.google.com/abc-defg-hij")!, provider: .googleMeet),
                alarms: [EventAlarmInfo(relativeOffset: -600)]
            ),
            CalendarEventItem(
                id: "demo-next",
                eventIdentifier: "demo-next",
                title: "Weekly Product Sync",
                startDate: currentDate.addingTimeInterval(8 * 60),
                endDate: currentDate.addingTimeInterval(38 * 60),
                isAllDay: false,
                calendarID: "work",
                calendarTitle: "Work",
                calendarColor: .defaultBlue,
                location: "Google Meet",
                notes: "Review quarterly roadmap milestones and upcoming releases.",
                meetingLink: MeetingLink(url: URL(string: "https://meet.google.com/xyz-uvwx-rst")!, provider: .googleMeet),
                alarms: [EventAlarmInfo(relativeOffset: -600), EventAlarmInfo(relativeOffset: 0)],
                attendees: [
                    AttendeeInfo(id: "a1", name: "Alex Rivera", email: "alex@example.com", status: .accepted, isCurrentUser: false),
                    AttendeeInfo(id: "a2", name: "Sam Taylor", email: "sam@example.com", status: .accepted, isCurrentUser: false)
                ]
            ),
            CalendarEventItem(
                id: "demo-later",
                eventIdentifier: "demo-later",
                title: "Frontend Design Review",
                startDate: currentDate.addingTimeInterval(95 * 60),
                endDate: currentDate.addingTimeInterval(140 * 60),
                isAllDay: false,
                calendarID: "team",
                calendarTitle: "Team",
                calendarColor: .notionPurple,
                location: "Zoom",
                meetingLink: MeetingLink(url: URL(string: "https://us05web.zoom.us/j/1234567890")!, provider: .zoom),
                alarms: [EventAlarmInfo(relativeOffset: -900)]
            ),
            CalendarEventItem(
                id: "demo-tom-1",
                eventIdentifier: "demo-tom-1",
                title: "1:1 Check-in",
                startDate: cal.date(byAdding: .hour, value: 10, to: tomorrowStart)!,
                endDate: cal.date(byAdding: .minute, value: 30, to: cal.date(byAdding: .hour, value: 10, to: tomorrowStart)!)!,
                isAllDay: false,
                calendarID: "work",
                calendarTitle: "Work",
                calendarColor: .defaultBlue,
                meetingLink: MeetingLink(url: URL(string: "https://meet.google.com/def-ghij-klm")!, provider: .googleMeet),
                alarms: [EventAlarmInfo(relativeOffset: -600)]
            ),
            CalendarEventItem(
                id: "demo-tom-2",
                eventIdentifier: "demo-tom-2",
                title: "Architecture Workshop",
                startDate: cal.date(byAdding: .hour, value: 14, to: tomorrowStart)!,
                endDate: cal.date(byAdding: .hour, value: 15, to: tomorrowStart)!,
                isAllDay: false,
                calendarID: "work",
                calendarTitle: "Work",
                calendarColor: .notionOrange,
                meetingLink: MeetingLink(url: URL(string: "https://zoom.us/j/9876543210")!, provider: .zoom),
                alarms: [EventAlarmInfo(relativeOffset: -900)]
            ),
            CalendarEventItem(
                id: "demo-day3-1",
                eventIdentifier: "demo-day3-1",
                title: "Weekend Hike",
                startDate: cal.date(byAdding: .hour, value: 10, to: day3Start)!,
                endDate: cal.date(byAdding: .hour, value: 12, to: day3Start)!,
                isAllDay: false,
                calendarID: "personal",
                calendarTitle: "Personal",
                calendarColor: .notionGreen,
                location: "Greenwich Park",
                alarms: [EventAlarmInfo(relativeOffset: -3600)]
            )
        ]

        lastSyncedAt = currentDate
        armedAlertCount = 5
        refreshDerivedState()
    }
    #endif
}
