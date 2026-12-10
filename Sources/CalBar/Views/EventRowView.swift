import SwiftUI
import AppKit
import CalBarCore

struct AllDayChipView: View {
    let event: CalendarEventItem
    let onSelect: () -> Void
    @State private var isHovering = false

    private var accent: Color { Color(rgb: event.calendarColor) }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 5) {
                Circle()
                    .fill(accent)
                    .frame(width: 6, height: 6)
                Text(event.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(accent.opacity(isHovering ? 0.22 : 0.13))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(accent.opacity(0.25), lineWidth: 0.5)
            )
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
    }
}

struct EventRowView: View {
    let event: CalendarEventItem
    let now: Date
    let isExpanded: Bool
    let onToggleExpand: () -> Void
    let onOpenInCalendar: () -> Void

    @State private var isHovering = false
    @State private var copiedLink = false

    private var accent: Color { Color(rgb: event.calendarColor) }
    private var isPast: Bool { event.isPast(at: now) }
    private var isOngoing: Bool { event.isOngoing(at: now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 9) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(isOngoing ? NotionTheme.nowRed : accent)
                    .frame(width: 3, height: 32)
                    .opacity(isPast ? 0.45 : 1.0)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        Text(event.title)
                            .font(.system(size: 12.5, weight: isOngoing ? .semibold : .medium))
                            .foregroundStyle(isPast ? .secondary : .primary)
                            .strikethrough(event.isDeclined, color: .secondary)
                            .lineLimit(1)

                        if event.hasRecurrence {
                            Image(systemName: "repeat")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.tertiary)
                        }
                    }

                    HStack(spacing: 5) {
                        Text(event.timeRangeString())
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(isOngoing ? NotionTheme.nowRed : .secondary)

                        if isOngoing {
                            Text("· Now")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(NotionTheme.nowRed)
                        } else if !event.alarms.isEmpty && !isPast {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 8.5))
                                .foregroundStyle(.tertiary)
                                .help("Alert: \(event.alarms.map(\.humanDescription).joined(separator: ", "))")
                        }

                        if let loc = event.location, !loc.isEmpty, event.meetingLink == nil {
                            Text("· \(loc)")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                        }
                    }
                }

                Spacer(minLength: 4)

                if let link = event.meetingLink, !isPast {
                    JoinMeetingButton(link: link, prominent: false)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
            .onTapGesture(perform: onToggleExpand)

            if isExpanded {
                expandedDetailView
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
                    .padding(.top, 2)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isExpanded ? NotionTheme.cardBackground : (isHovering ? NotionTheme.cardHover : Color.clear))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(isExpanded ? NotionTheme.subtleBorder : Color.clear, lineWidth: 0.75)
        )
        .onHover { isHovering = $0 }
    }

    private var expandedDetailView: some View {
        VStack(alignment: .leading, spacing: 8) {
            Divider()
                .opacity(0.5)

            // Calendar & Duration metadata
            HStack(spacing: 6) {
                Circle()
                    .fill(accent)
                    .frame(width: 7, height: 7)
                Text(event.calendarTitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(event.durationString)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                Spacer()
            }

            // Apple Calendar Alerts
            if !event.alarms.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "bell.badge")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                    Text("Alerts: \(event.alarms.map(\.humanDescription).joined(separator: ", "))")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Location
            if let loc = event.location, !loc.isEmpty {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "mappin.and.ellipse")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 14)
                    Text(loc)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            // Attendees
            if !event.attendees.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Image(systemName: "person.2")
                            .font(.system(size: 10.5))
                            .foregroundStyle(.secondary)
                            .frame(width: 14)
                        Text("\(event.attendees.count) attendee\(event.attendees.count == 1 ? "" : "s")")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(event.attendees.prefix(5)) { attendee in
                            HStack(spacing: 6) {
                                Circle()
                                    .fill(rsvpColor(attendee.status))
                                    .frame(width: 5.5, height: 5.5)
                                Text(attendee.name)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.primary.opacity(0.85))
                                    .lineLimit(1)
                                if attendee.isCurrentUser {
                                    Text("(you)")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.tertiary)
                                }
                            }
                            .padding(.leading, 20)
                        }
                        if event.attendees.count > 5 {
                            Text("+\(event.attendees.count - 5) more")
                                .font(.system(size: 10.5))
                                .foregroundStyle(.tertiary)
                                .padding(.leading, 20)
                        }
                    }
                }
            }

            // Notes preview
            if let notes = event.notes?.trimmingCharacters(in: .whitespacesAndNewlines), !notes.isEmpty {
                Text(notes)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .padding(7)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.035))
                    )
            }

            // Action row
            HStack(spacing: 8) {
                if let link = event.meetingLink {
                    JoinMeetingButton(link: link, prominent: true)

                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(link.url.absoluteString, forType: .string)
                        copiedLink = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                            copiedLink = false
                        }
                    } label: {
                        Image(systemName: copiedLink ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(copiedLink ? .green : .secondary)
                            .frame(width: 28, height: 26)
                            .background(
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.primary.opacity(0.06))
                            )
                    }
                    .buttonStyle(.plain)
                    .help("Copy meeting link")
                }

                Button(action: onOpenInCalendar) {
                    HStack(spacing: 4) {
                        Image(systemName: "calendar")
                            .font(.system(size: 10.5))
                        Text("Apple Calendar")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 8)
                    .frame(height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(Color.primary.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func rsvpColor(_ status: AttendeeRSVPStatus) -> Color {
        switch status {
        case .accepted: return Color(rgb: .notionGreen)
        case .tentative: return Color(rgb: .notionOrange)
        case .declined: return NotionTheme.nowRed
        case .pending, .unknown: return Color.secondary.opacity(0.5)
        }
    }
}
