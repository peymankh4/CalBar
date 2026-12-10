import XCTest
@testable import CalBarCore

final class CalBarCoreTests: XCTestCase {

    // MARK: - MeetingLinkDetector

    func testDetectsGoogleMeetFromLocationAndNotes() {
        let link = MeetingLinkDetector.detect(
            url: nil,
            location: "Join: https://meet.google.com/abc-defg-hij?authuser=0.",
            notes: nil
        )
        XCTAssertEqual(link?.provider, .googleMeet)
        XCTAssertEqual(link?.url.absoluteString, "https://meet.google.com/abc-defg-hij?authuser=0")
    }

    func testDetectsZoomSubdomainWithPassword() {
        let notes = "Topic: Design Review\nJoin Zoom Meeting\nhttps://us05web.zoom.us/j/81234567890?pwd=AbCdEf123456\nMeeting ID: 812 3456 7890"
        let link = MeetingLinkDetector.detect(url: nil, location: nil, notes: notes)
        XCTAssertEqual(link?.provider, .zoom)
        XCTAssertEqual(link?.url.absoluteString, "https://us05web.zoom.us/j/81234567890?pwd=AbCdEf123456")
    }

    func testDetectsTeamsAndWebexAndFaceTime() {
        let teams = MeetingLinkDetector.detect(
            url: nil,
            location: nil,
            notes: "Link: <https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc123>"
        )
        XCTAssertEqual(teams?.provider, .teams)

        let webex = MeetingLinkDetector.detect(
            url: nil,
            location: "https://acme.webex.com/meet/peyman",
            notes: nil
        )
        XCTAssertEqual(webex?.provider, .webex)

        let facetime = MeetingLinkDetector.detect(
            url: URL(string: "https://facetime.apple.com/join#v=1&p=abc"),
            location: nil,
            notes: nil
        )
        XCTAssertEqual(facetime?.provider, .faceTime)
    }

    func testReturnsNilForNonMeetingLinks() {
        let link = MeetingLinkDetector.detect(
            url: URL(string: "https://github.com/peymankh4/CalBar"),
            location: "London Office, Room 4B",
            notes: "Check https://example.com/agenda"
        )
        XCTAssertNil(link)
    }

    // MARK: - MenuBarFormatter

    func testMenuBarFormatsUpcomingEvent() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let event = makeEvent(
            id: "1",
            title: "Voice & Multimodal Architecture Sync",
            start: now.addingTimeInterval(12 * 60),
            end: now.addingTimeInterval(42 * 60)
        )

