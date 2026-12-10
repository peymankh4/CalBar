import SwiftUI
import AppKit
import CalBarCore

private enum PopoverSubpanel {
    case agenda
    case calendars
    case settings
}

struct PopoverContentView: View {
    @ObservedObject var store: CalendarStore
    let onQuit: () -> Void

    @State private var subpanel: PopoverSubpanel = .agenda
    @State private var expandedEventID: String?
    @State private var isRefreshing = false

    private var monthYearString: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: store.now)
    }

    var body: some View {
        VStack(spacing: 0) {
            switch subpanel {
            case .agenda:
                agendaView
            case .calendars:
                CalendarFilterView(store: store) {
                    subpanel = .agenda
                }
            case .settings:
                SettingsPanelView(store: store) {
                    subpanel = .agenda
                }
            }
        }
        .frame(width: NotionTheme.popoverWidth, height: NotionTheme.popoverMaxHeight)
        .background(NotionTheme.surfacePrimary)
    }

    private var agendaView: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.6)

            if store.authState != .authorized {
                permissionView
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if let active = store.menuBarState.activeEvent {
                            UpNextCardView(event: active, now: store.now) {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    expandedEventID = (expandedEventID == active.id) ? nil : active.id
                                }
                            }
                        }

                        ForEach(store.sections) { section in
                            daySectionView(section)
                        }
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 12)
                }
            }

            Divider().opacity(0.6)
            footerBar
        }
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "calendar")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.secondary)
                Text(monthYearString)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundStyle(.primary)
            }

            Spacer()

            if store.authState == .authorized {
                Button {
                    subpanel = .calendars
                } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                            .font(.system(size: 13.5, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(width: 24, height: 24)

                        if !store.hiddenCalendarIDs.isEmpty {
                            Circle()
                                .fill(Color.accentColor)
                                .frame(width: 6, height: 6)
                                .offset(x: -1, y: 2)
                        }
                    }
                }
                .buttonStyle(.plain)
                .help("Filter Apple Calendars")

                Button {
                    isRefreshing = true
                    store.reloadEvents()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        isRefreshing = false
                    }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .rotationEffect(.degrees(isRefreshing ? 360 : 0))
                        .animation(.easeInOut(duration: 0.35), value: isRefreshing)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .help("Refresh events")
            }

            Button {
                subpanel = .settings
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .help("Settings")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    @ViewBuilder
    private func daySectionView(_ section: DaySection) -> some View {
        let visibleTimed: [CalendarEventItem] = {
            if section.isToday && !store.showPastEventsToday {
                return section.timedEvents.filter { !$0.isPast(at: store.now) }
            }
            return section.timedEvents
        }()

        VStack(alignment: .leading, spacing: 6) {
            // Day Header
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(section.relativeTitle.uppercased())
                    .font(.system(size: 10.5, weight: .bold))
                    .tracking(0.5)
                    .foregroundStyle(section.isToday ? NotionTheme.nowRed : .secondary)

                Text(section.subtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.tertiary)

                Spacer()

                if section.totalCount > 0 {
                    Text("\(section.totalCount)")
                        .font(.system(size: 10, weight: .semibold).monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 4)

            // All-day events strip
            if !section.allDayEvents.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(section.allDayEvents) { event in
                            AllDayChipView(event: event) {
                                store.openAppleCalendar(at: event.startDate)
                            }
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }

            // Timed events or empty state
            if visibleTimed.isEmpty && section.allDayEvents.isEmpty {
                Text("No events scheduled")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
            } else if !visibleTimed.isEmpty {
                VStack(spacing: 2) {
                    let nowIndex = section.isToday ? firstUpcomingIndex(in: visibleTimed, now: store.now) : nil
                    let hasPastBeforeNow = (nowIndex ?? 0) > 0

                    ForEach(Array(visibleTimed.enumerated()), id: \.element.id) { idx, event in
                        if section.isToday && hasPastBeforeNow && nowIndex == idx {
                            nowDividerLine
                        }

                        EventRowView(
                            event: event,
                            now: store.now,
                            isExpanded: expandedEventID == event.id,
                            onToggleExpand: {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    expandedEventID = (expandedEventID == event.id) ? nil : event.id
                                }
                            },
                            onOpenInCalendar: {
                                store.openAppleCalendar(at: event.startDate)
                            }
                        )
                    }
                }
            }
        }
    }

    private func firstUpcomingIndex(in events: [CalendarEventItem], now: Date) -> Int? {
        events.firstIndex(where: { !$0.isPast(at: now) })
    }

    private var nowDividerLine: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(NotionTheme.nowRed)
                .frame(width: 6, height: 6)
            Rectangle()
                .fill(NotionTheme.nowRed.opacity(0.65))
                .frame(height: 1)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
    }

    private var permissionView: some View {
        VStack(spacing: 14) {
            Spacer()

            Image(systemName: "calendar.badge.clock")
                .font(.system(size: 36, weight: .light))
                .foregroundStyle(.secondary)

            VStack(spacing: 6) {
                Text(store.authState == .denied ? "Calendar Access Needed" : "Connect Apple Calendar")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.primary)

                Text(
                    store.authState == .denied
                        ? "Enable Calendar access for CalBar in System Settings to see your next 3 days and receive event alerts."
                        : "CalBar reads your Apple Calendar events and alarms locally to show your next 3 days in the menu bar."
                )
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 28)
            }

            if store.authState == .denied || store.authState == .restricted {
                Button("Open System Settings") {
                    store.openSystemCalendarSettings()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            } else {
                Button("Allow Calendar Access") {
                    Task {
                        await store.requestCalendarAccess()
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var footerBar: some View {
        HStack(spacing: 10) {
            if store.authState == .authorized {
                HStack(spacing: 4) {
                    Image(systemName: store.alertsEnabled ? "bell.fill" : "bell.slash")
                        .font(.system(size: 9.5))
                        .foregroundStyle(.tertiary)
                    Text(
                        store.alertsEnabled
                            ? "\(store.armedAlertCount) alert\(store.armedAlertCount == 1 ? "" : "s") armed"
                            : "Alerts paused"
                    )
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button("Open Calendar") {
                store.openAppleCalendar()
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            .buttonStyle(.plain)

            Text("·")
                .foregroundStyle(.tertiary)

            Button("Quit", action: onQuit)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }
}
