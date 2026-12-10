import SwiftUI
import AppKit
import CalBarCore

extension Color {
    init(rgb: CalBarCore.RGBColor) {
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1.0)
    }
}

extension NSColor {
    convenience init(rgb: CalBarCore.RGBColor) {
        self.init(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1.0)
    }
}

extension MeetingProvider {
    var brandColor: Color {
        switch self {
        case .googleMeet:
            return Color(.sRGB, red: 0.05, green: 0.62, blue: 0.43, opacity: 1.0)
        case .zoom:
            return Color(.sRGB, red: 0.18, green: 0.55, blue: 1.0, opacity: 1.0)
        case .teams:
            return Color(.sRGB, red: 0.38, green: 0.40, blue: 0.95, opacity: 1.0)
        case .webex:
            return Color(.sRGB, red: 0.09, green: 0.68, blue: 0.47, opacity: 1.0)
        case .faceTime:
            return Color(.sRGB, red: 0.20, green: 0.78, blue: 0.35, opacity: 1.0)
        case .generic:
            return Color.accentColor
        }
    }
}

enum NotionTheme {
    static let popoverWidth: CGFloat = 376
    static let popoverMaxHeight: CGFloat = 560

    static let surfacePrimary = Color(nsColor: .windowBackgroundColor)
    static let cardBackground = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1.0, alpha: 0.055)
            : NSColor(white: 0.0, alpha: 0.035)
    })
    static let cardHover = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1.0, alpha: 0.09)
            : NSColor(white: 0.0, alpha: 0.06)
    })
    static let subtleBorder = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(white: 1.0, alpha: 0.10)
            : NSColor(white: 0.0, alpha: 0.08)
    })
    static let nowRed = Color(.sRGB, red: 0.94, green: 0.32, blue: 0.30, opacity: 1.0)
}
