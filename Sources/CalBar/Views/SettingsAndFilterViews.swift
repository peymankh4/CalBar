import SwiftUI
import ServiceManagement
import CalBarCore

struct CalendarFilterView: View {
    @ObservedObject var store: CalendarStore
    let onClose: () -> Void

    private var groupedCalendars: [(source: String, items: [CalendarInfo])] {
        let grouped = Dictionary(grouping: store.calendars) { $0.sourceTitle }
        return grouped
            .map { (source: $0.key, items: $0.value) }
            .sorted { $0.source.localizedCaseInsensitiveCompare($1.source) == .orderedAscending }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(action: onClose) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Calendars")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)

                Spacer()

                Button("Show all") {
                    store.hiddenCalendarIDs = []
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if groupedCalendars.isEmpty {
                        Text("No calendars found in Apple Calendar.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.top, 20)
                    } else {
                        ForEach(groupedCalendars, id: \.source) { group in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(group.source.uppercased())
                                    .font(.system(size: 10, weight: .bold))
                                    .tracking(0.5)
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4)

                                ForEach(group.items) { cal in
                                    let visible = store.isCalendarVisible(cal.id)
                                    Button {
                                        store.toggleCalendar(cal.id)
                                    } label: {
                                        HStack(spacing: 9) {
                                            Image(systemName: visible ? "checkmark.square.fill" : "square")
                                                .font(.system(size: 14))
                                                .foregroundStyle(visible ? Color(rgb: cal.color) : .secondary)

                                            Text(cal.title)
                                                .font(.system(size: 12.5))
                                                .foregroundStyle(.primary)
                                                .lineLimit(1)

                                            Spacer()
                                        }
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 5)
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(14)
            }
        }
    }
}

struct SettingsPanelView: View {
    @ObservedObject var store: CalendarStore
    let onClose: () -> Void

    @State private var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Button(action: onClose) {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .semibold))
                        Text("Settings")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(.primary)
                }
                .buttonStyle(.plain)

                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    // Menu bar style
                    VStack(alignment: .leading, spacing: 6) {
                        Text("MENU BAR")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.5)
                            .foregroundStyle(.secondary)

                        Picker("Display style", selection: $store.menuBarStyle) {
                            ForEach(MenuBarDisplayStyle.allCases, id: \.self) { style in
                                Text(style.label).tag(style)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                    }

                    Divider()

                    // Alerts section
                    VStack(alignment: .leading, spacing: 8) {
                        Text("APPLE CALENDAR ALERTS")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.5)
                            .foregroundStyle(.secondary)

                        Toggle("Mirror Apple Calendar event alerts", isOn: $store.alertsEnabled)
                            .font(.system(size: 12.5))
                            .toggleStyle(.switch)
                            .controlSize(.small)

                        Text("Reads alarms directly from your Apple Calendar events and delivers macOS notifications with a Join button.")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack(spacing: 8) {
                            Button("Send Test Alert") {
                                store.sendTestAlert()
                            }
                            .font(.system(size: 11, weight: .medium))
                            .controlSize(.small)

                            if store.notificationPermission == .denied {
                                Button("Notification Settings") {
                                    store.openSystemNotificationSettings()
                                }
                                .font(.system(size: 11, weight: .medium))
                                .controlSize(.small)
                            }
                        }
                    }

                    Divider()

                    // Agenda options
                    VStack(alignment: .leading, spacing: 8) {
                        Text("AGENDA")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.5)
                            .foregroundStyle(.secondary)

                        Toggle("Show earlier events today", isOn: $store.showPastEventsToday)
                            .font(.system(size: 12.5))
                            .toggleStyle(.switch)
                            .controlSize(.small)

                        Toggle("Show declined events", isOn: $store.showDeclinedEvents)
                            .font(.system(size: 12.5))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                    }

                    Divider()

                    // System
                    VStack(alignment: .leading, spacing: 8) {
                        Text("GENERAL")
                            .font(.system(size: 10, weight: .bold))
                            .tracking(0.5)
                            .foregroundStyle(.secondary)

                        Toggle("Launch CalBar at login", isOn: $launchAtLogin)
                            .font(.system(size: 12.5))
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            .onChange(of: launchAtLogin) { _, enabled in
                                do {
                                    if enabled {
                                        try SMAppService.mainApp.register()
                                    } else {
                                        try SMAppService.mainApp.unregister()
                                    }
                                } catch {
                                    launchAtLogin = SMAppService.mainApp.status == .enabled
                                }
                            }
                    }
                }
                .padding(14)
            }
        }
    }
}