        let state = MenuBarFormatter.format(events: [event], now: now, style: .titleAndTime, maxTitleLength: 22)
        XCTAssertEqual(state.text, "Voice & Multimodal Ar… · in 12m")
        XCTAssertFalse(state.isOngoing)
        XCTAssertEqual(state.activeEvent?.id, "1")
    }

    func testMenuBarPrioritizesImminentUpcomingOverOngoing() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let ongoing = makeEvent(
            id: "ongoing",
            title: "Current Meeting",
            start: now.addingTimeInterval(-25 * 60),
            end: now.addingTimeInterval(5 * 60)
        )
        let imminent = makeEvent(
            id: "imminent",
            title: "Next Standup",
            start: now.addingTimeInterval(4 * 60),
            end: now.addingTimeInterval(34 * 60)
        )

        let state = MenuBarFormatter.format(events: [ongoing, imminent], now: now)
        XCTAssertEqual(state.activeEvent?.id, "imminent")
        XCTAssertEqual(state.text, "Next Standup · in 4m")
        XCTAssertTrue(state.isImminent)
    }

    func testMenuBarShowsOngoingWhenNextIsNotImminent() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let ongoing = makeEvent(
            id: "ongoing",
            title: "Deep Work",
            start: now.addingTimeInterval(-10 * 60),
            end: now.addingTimeInterval(20 * 60)
        )
        let later = makeEvent(
            id: "later",
            title: "Later Sync",
            start: now.addingTimeInterval(30 * 60),
            end: now.addingTimeInterval(60 * 60)
        )

        let state = MenuBarFormatter.format(events: [ongoing, later], now: now)
        XCTAssertEqual(state.activeEvent?.id, "ongoing")
        XCTAssertEqual(state.text, "Deep Work · 20m left")
        XCTAssertTrue(state.isOngoing)
    }

    func testMenuBarSkipsDeclinedAndAllDayEvents() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let allDay = makeEvent(
            id: "allday",
            title: "Holiday",
            start: now.addingTimeInterval(-3600),
            end: now.addingTimeInterval(86400),
            isAllDay: true
        )
        let declined = makeEvent(
            id: "declined",
            title: "Optional Sync",
            start: now.addingTimeInterval(10 * 60),
            end: now.addingTimeInterval(40 * 60),
            isDeclined: true
        )

        let state = MenuBarFormatter.format(events: [allDay, declined], now: now, showDeclined: false)
        XCTAssertNil(state.activeEvent)
        XCTAssertEqual(state.text, "")
    }

    // MARK: - AgendaBuilder

    func testAgendaBuildsThreeDaySections() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 15, minute: 0))!

        let todayEvent = makeEvent(
            id: "t1",
            title: "Today Sync",
            start: cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 16, minute: 0))!,
            end: cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 16, minute: 30))!
        )
        let tomorrowEvent = makeEvent(
            id: "t2",
            title: "Tomorrow Sync",
            start: cal.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 10, minute: 0))!,
            end: cal.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 11, minute: 0))!
        )
        let day4Event = makeEvent(
            id: "t4",
            title: "Out of Range",
            start: cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 10, minute: 0))!,
            end: cal.date(from: DateComponents(year: 2026, month: 12, day: 13, hour: 11, minute: 0))!
        )

        let sections = AgendaBuilder.buildThreeDaySections(
            events: [todayEvent, tomorrowEvent, day4Event],
            now: now,
            calendar: cal
        )

        XCTAssertEqual(sections.count, 3)
        XCTAssertEqual(sections[0].relativeTitle, "Today")
        XCTAssertEqual(sections[0].timedEvents.map(\.id), ["t1"])
        XCTAssertEqual(sections[1].relativeTitle, "Tomorrow")
        XCTAssertEqual(sections[1].timedEvents.map(\.id), ["t2"])
        XCTAssertEqual(sections[2].relativeTitle, "Saturday")
        XCTAssertTrue(sections[2].isEmpty)
    }

    // MARK: - AlertPlanBuilder

    func testAlertPlanRespectsAppleCalendarAlarms() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let meetURL = URL(string: "https://meet.google.com/abc-defg-hij")!
        let event = CalendarEventItem(
            id: "ev1",
            eventIdentifier: "ev1",
            title: "Standup",
            startDate: now.addingTimeInterval(30 * 60),
            endDate: now.addingTimeInterval(60 * 60),
            isAllDay: false,
            calendarID: "work",
            calendarTitle: "Work",
            calendarColor: .defaultBlue,
            meetingLink: MeetingLink(url: meetURL, provider: .googleMeet),
            alarms: [
                EventAlarmInfo(relativeOffset: -600), // 10m before -> T+20m (future)
                EventAlarmInfo(relativeOffset: -3600) // 60m before -> T-30m (past, should skip)
            ]
        )

        let alerts = AlertPlanBuilder.buildUpcomingAlerts(events: [event], now: now)
        XCTAssertEqual(alerts.count, 1)
        XCTAssertEqual(alerts[0].title, "Standup")
        XCTAssertEqual(alerts[0].fireDate, now.addingTimeInterval(20 * 60))
        XCTAssertTrue(alerts[0].hasMeetingLink)
    }

    func testRejectsNonMeetingNativeZoomAndAmbiguousURLs() {
        let maliciousInputs = [
            "zoommtg://example.invalid/not-a-meeting?canary=1",
            "zoommtg:///join?confno=1234567890",
            "zoommtg://user@zoom.us/join?confno=1234567890",
            "http://meet.google.com/abc-defg-hij",
            "http://zoom.us/j/1234567890",
            "https://meet.google.com@evil.example/abc-defg-hij",
            "https://meet.google.com/../abc-defg-hij",
            "https://zoom.us.evil.example/j/1234567890",
            "https://zoom.us:8443/j/1234567890",
            "https://zoom.us/not-a-meeting"
        ]

        for input in maliciousInputs {
            XCTAssertNil(
                MeetingLinkDetector.detect(url: nil, location: nil, notes: input),
                "Expected rejection for: \(input)"
            )
        }
    }

    func testValidNativeZoomURIConvertsToCanonicalHTTPS() {
        let link = MeetingLinkDetector.detect(
            url: nil,
            location: nil,
            notes: "zoommtg://us05web.zoom.us/join?confno=81234567890&pwd=Secret123"
        )
        XCTAssertEqual(link?.provider, .zoom)
        XCTAssertEqual(link?.url.absoluteString, "https://us05web.zoom.us/j/81234567890?pwd=Secret123")
    }

    func testNoisyEventWith48AlarmsCannotDisplaceLaterEvent() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)

        // 48 distinct alarms on an earlier event
        let spamAlarms = (1...48).map { idx in
            EventAlarmInfo(relativeOffset: TimeInterval(-(idx * 120)))
        }
        let noisyEvent = CalendarEventItem(
            id: "noisy",
            eventIdentifier: "noisy",
            title: "Noisy Invitation",
            startDate: now.addingTimeInterval(3 * 3600),
            endDate: now.addingTimeInterval(4 * 3600),
            isAllDay: false,
            calendarID: "work",
            calendarTitle: "Work",
            calendarColor: .defaultBlue,
            alarms: spamAlarms
        )

        let legitimateLater = CalendarEventItem(
            id: "legit",
            eventIdentifier: "legit",
            title: "Legitimate Later Meeting",
            startDate: now.addingTimeInterval(5 * 3600),
            endDate: now.addingTimeInterval(6 * 3600),
            isAllDay: false,
            calendarID: "work",
            calendarTitle: "Work",
            calendarColor: .defaultBlue,
            alarms: [
                EventAlarmInfo(relativeOffset: -900),
                EventAlarmInfo(relativeOffset: -300)
            ]
        )

        let planned = AlertPlanBuilder.buildUpcomingAlerts(events: [noisyEvent, legitimateLater], now: now)
        let noisyCount = planned.filter { $0.eventID == "noisy" }.count
        let legitCount = planned.filter { $0.eventID == "legit" }.count

        XCTAssertEqual(noisyCount, 3, "Noisy event should be capped at 3 alarms")
        XCTAssertEqual(legitCount, 2, "Later legitimate event must keep both of its reminders")
    }

    @MainActor
    func testNotificationBodyTapOpensDetailsAndRespectsRevocation() async {
        let scheduler = AlertScheduler()
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let event = CalendarEventItem(
            id: "ev-1",
            eventIdentifier: "ev-1",
            title: "Sync",
            startDate: now.addingTimeInterval(600),
            endDate: now.addingTimeInterval(2400),
            isAllDay: false,
            calendarID: "work",
            calendarTitle: "Work",
            calendarColor: .defaultBlue,
            meetingLink: MeetingLink(url: URL(string: "https://meet.google.com/abc-defg-hij")!, provider: .googleMeet)
        )

        var openedDetailID: String?
        var authorized = true
        scheduler.canActOnAlerts = { authorized }
        scheduler.resolveAuthorizedEvent = { id in id == "ev-1" ? event : nil }
        scheduler.onOpenEventDetails = { ev in openedDetailID = ev.id }

        // Body tap while authorized opens event details (not meeting URL)
        await scheduler.handleNotificationAction(
            actionIdentifier: "com.apple.UNNotificationDefaultActionIdentifier",
            eventID: "ev-1"
        )
        XCTAssertEqual(openedDetailID, "ev-1")

        // After revocation, interaction does nothing
        openedDetailID = nil
        authorized = false
        await scheduler.handleNotificationAction(
            actionIdentifier: "com.apple.UNNotificationDefaultActionIdentifier",
            eventID: "ev-1"
        )
        XCTAssertNil(openedDetailID)
    }

    func testAppleCalendarDeepLinkUsesCalendarItemIdentifierAndUTCDate() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 15, minute: 30, second: 0))!
        let event = CalendarEventItem(
            id: "occ-1",
            eventIdentifier: "EV-ID-999",
            calendarItemIdentifier: "ITEM-UUID-1234",
            title: "Design Review",
            startDate: start,
            endDate: start.addingTimeInterval(1800),
            isAllDay: false,
            calendarID: "work",
            calendarTitle: "Work",
            calendarColor: .defaultBlue
        )

        XCTAssertEqual(
            event.appleCalendarDeepLinkURL?.absoluteString,
            "ical://ekevent/20261210T153000Z/ITEM-UUID-1234?method=show&options=more"
        )
    }

    // MARK: - Helpers

    private func makeEvent(
        id: String,
        title: String,
        start: Date,
        end: Date,
        isAllDay: Bool = false,
        isDeclined: Bool = false
    ) -> CalendarEventItem {
        CalendarEventItem(
            id: id,
            eventIdentifier: id,
            title: title,
            startDate: start,
            endDate: end,
            isAllDay: isAllDay,
            calendarID: "work",
            calendarTitle: "Work",
            calendarColor: .defaultBlue,
            isDeclined: isDeclined
        )
    }
}
