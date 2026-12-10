import Foundation

public enum MeetingProvider: String, Codable, Sendable, CaseIterable {
    case googleMeet
    case zoom
    case teams
    case webex
    case faceTime
    case generic

    public var displayName: String {
        switch self {
        case .googleMeet: return "Google Meet"
        case .zoom: return "Zoom"
        case .teams: return "Microsoft Teams"
        case .webex: return "Webex"
        case .faceTime: return "FaceTime"
        case .generic: return "Meeting"
        }
    }

    public var shortLabel: String {
        switch self {
        case .googleMeet: return "Meet"
        case .zoom: return "Zoom"
        case .teams: return "Teams"
        case .webex: return "Webex"
        case .faceTime: return "FaceTime"
        case .generic: return "Join"
        }
    }

    public var symbolName: String {
        switch self {
        case .googleMeet: return "video.fill"
        case .zoom: return "video.fill"
        case .teams: return "person.2.fill"
        case .webex: return "video.fill"
        case .faceTime: return "video.fill"
        case .generic: return "link"
        }
    }
}

public struct MeetingLink: Equatable, Hashable, Sendable {
    public let url: URL
    public let provider: MeetingProvider

    public init(url: URL, provider: MeetingProvider) {
        self.url = url
        self.provider = provider
    }
}

public enum MeetingLinkDetector {
    private struct PatternRule {
        let provider: MeetingProvider
        let pattern: String
    }

    private static let rules: [PatternRule] = [
        PatternRule(
            provider: .googleMeet,
            pattern: #"https?://meet\.google\.com/(?:[a-z]{3}-[a-z]{4}-[a-z]{3}|lookup/[A-Za-z0-9_-]+)(?:\?[^\s<>"'\)\]]+)?"#
        ),
        PatternRule(
            provider: .zoom,
            pattern: #"(?:https?://(?:[A-Za-z0-9-]+\.)?zoom\.us/(?:j|my|w|s)/[^\s<>"'\)\]]+|zoommtg://[^\s<>"'\)\]]+)"#
        ),
        PatternRule(
            provider: .teams,
            pattern: #"https?://teams\.(?:microsoft\.com/l/meetup-join|live\.com/meet)/[^\s<>"'\)\]]+"#
        ),
        PatternRule(
            provider: .webex,
            pattern: #"https?://(?:[A-Za-z0-9-]+\.)?webex\.com/(?:meet|join|m)/[^\s<>"'\)\]]+"#
        ),
        PatternRule(
            provider: .faceTime,
            pattern: #"https?://facetime\.apple\.com/join[^\s<>"'\)\]]*"#
        ),
        PatternRule(
            provider: .generic,
            pattern: #"https?://(?:whereby\.com|app\.gather\.town|meet\.jit\.si|around\.co|tuple\.app|cal\.com/video)/[^\s<>"'\)\]]+"#
        )
    ]

    public static func detect(url: URL?, location: String?, notes: String?) -> MeetingLink? {
        let candidates: [String] = [
            url?.absoluteString,
            location,
            notes
        ].compactMap { $0 }.filter { !$0.isEmpty }

        for text in candidates {
            if let found = detect(in: text) {
                return found
            }
        }
        return nil
    }

    public static func detect(in text: String) -> MeetingLink? {
        let nsText = text as NSString
        let fullRange = NSRange(location: 0, length: nsText.length)

        for rule in rules {
            guard let regex = try? NSRegularExpression(pattern: rule.pattern, options: [.caseInsensitive]) else {
                continue
            }
            if let match = regex.firstMatch(in: text, options: [], range: fullRange) {
                let raw = nsText.substring(with: match.range)
                let cleaned = cleanTrailingPunctuation(raw)
                if let url = URL(string: cleaned) {
                    return MeetingLink(url: url, provider: rule.provider)
                }
            }
        }
        return nil
    }

    private static func cleanTrailingPunctuation(_ raw: String) -> String {
        var result = raw
        let trimChars: Set<Character> = [".", ",", ";", ":", "!", "?", ")", "]", ">", "\"", "'"]
        while let last = result.last, trimChars.contains(last) {
            result.removeLast()
        }
        return result
    }
}
