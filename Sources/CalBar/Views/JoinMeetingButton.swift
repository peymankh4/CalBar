import SwiftUI
import AppKit
import CalBarCore

struct JoinMeetingButton: View {
    let link: MeetingLink
    let prominent: Bool
    @State private var isHovering = false

    init(link: MeetingLink, prominent: Bool = false) {
        self.link = link
        self.prominent = prominent
    }

    var body: some View {
        Button {
            NSWorkspace.shared.open(link.url)
        } label: {
            HStack(spacing: prominent ? 6 : 4) {
                Image(systemName: link.provider.symbolName)
                    .font(.system(size: prominent ? 11.5 : 10, weight: .semibold))
                Text(prominent ? "Join \(link.provider.displayName)" : link.provider.shortLabel)
                    .font(.system(size: prominent ? 12 : 11, weight: .semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(prominent ? .white : link.provider.brandColor)
            .padding(.horizontal, prominent ? 12 : 8)
            .padding(.vertical, prominent ? 6 : 4)
            .frame(maxWidth: prominent ? .infinity : nil)
            .background(
                RoundedRectangle(cornerRadius: prominent ? 7 : 6, style: .continuous)
                    .fill(
                        prominent
                            ? link.provider.brandColor.opacity(isHovering ? 0.90 : 1.0)
                            : link.provider.brandColor.opacity(isHovering ? 0.22 : 0.13)
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: prominent ? 7 : 6, style: .continuous)
                    .strokeBorder(
                        prominent
                            ? Color.white.opacity(0.12)
                            : link.provider.brandColor.opacity(0.25),
                        lineWidth: 0.75
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovering = hovering
        }
        .help("Join \(link.provider.displayName): \(link.url.absoluteString)")
    }
}
