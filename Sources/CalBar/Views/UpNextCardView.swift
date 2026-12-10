import SwiftUI
import CalBarCore

struct UpNextCardView: View {
    let event: CalendarEventItem
    let now: Date
    let onSelect: () -> Void

    private var isOngoing: Bool {
        event.isOngoing(at: now)
    }

    private var accentColor: Color {
        Color(rgb: event.calendarColor)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(isOngoing ? NotionTheme.nowRed : accentColor)
                    .frame(width: 3.5)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(isOngoing ? NotionTheme.nowRed : accentColor)
                                .frame(width: 6, height: 6)
                            Text(MenuBarFormatter.relativeBannerText(for: event, now: now).uppercased())
                                .font(.system(size: 10, weight: .bold))
                                .tracking(0.4)
                                .foregroundStyle(isOngoing ? NotionTheme.nowRed : accentColor)
                        }

                        Spacer(minLength: 4)

                        Text(event.timeRangeString())
                            .font(.system(size: 11, weight: .medium).monospacedDigit())
                            .foregroundStyle(.secondary)
                    }

                    Text(event.title)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.primary)
                        .lineLimit(2)

                    HStack(spacing: 6) {
                        Text(event.calendarTitle)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)

                        if let loc = event.location, !loc.isEmpty, event.meetingLink == nil {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            Text(loc)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }

                        if !event.alarms.isEmpty {
                            Text("·")
                                .foregroundStyle(.tertiary)
                            HStack(spacing: 2) {
                                Image(systemName: "bell.fill")
                                    .font(.system(size: 9))
                                Text(event.alarms[0].humanDescription)
                                    .font(.system(size: 10.5))
                            }
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        }
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture(perform: onSelect)

            if let link = event.meetingLink {
                JoinMeetingButton(link: link, prominent: true)
            }
        }
        .padding(11)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(NotionTheme.cardBackground)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    isOngoing ? NotionTheme.nowRed.opacity(0.32) : NotionTheme.subtleBorder,
                    lineWidth: 1
                )
        )
    }
}
